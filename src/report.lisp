;;;; report.lisp -- results in, lines out.

(in-package :shtar.report)

(defparameter *tags*
  '((:ok . "[ ok ]") (:missing . "[ -- ]") (:changed . "[chg ]")
    (:pruned . "[rm  ]") (:drift . "[drift]") (:unknown . "[ ? ]")
    (:failed . "[FAIL]") (:skipped . "[skip]")
    (:orphan . "[orph]") (:forgotten . "[forg]"))
  "Deliberately plain and fixed-width: the output is read by an eye, and a tag
that changes width between runs makes a diff of two runs unreadable.")

(defun tag (state)
  (or (cdr (assoc state *tags*)) "[?????]"))

(defun print-results (results &key (stream *standard-output*))
  (let ((width (max 6 (loop for result in results
                            maximize (length (stmt-backend (result-stmt result)))))))
    (dolist (result results)
      (let* ((statement (result-stmt result))
             (args (join-args (mapcar #'arg-string (stmt-args statement))))
             (state (result-state result)))
        (format stream "~a ~va  ~a~%" (tag state) width (stmt-backend statement) args)
        (when (and (result-detail result)
                   (member state '(:changed :pruned :failed :drift :skipped :orphan :forgotten)))
          (format stream "       ~a~%" (result-detail result))))))
  (values))

(defun count-state (results state)
  (count state results :key #'result-state))

(defun failed-count (results)
  (count-state results :failed))

(defun unsatisfied (results)
  "States that mean the machine does not match the file."
  (member-results results '(:missing :failed :drift :orphan)))

(defun member-results (results states)
  (remove-if-not (lambda (r) (member (result-state r) states)) results))

(defun summary-line (results &key (stream *standard-output*))
  (let ((parts (loop for (label . state)
                       in '(("ok" . :ok) ("missing" . :missing) ("changed" . :changed)
                            ("removed" . :pruned) ("drift" . :drift)
                            ("to remove" . :orphan) ("forgotten" . :forgotten)
                            ("unknown" . :unknown) ("failed" . :failed))
                     for n = (count-state results state)
                     when (plusp n)
                       collect (format nil "~a ~a" n label))))
    (format stream "~%~a statement~:p: ~a~%"
            (length results)
            (if parts (format nil "~{~a~^, ~}" parts) "nothing to do")))
  (values))

;;; A report is a function you write: shtar check-json, with check-all and these.
(defun result-backend (result) (stmt-backend (result-stmt result)))
(defun result-args (result) (stmt-args (result-stmt result)))
(defun result-inverted (result) (stmt-inverted (result-stmt result)))
;; result-lock comes from the engine: what the backend's :lock said this run

(eval-when (:load-toplevel :execute)
  (let ((package (find-package :shtar-user)))
    (dolist (symbol '(result-backend result-args result-inverted result-lock))
      (import symbol package))))
