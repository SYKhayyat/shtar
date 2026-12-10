;;;; Where the form being evaluated came from.

(in-package :shtar.conditions)

(defvar *site* nil
  "The (file . line) of the form currently being evaluated. The reader binds
this; every statement captures it; every error reports it.")

(defun error-where (condition)
  "\"file:line\", or NIL when the failure has no place in a file."
  (let ((file (error-file condition))
        (line (error-line condition)))
    (cond ((and file line) (format nil "~a:~a" file line))
          (file (princ-to-string file))
          (t nil))))
