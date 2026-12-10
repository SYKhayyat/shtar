;;;; Statements are recorded, never executed, while the config is being read.
;;;; That is why check, emit and sync share one reader: evaluating the file has
;;;; no effect on the machine, ever.

(in-package :shtar.statement)

(defvar *statements* '())

(defun record (backend args)
  (let ((statement (make-stmt backend args nil *site*)))
    (push statement *statements*)
    statement))

(defun statements ()
  "The statements read so far, in file order. Available in the config file."
  (reverse *statements*))

(defun clear-statements ()
  (setf *statements* '()))
