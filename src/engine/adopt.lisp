(in-package :shtar.engine)

(defun adopt (name)
  "Print the statements that would declare what a :list backend already provides.
The way in: adopt a machine, then delete what you did not want."
  (let ((backend (find-backend name)))
    (unless (or (backend-list backend) (backend-lisp backend))
      (fail 'backend-error "backend ~s cannot list what it provides, so there is nothing to adopt" name))
    (adopt-output backend (items backend))))

(defun adopt-output (backend present)
  (with-output-to-string (out)
    (dolist (item present)
      (format out "(~a ~s)~%" (backend-name backend) item))))
