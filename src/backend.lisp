;;;; backend.lisp -- one name, one command, and the policies around it.

(in-package :shtar.backend)

;;; THE CONTRACT, in one line: a backend is a command that is given an action
;;; word and the statement's arguments.
;;;
;;;   apt check ripgrep        -> exit 0 means satisfied
;;;   apt apply ripgrep        -> make it so
;;;   apt revert ripgrep       -> make it not so
;;;   apt list                 -> one item per line, everything it provides
;;;
;;; Four action words, one command. The :check/:apply/:revert/:list keys are
;;; sugar for the same thing: the tool generates the dispatcher for you when you
;;; would rather not write one.
(defstruct (backend (:constructor make-backend
                                  (&key name check apply revert list run
                                        after parallel
                                        when retry on-failure lisp timeout lock)))
  (name "" :read-only t)
  check apply revert list      ; templates with {} {1}.. -- sugar
  run                          ; the command that receives the action word
  after                        ; backend names that must finish first
  parallel                     ; statements of this backend may run together
  ;; The four opinions the engine would otherwise hold on your behalf.
  when                         ; (function of the statement) -> should it run here?
  retry                        ; how many extra attempts an apply failure earns
  on-failure                   ; (function of statement and result) -> :continue or :stop
  lisp                         ; (function of action and args) instead of a command
  timeout                      ; seconds a statement may take before it is abandoned
  lock)                        ; what a statement resolved to: a template, a function
                               ; of the args, or T to ask the :run command / :lisp function

(defvar *backends* (make-hash-table :test 'equal))
(defvar *backend-origin* (make-hash-table :test 'equal)
  "Backend name -> the file that defined it, so a shadow can be told from a
mistake: a second definition in the *same* file is an error, one further along
the search path replaces what it shadows.")
(defvar *backend-dir* nil)

(defun lisp-function (name designator)
  "The function a :lisp backend answers the four actions with. An inline lambda is
compiled here, once; a symbol stays late-bound so redefining it still works."
  (let ((form (normalize-function designator)))
    (cond ((null form) nil)
          ((functionp form) form)
          ((and (symbolp form) (fboundp form)) (symbol-function form))
          (t (fail 'backend-error
                   "backend ~s :lisp names ~s, and the config defines no such function"
                   (string-downcase (string name)) designator)))))

(defun register (name &key check apply revert list run after parallel
                       when retry on-failure lisp timeout lock)
  "Add a backend and make it callable in the config file."
  (let ((key (string-downcase (string name))))
    (when (and (gethash key *backends*)
               (equal (gethash key *backend-origin*) (car shtar.conditions:*site*)))
      (fail 'backend-error "backend ~s is defined twice in one file" key))
    (let ((function (lisp-function name lisp)))
      (when (and function (or run check apply))
        (fail 'backend-error
              "backend ~s has both :lisp and commands; a backend is one or the other" key))
      (when (and (eq lock t) (not (or run function)))
        (fail 'backend-error
              "backend ~s says :lock t, which asks its :run command or :lisp function -- and it has neither. Give :lock a template instead, like \"dpkg-query -W -f '${Version}' {1}\"" key))
      (setf (gethash key *backends*)
            (make-backend :name key :check check :apply apply :revert revert
                          :list list :run run :after after
                          :parallel parallel
                          :when (normalize-function when)
                          :retry retry
                          :on-failure (normalize-function on-failure)
                          :lisp function :timeout timeout
                          :lock (if (stringp lock) lock (normalize-function lock)))
            (gethash key *backend-origin*) (car shtar.conditions:*site*)))
    (shtar.statement:define-verb! name)
    key))

(defmacro defbackend (name &body keys)
  "Declare a backend. The shape of the whole tool: a name, and what to run.

  (defbackend apt :check \"dpkg -s {1}\" :apply \"sudo apt-get install -y {1}\")
  (defbackend apt :run \"apt-dispatch\")

Every value is taken literally, not evaluated: a backend is data, and `:after
(first)' must mean the backend called FIRST even when FIRST is also a Lisp
function. Use ~ or a variable in the *config*, not here."
  `(register ',name
             ,@(loop for (key value) on keys by #'cddr
                     append (list key
                                  ;; :lisp is the one key that is evaluated, so a
                                  ;; lambda can be written inline. Everything else
                                  ;; is data -- (:after (first)) must mean backend
                                  ;; FIRST, not CL's FIRST.
                                  (if (eq key :lisp) value `',value)))))

(defun find-backend (name)
  (or (gethash (string-downcase (string name)) *backends*)
      (fail 'backend-error
            "no backend named ~s. Looked in ~a; backends there: ~{~a~^, ~}"
            name (or *backend-dir* "<no backend directory>")
            (if (zerop (hash-table-count *backends*))
                '("none")
                (backend-names)))))

(defun backend-names ()
  (sort (loop for k being the hash-keys of *backends* collect k) #'string<))

(defun as-directory (thing)
  "THING as a directory pathname, whether it was written with a trailing slash or not."
  (let ((path (pathname thing)))
    (if (or (null (pathname-name path)) (equal (pathname-name path) ""))
        path
        (make-pathname :defaults path :name nil :type nil :version nil
                       :directory (append (or (pathname-directory path) '(:relative))
                                          (list (pathname-name path)))))))

(defun split-path (thing)
  "A directory, or a colon separated list of them, as a list."
  (if (listp thing)
      thing
      (loop with start = 0
            for colon = (position #\: (princ-to-string thing) :start start)
            collect (subseq (princ-to-string thing) start colon)
            while colon
            do (setf start (1+ colon)))))

(defun load-backends (directories)
  "Read every backends/*.lisp along DIRECTORIES, in order.

Later directories win, which is the Emacs load-path rule and what makes a
user's own backends shadow the shipped ones."
  (let ((dirs (split-path directories)))
    (setf *backend-dir* (format nil "~{~a~^:~}" dirs))
    (clrhash *backends*)
    (clrhash *backend-origin*)
    (dolist (dir dirs)
      (dolist (file (sort (directory (merge-pathnames "*.lisp" (as-directory dir)))
                          #'string< :key #'princ-to-string))
        (shtar.sexp:read-and-eval-file file))))
  (when (zerop (hash-table-count *backends*))
    (fail 'backend-error
          "no backends in ~a -- a config can say nothing without one" *backend-dir*))
  (backend-names))

(defun layers (names)
  "Order NAMES into layers by the :after declarations.
Each layer can run at once; layers run in order. A cycle is an error naming the
backends in it, because a silent arbitrary order is worse than a refusal."
  (let ((deps (mapcar (lambda (n)
                        (cons n (remove-if-not
                                 (lambda (d) (member d names :test #'string-equal))
                                 (backend-after (find-backend n)))))
                      names)))
    (loop with done = '()
          with result = '()
          for ready = (loop for (n . ds) in deps
                            unless (member n done :test #'string-equal)
                              when (every (lambda (d) (member d done :test #'string-equal)) ds)
                                collect n)
          do (cond ((null ready)
                    (unless (= (length done) (length names))
                      (fail 'backend-error "backend ordering is circular: ~{~a~^, ~}"
                            (set-difference names done :test #'string-equal)))
                    (return (nreverse result)))
                   (t (push ready result)
                      (setf done (append done ready)))))))

;;; The macro belongs to the config language, not to this package.
(eval-when (:load-toplevel :execute)
  (import 'defbackend (find-package :shtar-user)))
