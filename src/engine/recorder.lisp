;;;; The record as it changes, written after each change rather than once at the
;;;; end: Ctrl-C on a slow manager is the ordinary way a sync ends early, and a
;;;; run that is interrupted must still own what it installed. A mutex, because
;;;; two backends can finish at once.

(in-package :shtar.engine)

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

(defun remember-lock (result)
  "Amend the entry the early remember wrote with RESULT's lock, in place."
  (when *recorder*
    (let ((recorder *recorder*))
      (sb-thread:with-mutex ((recorder-mutex recorder))
        (setf (recorder-entries recorder)
              (next-entries (recorder-entries recorder) (list result)))
        (save-quietly recorder :keep-history nil)))))

(defun save-quietly (recorder &key (keep-history t))
  (handler-case (save-entries (recorder-entries recorder) :keep-history keep-history)
    (error (condition)
      (format *error-output*
              "shtar: the record could not be written (~a). What this run installed will not be removed when its line is.~%"
              condition))))

(defun next-entries (entries results)
  "The record after a run: an entry is written when shtar made a statement true,
refreshed when its lock is read, and dropped when the statement is made untrue
(ABSENT, deletion, --prune). A failure changes nothing."
  (let ((table (entry-table entries))
        (order (mapcar #'entry-key entries)))
    (dolist (result results)
      (setf order (apply-result table order result)))
    (ordered-entries table order)))

(defun ordered-entries (table order)
  (loop for key in order
        for entry = (gethash key table)
        when entry collect entry))

(defun apply-result (table order result)
  "Update TABLE for RESULT, and return ORDER, which gains a key when one is new."
  (let ((key (statement-key (result-stmt result))))
    (case (record-action result)
      (:forget (remhash key table) order)
      (:changed (store-changed table order result key))
      (:refresh (store-refreshed table order result key))
      (t order))))

(defun record-action (result)
  "What RESULT does to the record: :forget, :changed, :refresh, or :keep."
  (let ((state (result-state result)))
    (cond ((eq state :forgotten) :forget)
          ((stmt-inverted (result-stmt result)) (inverted-action state))
          ((eq state :changed) :changed)
          ((and (member state '(:ok :drift)) (result-lock result)) :refresh)
          (t :keep))))

(defun inverted-action (state)
  (if (member state '(:ok :changed :pruned)) :forget :keep))

(defun store-changed (table order result key)
  (store-entry table order key
               (make-entry (result-stmt result) :owned t
                                                  :lock (result-lock result))))

(defun store-refreshed (table order result key)
  (let ((old (gethash key table)))
    (store-entry table order key
                 (make-entry (result-stmt result) :owned (getf old :owned)
                                                    :lock (result-lock result)))))

(defun store-entry (table order key entry)
  (unless (gethash key table)
    (setf order (append order (list key))))
  (setf (gethash key table) entry)
  order)
