(in-package :shtar.reader)

(defun read-and-eval-file (path)
  "Read PATH form by form and evaluate each in the config package.

Evaluating is the point: the config file is Common Lisp, so `if', `dolist',
`mapcar', `let', `defun' and `defmacro' work with no feature added. The verbs
only *record* what was asked for, so evaluating a file never touches the machine."
  (let ((here (princ-to-string path)))
    (check-include-cycle here)
    (push here *include-stack*)
    (unwind-protect (eval-file-text (slurp path) here)
      (pop *include-stack*))))

(defun check-include-cycle (here)
  (when (member here *include-stack* :test #'string=)
    (fail 'config-error "~a includes itself: ~{~a~^ -> ~}"
          here (reverse (cons here *include-stack*))))
  (when (>= (length *include-stack*) *max-include-depth*)
    (fail 'config-error "~a includes files nested too deeply: ~{~a~^ -> ~}"
          here (reverse (cons here *include-stack*)))))

(defun eval-file-text (text here)
  (when (too-deep-p text)
    (fail 'config-error "~a: forms nest deeper than ~a parentheses" here *max-depth*))
  (with-input-from-string (in text)
    (eval-forms in text here (gensym "EOF"))))

(defun eval-forms (in text here eof)
  (let ((site-at (line-tracker text here)))
    (loop for position = (file-position in)
          for site = (funcall site-at (form-start text position))
          for form = (read-form in site eof)
          until (eq form eof)
          do (eval-form form (find-package :shtar-user) site))))

(defun read-form (in site eof)
  (let ((*package* (find-package :shtar-user))
        (*site* site)
        (*read-eval* t))
    (handler-case (read in nil eof)
      (sb-sys:interactive-interrupt (condition) (error condition))
      (error (condition)
        (fail 'config-error "cannot read a form here: ~a" (shtar.text:brief condition)))
      (serious-condition (condition)
        (fail 'config-error "cannot read a form here: ~a" (shtar.text:brief condition))))))
