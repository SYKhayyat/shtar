(in-package :shtar.engine)

;;; Written after each change rather than once at the end: Ctrl-C on a slow
;;; manager is the ordinary way a sync ends early, and a run that is interrupted
;;; must still own what it installed -- otherwise its lines cannot take those
;;; things back out. A mutex, because two backends can finish at once.

(defstruct (recorder (:constructor make-recorder) (:conc-name recorder-))
  (entries nil)
  (mutex (sb-thread:make-mutex :name "record")))

(defvar *recorder* nil
  "The record being kept as this run goes, or NIL. A global and not a binding:
backends converge in threads, and a thread does not inherit a dynamic binding.")

(defun remember (result)
  (when *recorder*
    (let ((recorder *recorder*))
      (sb-thread:with-mutex ((recorder-mutex recorder))
        (record-result recorder result)))))

(defun record-result (recorder result)
  (setf (recorder-entries recorder)
        (next-entries (recorder-entries recorder) (list result)))
  (save-quietly recorder))

(defun save-quietly (recorder)
  (handler-case (save-entries (recorder-entries recorder))
    (error (condition)
      (format *error-output*
              "shtar: the record could not be written (~a). What this run installed will not be removed when its line is.~%"
              condition))))
