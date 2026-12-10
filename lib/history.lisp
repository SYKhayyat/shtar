;;;; history -- what the last syncs changed, and going back to one of them.
;;;;
;;;;   (include "history")
;;;;   shtar history       each kept record, newest first: what it added (+), removed (-)
;;;;   shtar rollback 2    make the machine hold what shtar had installed two changes ago
;;;;
;;;; The file is still the truth: the next `shtar sync' puts back what the file
;;;; says. To keep a rollback, go back in the config's git history too.

(defun history-owned (generation)
  (loop for e in (record-entries generation)
        when (getf e :owned) collect (format nil "~a~{ ~a~}" (getf e :backend) (getf e :args))))

(defun history ()
  (with-output-to-string (out)
    (dolist (n (cons 0 (record-generations)))
      (let ((newer (history-owned n)) (older (history-owned (1+ n))))
        (format out "~:[~a~;now~*~]: ~{+~a ~}~{-~a ~}~%" (zerop n) n
                (set-difference newer older :test #'string=)
                (set-difference older newer :test #'string=))))))

(defun rollback (&optional (generation "1"))
  (let* ((n (parse-integer generation))
         (statements (loop for e in (record-entries n)
                           when (getf e :owned)
                             collect (apply (find-symbol (string-upcase (getf e :backend)) :shtar-user)
                                            (getf e :args)))))
    (if (not (member n (record-generations)))
        (format nil "no record ~a kept; shtar history lists them" n)
        (let ((results (sync-all statements)))
          (print-results results)
          (summary-line results)))))
