(in-package :shtar.record)

(defun orphans (statements &optional (entries (record-entries)))
  "Owned entries whose statement is gone from the file. Only these are ever
removed for being absent: the record is a list of what shtar did, not of what
the machine has."
  (let ((declared (declared-keys statements)))
    (remove-if (lambda (entry)
                 (or (not (getf entry :owned))
                     (gethash (entry-key entry) declared)))
               entries)))

(defun declared-keys (statements)
  (let ((table (make-hash-table :test 'equal)))
    (dolist (statement statements)
      (setf (gethash (statement-key statement) table) t))
    table))

(defun orphan-statements (statements &optional (entries (record-entries)))
  "The orphans whose backend still exists and can revert them."
  (loop for entry in (orphans statements entries)
        for name = (getf entry :backend)
        for backend = (and (member name (backend-names) :test #'string=)
                           (find-backend name))
        when (and backend (or (backend-revert backend) (backend-run backend)
                              (backend-lisp backend)))
          collect (entry-statement entry)))
