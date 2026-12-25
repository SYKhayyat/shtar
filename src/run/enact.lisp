;;;; Making a statement true. A failed apply whose program is not on this machine
;;;; is a :skip, not a failure: a config travels, and arriving where apt does not
;;;; exist is what travelling means. A manager that is here and said no is still a
;;;; failure. What says `this machine has no such manager' is that the check and
;;;; the apply are both gone -- `dpkg' and `apt-get' with neither present. One
;;;; absent program (`mkdir' off PATH) is a broken machine and stays a failure.

(in-package :shtar.run)

(defun enact (statement)
  "Make STATEMENT true (or, when inverted, untrue). Values: state and detail."
  (multiple-value-bind (state detail) (enact-statement statement)
    (when (eq state :changed) (forget-facts))
    (values state detail)))
(defun enact-action (statement)
  "The action that makes STATEMENT true: revert when it is absent, apply when not."
  (if (stmt-inverted statement) :revert :apply))
(defun enact-statement (statement)
  (let* ((backend (find-backend (stmt-backend statement)))
         (action (enact-action statement))
         (command (command-for backend action (stmt-args statement))))
    (if (and (null command) (not (backend-lisp backend)))
        (cannot-enact statement)
        (enact-command backend action statement command))))

(defun cannot-enact (statement)
  "The statement wants an action its backend cannot spell."
  (if (stmt-inverted statement)
      (values :failed
              (format nil "backend ~s has no revert command, so it cannot be absent"
                      (stmt-backend statement)))
      (values :failed
              (format nil "backend ~s has no apply command, so it cannot be made true"
                      (stmt-backend statement)))))

(defun enact-command (backend action statement command)
  "Skip a manager this machine does not have; otherwise run the command."
  (let ((absent (absent-manager-p backend action statement)))
    (if absent
        (values :skipped
                (format nil "this machine has no ~a, so ~a was not attempted"
                        absent command))
        (perform-enact backend action statement command))))

(defun perform-enact (backend action statement command)
  (multiple-value-bind (done detail) (perform backend action (stmt-args statement))
    (if done
        (values :changed (or detail command))
        (values :failed (or detail (said-no statement))))))

(defun said-no (statement)
  (format nil "backend ~s said no" (stmt-backend statement)))

(defun absent-manager-p (backend action statement)
  "The program this backend is missing, when it is missing at *both* ends."
  (let* ((args (stmt-args statement))
         (absent-now (missing (command-for backend action args))))
    (and absent-now
         (missing (command-for backend :check args))
         absent-now)))
