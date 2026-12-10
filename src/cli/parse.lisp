(in-package :shtar.cli)

(defparameter *value-options*
  '(("--config" . :config) ("--dir" . :dir) ("--backend-dir" . :backend-dir)
    ("--lib-dir" . :lib-dir) ("--record" . :record))
  "Long options that take the next word as their value.")

(defparameter *flag-options*
  '(("--prune" . :prune) ("--no-record" . :no-record))
  "Long options that are their own value.")

(defparameter *verb-options*
  '(("--help" . :help) ("--version" . :version))
  "Long options that stand for a verb.")

(defun parse (arguments)
  "Values: the verb and the options as a plist. The first word that is not an
option is the verb; the rest are its arguments."
  (let ((verb nil)
        (options '())
        (positional '()))
    (loop while arguments
          do (multiple-value-setq (verb options positional arguments)
               (read-word (pop arguments) arguments verb options positional)))
    (setf (getf options :positional) (nreverse positional))
    (values verb options)))

(defun read-word (argument arguments verb options positional)
  "Read one word. Values: the verb, the options, the positional words, and what
is left of ARGUMENTS -- which a value option shortens by one."
  (let ((value-option (assoc argument *value-options* :test #'string=))
        (flag-option (assoc argument *flag-options* :test #'string=))
        (verb-option (assoc argument *verb-options* :test #'string=)))
    (cond
      (value-option (read-value-option value-option arguments verb options positional))
      (flag-option (setf (getf options (cdr flag-option)) t)
                   (values verb options positional arguments))
      (verb-option (values (cdr verb-option) options positional arguments))
      ((option-p argument)
       (fail 'config-error "unexpected argument ~s (try --help)" argument))
      (verb (push argument positional)
            (values verb options positional arguments))
      (t (values (intern (string-upcase argument) :keyword)
                 options positional arguments)))))

(defun read-value-option (option arguments verb options positional)
  (unless arguments
    (fail 'config-error "~a needs a value (try --help)" (car option)))
  (setf (getf options (cdr option)) (first arguments))
  (values verb options positional (rest arguments)))

(defun option-p (argument)
  "Does ARGUMENT look like an option rather than a word for a verb?"
  (and (search "--" argument) t))
