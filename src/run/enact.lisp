(in-package :shtar.run)

(defun enact (statement)
  "Make STATEMENT true (or, when inverted, untrue). Returns (values state detail)
where state is :changed, :failed, :skipped or :drift.

A failed apply whose program is not on this machine is a :skip, not a failure:
a config is a thing that travels, and arriving where apt does not exist is what
travelling means. A manager that is here and said no is still a failure."
  (let* ((backend (find-backend (stmt-backend statement)))
         (action (if (stmt-inverted statement) :revert :apply))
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
      (values :drift
              (format nil "backend ~s has no apply command: reported, not repaired"
                      (stmt-backend statement)))))

(defun enact-command (backend action statement command)
  (multiple-value-bind (done detail) (perform backend action (stmt-args statement))
    (let ((absent (and (not done) (absent-manager-p backend action statement))))
      (cond
        (done (values :changed (or detail command)))
        (absent (values :skipped
                        (format nil "this machine has no ~a, so ~a was not attempted"
                                absent command)))
        (t (values :failed (or detail
                               (format nil "backend ~s said no"
                                       (stmt-backend statement)))))))))

(defun absent-manager-p (backend action statement)
  "The program this backend is missing, when it is missing at *both* ends.
One absent program is a broken machine, not a travelling config: `mkdir` gone from
PATH is a failure and stays one. What says `this machine has no such manager' is
that the check and the apply are both gone -- `dpkg` and `apt-get' with neither
present -- the only thing about a manager a template can be asked."
  (let* ((args (stmt-args statement))
         (absent-now (missing (command-for backend action args))))
    (and absent-now
         (missing (command-for backend :check args))
         absent-now)))
