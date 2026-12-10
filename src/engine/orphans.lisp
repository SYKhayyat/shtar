(in-package :shtar.engine)

(defun remove-orphans (statements entries table)
  "Revert what shtar installed and the file no longer declares. Each goes through
the path an (absent ...) line takes -- :when, :retry, :on-failure, hooks -- so
deletion and ABSENT are one mechanism."
  (multiple-value-bind (runnable results) (classify-orphans statements entries)
    (mapc #'remember results)
    (append (nreverse results)
            (renamed-results
             (run-phases (nreverse runnable)
                         (lambda (group) (sync-group group table))
                         :reverse t)))))

(defun classify-orphans (statements entries)
  "Values: the statements that can be reverted, and the results that need none."
  (let ((runnable '())
        (results '()))
    (dolist (entry (orphans statements entries))
      (let* ((statement (entry-statement entry))
             (name (getf entry :backend))
             (backend (and (member name (backend-names) :test #'string=)
                           (find-backend name))))
        (cond ((null backend)
               (push (missing-backend-result statement name) results))
              ((not (can-revert-p backend))
               (push (forgotten-result statement name) results))
              (t (push statement runnable)))))
    (values runnable results)))

(defun can-revert-p (backend)
  (or (backend-revert backend) (backend-run backend) (backend-lisp backend)))

(defun missing-backend-result (statement name)
  (make-result statement :skipped
               (format nil "backend ~s is gone, so this cannot be removed; it stays in the record"
                       name)))

(defun forgotten-result (statement name)
  (make-result statement :forgotten
               (format nil "no longer in the file, and backend ~s cannot revert: left in place, dropped from the record"
                       name)))

(defun renamed-results (results)
  "A reverted orphan is a removal, not a change."
  (mapcar (lambda (result)
            (case (result-state result)
              (:changed
               (make-result (result-stmt result) :pruned
                            (format nil "no longer in the file: ~a"
                                    (result-detail result))))
              (:ok
               (make-result (result-stmt result) :pruned
                            "no longer in the file, and already gone"))
              (t result)))
          results))
