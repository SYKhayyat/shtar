;;;; guard -- a sync that would remove too much stops before it changes anything.
;;;;
;;;;   (include "guard")
;;;;   (setf *guard-limit* 3)                     ; default 10 removals per sync
;;;;   (push "apt openssh-server" *protected*)    ; never removed, at any count
;;;;
;;;; One run past it: SHTAR_GUARD=off shtar sync. The price: a guarded sync
;;;; checks everything once more first, because the plan is a check.

(defvar *guard-limit* 10)
(defvar *protected* '())

(defun guard-removal-p (result)
  (or (eq (result-state result) :orphan)
      (and (eq (result-state result) :missing) (result-inverted result))))

(defun guard-name (result)
  (format nil "~a~{ ~a~}" (result-backend result) (mapcar #'arg-string (result-args result))))

(defun guard (plan)
  (unless (equal (sb-ext:posix-getenv "SHTAR_GUARD") "off")
    (let* ((removals (mapcar #'guard-name (remove-if-not #'guard-removal-p plan)))
           (protected (intersection removals *protected* :test #'string=)))
      (cond (protected
             (format nil "it would remove ~{~a~^, ~}, which *protected* names" protected))
            ((> (length removals) *guard-limit*)
             (format nil "it would remove ~a things, more than *guard-limit* (~a): ~{~a~^, ~}. SHTAR_GUARD=off allows it once"
                     (length removals) *guard-limit* removals))))))

(add-hook :before-sync 'guard)
