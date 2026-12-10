(in-package :shtar.run)

(defun probe (statement)
  "Is STATEMENT already true? :satisfied, :missing, or :unknown (no check)."
  (let ((backend (find-backend (stmt-backend statement))))
    (if (null (check-command backend statement))
        :unknown
        (multiple-value-bind (done detail)
            (perform backend :check (stmt-args statement))
          (interpret-probe statement done detail)))))

(defun check-command (backend statement)
  "The command that asks BACKEND whether STATEMENT is true, or NIL."
  (or (backend-lisp backend)
      (command-for backend :check (stmt-args statement))))

(defun interpret-probe (statement done detail)
  (declare (ignore detail))
  (if (eq done (not (stmt-inverted statement))) :satisfied :missing))
