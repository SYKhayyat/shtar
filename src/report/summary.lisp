(in-package :shtar.report)

(defparameter *summary-states*
  '(("ok" . :ok) ("missing" . :missing) ("changed" . :changed)
    ("removed" . :pruned) ("drift" . :drift)
    ("to remove" . :orphan) ("forgotten" . :forgotten) ("skipped" . :skipped)
    ("unknown" . :unknown) ("failed" . :failed)))

(defun summary-line (results &key (stream *standard-output*))
  (let ((parts (summary-parts results)))
    (format stream "~%~a statement~:p: ~a~%"
            (length results)
            (if parts (format nil "~{~a~^, ~}" parts) "nothing to do")))
  (values))

(defun summary-parts (results)
  (loop for (label . state) in *summary-states*
        for count = (count state results :key #'result-state)
        when (plusp count)
          collect (format nil "~a ~a" count label)))

(defun failed-count (results)
  (count :failed results :key #'result-state))

(defun unsatisfied (results)
  "States that mean the machine does not match the file; one it could not
verify is not fine."
  (remove-if-not (lambda (result)
                   (member (result-state result)
                           '(:missing :failed :drift :orphan :unknown)))
                 results))
