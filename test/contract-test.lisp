;;;; Contract test: the parts of the project that promise each other something.
;;;;
;;;; A verb in the table but not in usage, a --option the parser takes but the
;;;; manual never names, a backend that cannot do anything, a version written
;;;; twice: each is a place the project can quietly disagree with itself. This
;;;; reads the tree and checks the promises instead of trusting them.

(require :asdf)

(defvar *pass* 0)
(defvar *fail* 0)

(defun check (label ok-p &optional (detail ""))
  (if ok-p
      (incf *pass*)
      (progn (incf *fail*) (format t "FAIL ~a~@[ -- ~a~]~%" label detail))))

(defun root ()
  (make-pathname :defaults *load-truename* :name nil :type nil :version nil))

(defun slurp (path)
  (with-open-file (in path :external-format :utf-8)
    (let ((text (make-string-output-stream)))
      (loop for line = (read-line in nil nil)
            while line do (write-line line text))
      (get-output-stream-string text))))

(defun listed-version ()
  "The :version string in shtar.asd, read as data."
  (with-input-from-string (in (slurp (merge-pathnames "../shtar.asd" (root))))
    (loop for form = (read in nil nil)
          while form
          when (and (consp form)
                    (string= (symbol-name (first form)) "DEFSYSTEM"))
            return (getf (cddr form) :version))))

(let ((here (root)))
  (asdf:load-asd (merge-pathnames "../shtar.asd" here))
  (let ((*standard-output* (make-broadcast-stream)))
    (asdf:load-system :shtar)))

(defun check-version ()
  (check "the version is written once"
         (string= (shtar.cli::version) (listed-version))
         (format nil "code says ~a, shtar.asd says ~a"
                 (shtar.cli::version) (listed-version))))

(defun check-verbs ()
  (let ((usage (shtar.cli::usage-text)))
    (dolist (verb shtar.cli::*verbs*)
      (let ((word (shtar.cli::verb-word verb)))
        (check (format nil "the verb ~a is in usage" word)
               (search word usage))
        (check (format nil "the verb ~a has a docstring" word)
               (documentation (shtar.cli::verb-function verb) 'function))))))

(defun check-options ()
  (let ((usage (shtar.cli::usage-text))
        (options (append (mapcar #'car shtar.cli::*value-options*)
                         (mapcar #'car shtar.cli::*flag-options*))))
    (dolist (option options)
      (check (format nil "the option ~a is in usage" option) (search option usage)))))

(defun check-backends ()
  (shtar.cli::load-backends (merge-pathnames "../backends/" (root)))
  (dolist (name (shtar.backend:backend-names))
    (let ((backend (shtar.backend:find-backend name)))
      (check (format nil "the backend ~a can do something" name)
             (or (shtar.backend:backend-check backend)
                 (shtar.backend:backend-run backend)
                 (shtar.backend:backend-lisp backend))))))

(defun check-lib ()
  (shtar.cli::load-backends (merge-pathnames "../backends/" (root)))
  (dolist (file (directory (merge-pathnames "../lib/*.lisp" (root))))
    (let ((ok (handler-case (progn (shtar.reader:read-and-eval-file file) t)
                (error () nil))))
      (check (format nil "the module ~a loads" (file-namestring file)) ok))))

(defun check-example ()
  (shtar.cli::load-backends (merge-pathnames "../backends/" (root)))
  (let ((ok (handler-case (progn (shtar.statement:clear-statements)
                                 (shtar.reader:read-and-eval-file
                                  (merge-pathnames "../example/config.lisp" (root)))
                                 t)
              (error () nil))))
    (check "the example config parses" ok)))

(defun check-readme ()
  (let ((readme (slurp (merge-pathnames "../README.org" (root)))))
    (dolist (verb shtar.cli::*verbs*)
      (check (format nil "the manual names ~a" (shtar.cli::verb-word verb))
             (search (shtar.cli::verb-word verb) readme)))))

(check-version)
(check-verbs)
(check-options)
(check-backends)
(check-lib)
(check-example)
(check-readme)

(format t "~%~a passed, ~a failed~%" *pass* *fail*)
(sb-ext:exit :code (if (zerop *fail*) 0 1))
