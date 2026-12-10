(in-package :shtar.statement)

;;; A statement is a backend name, the arguments it was given, and the site it
;;; came from. That is all the tool ever knows about your file.
(defstruct (stmt (:constructor make-stmt (backend args inverted site)))
  (backend "" :read-only t)
  (args nil :read-only t)
  (inverted nil)          ; set by (absent ...)
  (site nil :read-only t))
