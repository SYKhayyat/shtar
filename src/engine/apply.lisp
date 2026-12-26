(in-package :shtar.engine)
(defun guarded-sync (backend statement table)
  "A mistake in one statement is that statement's failure, not the run's."
  (handler-case (sync-statement backend statement table)
    (shtar-error (condition)
      (make-result statement :failed (princ-to-string condition)))))
(defun sync-statement (backend statement table)
  (cond
    ((not (applies-p backend statement))
     (make-result statement :skipped "skipped: :when said not here"))
    (t (sync-probed backend statement table))))
(defun sync-probed (backend statement table)
  (multiple-value-bind (state detail) (probe statement)
    (case state
      (:satisfied (sync-satisfied backend statement table))
      (:failed (sync-probe-failed backend statement detail))
      (t (sync-apply backend statement table)))))
(defun sync-probe-failed (backend statement detail)
  "A check that could not run is not a statement that is absent."
  (let* ((absent (absent-manager-p backend (enact-action statement) statement))
         (command (command-for backend (enact-action statement) (stmt-args statement))))
    (if absent
        (make-result statement :skipped
                     (format nil "this machine has no ~a, so ~a was not attempted"
                             absent command))
        (make-result statement :failed detail))))
(defun sync-satisfied (backend statement table)
  (run-hooks :statement-ok statement)
  (multiple-value-bind (now drift) (lock-drift backend statement table)
    (if drift
        (make-result statement :drift
                     (format nil "~a; the record now says ~a" drift now) now)
        (make-result statement :ok nil now))))
(defun sync-apply (backend statement table)
  (let ((result (attempt-with-retry statement backend)))
    (when (and table
               (eq (result-state result) :changed)
               (not (stmt-inverted statement)))
      (setf (result-lock result)
            (and (lock-capable-p backend) (lock-of statement)))
      (remember-lock result))
    result))
(defun attempt-with-retry (statement backend)
  "Apply, and apply again while :retry allows it and the failure looks retryable
(a backend's own command failed, not a config error)."
  (multiple-value-bind (state detail attempt) (attempt-loop statement backend)
    (attempt-result statement detail attempt state)))
(defun attempt-loop (statement backend)
  (let ((attempts (1+ (or (backend-retry backend) 0)))
        (attempt 0) (state :failed) (detail nil))
    (loop (incf attempt)
          (multiple-value-setq (state detail) (enact statement))
          (when (or (not (eq state :failed)) (>= attempt attempts))
            (return (values state detail attempt))))))
(defun attempt-result (statement detail attempt state)
  (cond
    ((eq state :changed)
     (let ((result (make-result statement :changed (retry-detail detail attempt))))
       (remember result)
       (run-hooks :statement-changed statement detail)
       result))
    ((eq state :skipped) (make-result statement :skipped detail))
    (t (run-hooks :statement-failed statement detail)
       (make-result statement state detail))))
(defun retry-detail (detail attempt)
  (if (> attempt 1)
      (format nil "~a (attempt ~a)" detail attempt)
      detail))
