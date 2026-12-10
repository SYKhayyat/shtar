;;;; The record, as the engine sees it: a table keyed by statement.

(in-package :shtar.engine)

(defun entry-table (entries)
  (let ((table (make-hash-table :test 'equal)))
    (dolist (entry entries) (setf (gethash (entry-key entry) table) entry))
    table))

(defun recorded-lock (table statement)
  (and table (getf (gethash (statement-key statement) table) :lock)))

(defun lock-drift (backend statement table)
  "(values current-lock drift-detail). Drift is the backend's :lock answering
differently from the record -- a package upgraded under shtar, a checkout moved."
  (when (and table (not (stmt-inverted statement)) (lock-capable-p backend))
    (let ((now (lock-of statement))
          (was (recorded-lock table statement)))
      (values now
              (when (and was now (string/= was now))
                (format nil "locked at ~a, now ~a" was now))))))
