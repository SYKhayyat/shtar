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
