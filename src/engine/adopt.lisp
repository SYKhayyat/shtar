(in-package :shtar.engine)

(defun adopt (name)
  "Print the statements that would declare what a listable backend already provides.
The way in: adopt a machine, then delete what you did not want."
  (let ((backend (find-backend name)))
    (unless (can-list-p backend)
      (fail 'backend-error "backend ~s cannot list what it provides, so there is nothing to adopt" name))
    (handler-case (adopt-output backend (items backend))
      (run-error (condition)
        (fail 'backend-error "backend ~s cannot list what it provides: ~a" name condition)))))

(defun adopt-output (backend present)
  (with-output-to-string (out)
    (dolist (item present)
      (format out "(~a ~s)~%" (verb-name (backend-name backend)) item))))
