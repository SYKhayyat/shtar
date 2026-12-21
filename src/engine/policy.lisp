;;;; The opinions the engine would otherwise hold: :when and :on-failure.

(in-package :shtar.engine)

(defun policy-function (backend designator what)
  "DESIGNATOR as a function, or a config error naming the backend and the policy.
A policy is a function *the config defines*, so the tool never guesses what your
opinion is -- it asks it. A symbol is resolved at call time, so redefining it in
the config takes effect on the next run."
  (resolve-function designator what (backend-name backend)))

(defun applies-p (backend statement)
  "Whether :when says the statement belongs on this machine, now."
  (let ((decide (policy-function backend (backend-when backend) :when)))
    (or (null decide) (and (policy-answer decide statement backend :when) t))))

(defun stop-requested-p (backend statement result)
  "Whether :on-failure says to leave the rest of this backend alone."
  (let ((decide (policy-function backend (backend-on-failure backend) :on-failure)))
    (and decide (eq :stop (policy-answer decide statement backend :on-failure result)))))

(defun policy-answer (decide statement backend what &rest extra)
  "DECIDE called on STATEMENT and EXTRA; a mistake in it is a config error."
  (handler-case (apply decide statement extra)
    (error (condition)
      (fail 'config-error "backend ~s: :~(~a~) function signalled: ~a"
            (backend-name backend) what condition))))
