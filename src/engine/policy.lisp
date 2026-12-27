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
    (sb-sys:interactive-interrupt (condition) (error condition))
    (serious-condition (condition)
      (fail 'config-error "backend ~s: :~(~a~) function signalled: ~a"
            (backend-name backend) what condition))))

(defvar *guard-limit* 10)
(defvar *protected* '())

(defun guard-removals (plan)
  (loop for result in plan
        when (or (eq (result-state result) :orphan)
                 (and (eq (result-state result) :missing)
                      (stmt-inverted (result-stmt result))))
          collect (shtar.text:home-fold (format nil "~a~{ ~a~}" (stmt-backend (result-stmt result))
                                                (mapcar #'arg-string (stmt-args (result-stmt result)))))))

(defun guard (statements prune &optional (entries (record-entries)))
  "Stop a sync that would remove too much; SHTAR_GUARD=off lets one through."
  (unless (equal (sb-ext:posix-getenv "SHTAR_GUARD") "off")
    (guard-answer (removal-plan statements prune entries))))

(defun guard-answer (plan)
  (let* ((removals (remove-duplicates (guard-removals plan) :test #'string= :from-end t))
         (protected (intersection removals (mapcar #'shtar.text:home-fold *protected*) :test #'string=)))
    (cond (protected
           (format nil "it would remove ~{~a~^, ~}, which *protected* names. SHTAR_GUARD=off lets one run through"
                   protected))
          ((and *guard-limit* (> (length removals) *guard-limit*))
           (format nil "it would remove ~a things, more than *guard-limit* (~a): ~{~a~^, ~}. SHTAR_GUARD=off lets one run through"
                   (length removals) *guard-limit* removals)))))
