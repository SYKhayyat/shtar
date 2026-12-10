(in-package :shtar.engine)

(defun remove-orphans (statements entries table)
  "Revert what shtar installed and the file no longer declares."
  (multiple-value-bind (runnable results) (classify-orphans statements entries)
    (mapc #'remember results)
    (append (nreverse results)
            (renamed-results
             (run-phases (nreverse runnable)
                         (lambda (group) (sync-group group table))
                         :reverse t)))))

(defun classify-orphans (statements entries)
  "Values: the statements that can be reverted, and the results that need none."
  (loop for entry in (orphans statements entries)
        if (removable-p entry)
          collect (entry-statement entry) into runnable
        else
          collect (unremovable-result entry (entry-statement entry)) into results
        finally (return (values runnable results))))

(defun removable-p (entry)
  "Is this orphan's backend still here, and able to revert?"
  (let ((backend (backend-for entry)))
    (and backend (can-revert-p backend))))

(defun backend-for (entry)
  (let ((name (getf entry :backend)))
    (and (member name (backend-names) :test #'string=)
         (find-backend name))))

(defun unremovable-result (entry statement)
  "The result for an orphan that stays: whose backend is gone, or cannot revert."
  (let ((name (getf entry :backend)))
    (if (member name (backend-names) :test #'string=)
        (forgotten-result statement name)
        (missing-backend-result statement name))))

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
  (mapcar #'renamed-result results))

(defun renamed-result (result)
  (case (result-state result)
    (:changed (renamed-changed result))
    (:ok (make-result (result-stmt result) :pruned
                      "no longer in the file, and already gone"))
    (t result)))

(defun renamed-changed (result)
  (make-result (result-stmt result) :pruned
               (format nil "no longer in the file: ~a" (result-detail result))))
