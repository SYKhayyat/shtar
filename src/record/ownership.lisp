;;;; Letting go of a thing, or taking it on, without touching the machine.

(in-package :shtar.record)

(defun forget (backend &rest args)
  "Drop BACKEND ARGS from this config's record without reverting it: what was
installed stays installed, and deleting its line no longer takes it out. From
the shell: shtar forget apt ripgrep. Returns a line saying what happened."
  (unless (recording-p)
    (fail 'config-error "forget needs a record, and this run keeps none"))
  (with-record-held (forget-held (spoken-key backend args))))

(defun forget-held (key)
  (let* ((entries (record-entries))
         (kept (remove key entries :key #'entry-key :test #'equal)))
    (if (= (length kept) (length entries))
        (format nil "nothing recorded for ~{~a~^ ~}" key)
        (progn
          (save-entries kept)
          (format nil "forgot ~{~a~^ ~}: left installed, no longer shtar's to remove"
                  key)))))

(defun claim (backend &rest args)
  "Record BACKEND ARGS as shtar's, so deleting its line removes it -- for what
you installed by hand and now want managed as if shtar had. Nothing is checked
or installed; the claim is your word."
  (unless (recording-p)
    (fail 'config-error "claim needs a record, and this run keeps none"))
  (with-record-held (claim-held (spoken-key backend args))))

(defun claim-held (key)
  (let* ((entries (record-entries))
         (old (find key entries :key #'entry-key :test #'equal))
         (entry (claimed-entry key old)))
    (save-entries (if old (substitute entry old entries) (append entries (list entry))))
    (format nil "claimed ~{~a~^ ~}: deleting its line will remove it" key)))

(defun claimed-entry (key old)
  (append (list :backend (car key) :args (cdr key) :owned t)
          (and (getf old :lock) (list :lock (getf old :lock)))))
