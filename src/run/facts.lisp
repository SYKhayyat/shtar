;;;; Answers remembered for one sync, forgotten when an action changes the machine.
(in-package :shtar.run)
(defvar *facts* nil
  "The answers this sync remembers, or NIL when not remembering.")
(defvar *facts-generation* 0
  "Bumped on every change, so an answer asked before it is not stored.")
(defvar *facts-lock* (sb-thread:make-mutex :name "shtar facts"))
(defun begin-facts ()
  "Start remembering answers for one sync."
  (setf *facts* (make-hash-table :test 'equal) *facts-generation* 0))
(defun end-facts ()
  "Forget everything: the sync is over."
  (setf *facts* nil))
(defun forget-facts ()
  "Something changed: nothing asked before it is still true."
  (sb-thread:with-mutex (*facts-lock*)
    (incf *facts-generation*)
    (when *facts* (clrhash *facts*))))
(defun lookup-fact (key)
  "Values: value, detail, and whether KEY was remembered."
  (sb-thread:with-mutex (*facts-lock*)
    (let ((entry (and *facts* (gethash key *facts*))))
      (if entry (values (second entry) (third entry) t) (values nil nil nil)))))
(defun store-fact (key generation value detail)
  "Remember KEY's answer, unless something changed while it was asked."
  (sb-thread:with-mutex (*facts-lock*)
    (when (and *facts* (= generation *facts-generation*))
      (setf (gethash key *facts*) (list t value detail)))))
(defun call-fact (key thunk)
  "THUNK's two values, remembered under KEY while a sync remembers."
  (let ((generation *facts-generation*))
    (multiple-value-bind (value detail found) (lookup-fact key)
      (if found (values value detail)
          (probe-once key thunk generation)))))
(defun probe-once (key thunk generation)
  "Ask THUNK and remember its values when nothing changed meanwhile."
  (multiple-value-bind (value detail) (funcall thunk)
    (store-fact key generation value detail)
    (values value detail)))
