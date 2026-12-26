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
  (shtar.record:with-record-held
    (with-output-to-string (out)
      (dolist (n (cons 0 (record-generations)))
        (let* ((newer (history-owned n))
               (older (history-owned (1+ n)))
               (kept (or (zerop n) (member (1+ n) (record-generations)))))
          (format out "~:[~a~;now~*~]: ~a~%" (zerop n) n
                  (if kept
                      (format nil "~{+~a ~}~{-~a ~}"
                              (set-difference newer older :test #'string=)
                              (set-difference older newer :test #'string=))
                      (format nil "~{~a ~}" newer))))))))

(defun rollback-backend (entry n)
  (let* ((name (getf entry :backend))
         (symbol (find-symbol (string-upcase name) :shtar-user)))
    (unless (and symbol (fboundp symbol)
                 (eq (symbol-package symbol) (find-package :shtar-user)))
      (shtar.conditions:fail 'shtar.conditions:config-error
                             "backend ~a is not defined in this config, so rollback cannot rebuild generation ~a" name n))
    (apply symbol (getf entry :args))))

(defun rollback-statements (n)
  (loop for e in (record-entries n)
        when (getf e :owned) collect (rollback-backend e n)))

(defun rollback-number (generation arguments)
  (unless (<= (length arguments) 1)
    (shtar.conditions:fail 'shtar.conditions:config-error
                           "rollback needs one generation number, got ~{~s~^ ~}" arguments))
  (handler-case (parse-integer generation)
    (error ()
      (shtar.conditions:fail 'shtar.conditions:config-error
                             "rollback needs one generation number, got ~s" generation))))

(defun rollback (&rest arguments)
  (let ((n (rollback-number (or (cl:first arguments) "1") arguments)))
    (shtar.record:with-record-held
      (if (not (member n (record-generations)))
          (format nil "no record ~a kept; shtar history lists them" n)
          (let ((results (shtar.engine:sync-all-held (rollback-statements n) nil)))
            (print-results results)
            (summary-line results)
            (if (plusp (shtar.report:failed-count results)) 1 0))))))
