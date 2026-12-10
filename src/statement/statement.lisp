;;;; A statement, and the list the config records into.
;;;;
;;;; A statement is a backend name, the arguments it was given, and the site it
;;;; came from. That is all the tool ever knows about your file. Statements are
;;;; recorded, never executed, while the config is read -- which is why check,
;;;; emit and sync share one reader: evaluating the file has no effect on the
;;;; machine, ever.

(in-package :shtar.statement)

(defstruct (stmt (:constructor make-stmt (backend args inverted site)))
  (backend "" :read-only t)
  (args nil :read-only t)
  (inverted nil)          ; set by (absent ...)
  (site nil :read-only t))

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
