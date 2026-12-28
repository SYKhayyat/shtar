;;;; The command line: the interpreter's words dropped, then options and a verb.
(in-package :shtar.cli)
(defparameter *value-options*
  '(("--config" . :config) ("--dir" . :dir) ("--backend-dir" . :backend-dir)
    ("--lib-dir" . :lib-dir) ("--record" . :record))
  "Long options that take the next word as their value.")
(defparameter *flag-options*
  '(("--prune" . :prune) ("--no-record" . :no-record) ("--all" . :all)
    ("--help" . :help) ("--version" . :version) ("--gone" . :gone))
  "Long options that are their own value.")
(defun environment (name)
  (sb-ext:posix-getenv name))
(defun environment-nonempty (name)
  (let ((value (environment name)))
    (and value (plusp (length value)) value)))
(defun environment-path (name &optional suffix)
  (let ((value (environment-nonempty name)))
    (and value (concatenate 'string value (or suffix "")))))
(defun home-directory ()
  (or (environment-nonempty "HOME")
      (let ((home (user-homedir-pathname))) (and home (namestring home)))))
(defun arguments ()
  "The command line, minus the wrapper's separator when there is one. The saved
image receives its words as they are; the script wrapper leaves a leading --."
  (let ((argv (rest sb-ext:*posix-argv*)))
    (when (equal (first argv) "--end-runtime-options")
      (setf argv (rest argv)))
    (if (equal (first argv) "--") (rest argv) argv)))

(defun parse (arguments)
  "Values: the verb and the options as a plist. The first word that is not an
option is the verb; the rest are its arguments."
  (multiple-value-bind (options words) (scan arguments '() '())
    (let ((verb (or (flag-verb options) (word-verb words))))
      (values verb (append options (list :positional (positional-words options words)))))))

(defun positional-words (options words)
  "The words after the verb, or every word when a flag named the verb."
  (if (flag-verb options) words (rest words)))
(defun scan (arguments options words)
  "Values: the options found and the words left, in order. A -- word ends
option scanning: every later word is for the verb, whatever it begins with."
  (cond ((null arguments) (values options (nreverse words)))
        ((string= (first arguments) "--")
         (values options (append (nreverse words) (rest arguments))))
        (t (multiple-value-bind (option new-options rest)
               (read-option (first arguments) (rest arguments) options)
             (scan rest new-options (if option words (cons (first arguments) words)))))))
(defun read-option (argument arguments options)
  "Values: whether ARGUMENT was an option, the updated OPTIONS, and the words left."
  (let ((value-option (assoc argument *value-options* :test #'string=)))
    (if value-option
        (read-value-option value-option arguments options)
        (read-simple-option argument arguments options))))
(defun read-simple-option (argument arguments options)
  (let ((flag-option (assoc argument *flag-options* :test #'string=)))
    (cond
      (flag-option (setf (getf options (cdr flag-option)) t)
                   (values t options arguments))
      ((option-p argument)
       (fail 'config-error "unexpected argument ~s (try --help)" argument))
      (t (values nil options arguments)))))
(defun read-value-option (option arguments options)
  (unless arguments
    (fail 'config-error "~a needs a value (try --help)" (car option)))
  (setf (getf options (cdr option)) (first arguments))
  (values t options (rest arguments)))
(defun flag-verb (options)
  (cond ((getf options :help) :help)
        ((getf options :version) :version)))
(defun word-verb (words)
  (and words (intern (string-upcase (first words)) :keyword)))
(defun option-p (argument)
  "Does ARGUMENT look like an option rather than a word for a verb?"
  (and (>= (length argument) 2)
       (string= argument "--" :end1 2 :end2 2)))
