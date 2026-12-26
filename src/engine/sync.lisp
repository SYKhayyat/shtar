(in-package :shtar.engine)

(defun sync-all (statements &key prune)
  (with-record-held (sync-all-held statements prune)))

(defun sync-all-held (statements prune)
  (begin-facts)
  (unwind-protect (sync-remembered statements prune)
    (end-facts)))

(defun sync-remembered (statements prune)
  (ask-before-sync statements prune)
  (let* ((recording (recording-p))
         (entries (and recording (record-entries)))
         (table (and recording (entry-table entries))))
    (unwind-protect
         (progn
           (setf *recorder* (and recording (make-recorder :entries entries)))
           (finish-sync statements entries table prune recording))
      (setf *recorder* nil))))

(defun ask-before-sync (statements prune)
  "The one hook whose answer is read: a string stops the sync before it starts."
  (let ((reason (or (guard statements prune)
                    (when (hooks :before-sync)
                      (ask-hooks :before-sync (plan statements prune))))))
    (when reason
      (fail 'run-error "sync stopped before changing anything: ~a" reason))))

(defun finish-sync (statements entries table prune recording)
  (let ((results (when recording (remove-orphans statements entries table))))
    (setf results (append results
                          (run-phases statements (lambda (group) (sync-group group table)))))
    (when prune
      (setf results (append results (prune statements))))
    (run-hooks :sync-finished results)
    results))

(defun sync-group (group table)
  "One backend's statements, in file order; :on-failure can end the group early."
  (let ((backend (find-backend (car group))))
    (nreverse (sync-pairs (cdr group) backend table))))

(defun sync-pairs (pairs backend table)
  "The results for PAIRS, stopping when a policy says so. Nothing is dropped."
  (let ((stopped nil)
        (results '()))
    (dolist (pair pairs)
      (let ((result (sync-pair pair stopped table)))
        (push result results)
        (remember (cdr result))
        (setf stopped (or stopped (stop-after-p backend pair result)))))
    results))

(defun sync-pair (pair stopped table)
  (if stopped
      (skipped-after-stop pair)
      (sync-one (car pair) (cdr pair) table)))

(defun skipped-after-stop (pair)
  (cons (car pair)
        (make-result (cdr pair) :skipped
                     "not attempted: an earlier statement asked to stop")))

(defun sync-one (index statement table)
  (let* ((*site* (stmt-site statement))
         (*lock* (recorded-lock table statement))
         (backend (find-backend (stmt-backend statement))))
    (cons index (guarded-sync backend statement table))))

(defun stop-after-p (backend pair result)
  "Did this failure ask for the rest of the backend to be skipped?"
  (and (eq (result-state (cdr result)) :failed)
       (stop-requested-p backend (cdr pair) (cdr result))))
