(in-package :shtar.report)

(defparameter *tags*
  '((:ok . "[ ok ]") (:missing . "[ -- ]") (:changed . "[chg ]")
    (:pruned . "[rm  ]") (:drift . "[drift]") (:unknown . "[ ? ]")
    (:failed . "[FAIL]") (:skipped . "[skip]")
    (:orphan . "[orph]") (:forgotten . "[forg]"))
  "Fixed-width on purpose: a tag that changes width makes two runs hard to diff.")

(defun tag (state)
  (or (cdr (assoc state *tags*)) "[?????]"))

(defun print-results (results &key (stream *standard-output*))
  (let ((width (backend-width results)))
    (dolist (result results)
      (print-result result width stream)))
  (values))

(defun backend-width (results)
  (max 6 (loop for result in results
               maximize (length (stmt-backend (result-stmt result))))))

(defun print-result (result width stream)
  (let ((statement (result-stmt result)))
    (format stream "~a ~va  ~a~@[  (~a)~]~%" (tag (result-state result)) width
            (stmt-backend statement)
            (join-args (mapcar #'arg-string (stmt-args statement)))
            (site-label statement))
    (when (detail-worthy-p result)
      (format stream "       ~a~%" (result-detail result)))))

(defun detail-worthy-p (result)
  (and (result-detail result)
       (member (result-state result)
               '(:changed :pruned :failed :drift :skipped :orphan :forgotten))))

;;; A report is a function you write: shtar check-json, with check-all and these.
(defun result-backend (result) (stmt-backend (result-stmt result)))
(defun result-args (result) (stmt-args (result-stmt result)))
(defun result-inverted (result) (stmt-inverted (result-stmt result)))
