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
(defun arguments ()
  "The command line, minus the interpreter's own words. Works both for the
saved image (argv = shtar check ...) and the script wrapper (sbcl run.lisp ...)."
  (loop for argument in (rest sb-ext:*posix-argv*)
        unless (interpreter-word-p argument)
          collect argument))
(defun interpreter-word-p (argument)
  "Words that belong to the interpreter rather than to shtar."
  (or (string= argument "--")
      (string= argument "--end-runtime-options")
      (search "run.lisp" argument)))
(defun parse (arguments)
  "Values: the verb and the options as a plist. The first word that is not an
option is the verb; the rest are its arguments."
  (multiple-value-bind (options words) (scan arguments '() '())
    (values (or (flag-verb options) (word-verb words))
            (append options (list :positional (rest words))))))
(defun scan (arguments options words)
  "Values: the options found and the words left, in order."
  (if (null arguments)
      (values options (nreverse words))
      (multiple-value-bind (option new-options rest)
          (read-option (first arguments) (rest arguments) options)
        (scan rest new-options (if option words (cons (first arguments) words))))))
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
  (and (search "--" argument) t))
