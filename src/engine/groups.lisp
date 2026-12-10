;;;; Grouping statements by backend. The group is the unit of a thread, which is
;;;; what makes `apt' serial against itself and parallel against `cargo' -- the
;;;; lock that breaks is always a backend's own lock.

(in-package :shtar.engine)

(defun indexed (statements)
  (loop for statement in statements for index from 0
        collect (cons index statement)))

(defun groups-of (pairs)
  "Group (index . statement) pairs by backend, first-appearance order preserved."
  (let ((order '())
        (table (make-hash-table :test 'equal)))
    (dolist (pair pairs)
      (setf order (add-to-group pair order table)))
    (mapcar (lambda (name) (cons name (nreverse (gethash name table))))
            (nreverse order))))

(defun add-to-group (pair order table)
  "Put PAIR in TABLE, and return ORDER with its backend named once."
  (let ((name (stmt-backend (cdr pair))))
    (unless (gethash name table)
      (push name order)
      (setf (gethash name table) '()))
    (push pair (gethash name table))
    order))
