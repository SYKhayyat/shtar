(in-package :shtar.engine)

(defun check-all (statements)
  (let* ((entries (record-entries))
         (table (and (recording-p) (entry-table entries))))
    (append (run-phases statements (lambda (group) (check-group group table)))
            (check-orphans statements entries))))

(defun check-group (group table)
  (let ((*batch* (group-batch (find-backend (car group)) (cdr group))))
    (mapcar (lambda (pair) (check-one pair table)) (cdr group))))

(defun check-one (pair table)
  (let* ((statement (cdr pair))
         (backend (find-backend (stmt-backend statement)))
         (*site* (stmt-site statement)))
    (cons (car pair) (guarded-check backend statement table))))

(defun guarded-check (backend statement table)
  "A mistake in one statement is that statement's failure, not the run's."
  (handler-case (check-statement backend statement table)
    (shtar-error (condition)
      (make-result statement :failed (princ-to-string condition)))))

(defun check-statement (backend statement table)
  (if (applies-p backend statement)
      (check-probe backend statement table)
      (make-result statement :skipped nil)))

(defun check-probe (backend statement table)
  (case (or (batch-answer statement) (probe statement))
    (:satisfied (checked-satisfied backend statement table))
    (:missing (make-result statement :missing nil))
    (t (make-result statement :unknown nil))))

(defun checked-satisfied (backend statement table)
  (multiple-value-bind (now drift) (lock-drift backend statement table)
    (if drift
        (make-result statement :drift drift now)
        (make-result statement :ok nil now))))

(defun check-orphans (statements entries)
  "An owned entry whose line is gone. check says so now rather than letting sync
surprise anyone."
  (mapcar #'check-orphan (orphans statements entries)))

(defun check-orphan (entry)
  (let ((statement (entry-statement entry))
        (name (getf entry :backend)))
    (if (member name (backend-names) :test #'string=)
        (guarded-orphan-probe statement)
        (make-result statement :skipped
                     (format nil "no longer in the file, and backend ~s is gone, so it cannot be removed"
                             name)))))

(defun guarded-orphan-probe (statement)
  (handler-case (orphan-probe statement)
    (shtar-error (condition)
      (make-result statement :failed (princ-to-string condition)))))

(defun orphan-probe (statement)
  (if (eq (probe statement) :satisfied)
      (make-result statement :ok "no longer in the file, already gone")
      (make-result statement :orphan "no longer in the file; sync will remove it")))
