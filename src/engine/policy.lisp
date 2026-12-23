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

(defvar *guard-limit* 10)
(defvar *protected* '())

(defun guard-removal-p (result)
  (or (eq (result-state result) :orphan)
      (and (eq (result-state result) :missing)
           (stmt-inverted (result-stmt result)))))

(defun guard-name (result)
  (format nil "~a~{ ~a~}" (stmt-backend (result-stmt result))
          (mapcar #'arg-string (stmt-args (result-stmt result)))))

(defun guard (plan)
  (unless (equal (sb-ext:posix-getenv "SHTAR_GUARD") "off")
    (guard-answer plan)))

(defun guard-removals (plan)
  (mapcar #'guard-name (remove-if-not #'guard-removal-p plan)))

(defun guard-answer (plan)
  (let* ((removals (guard-removals plan))
         (protected (intersection removals *protected* :test #'string=)))
    (cond (protected (guard-protected protected))
          ((> (length removals) *guard-limit*) (guard-too-many removals)))))

(defun guard-protected (protected)
  (format nil "it would remove ~{~a~^, ~}, which *protected* names" protected))

(defun guard-too-many (removals)
  (format nil "it would remove ~a things, more than *guard-limit* (~a): ~{~a~^, ~}. SHTAR_GUARD=off allows it once"
          (length removals) *guard-limit* removals))

(add-hook :before-sync 'guard)
