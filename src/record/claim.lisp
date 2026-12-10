(in-package :shtar.record)

(defun claim (backend &rest args)
  "The other direction: record BACKEND ARGS as shtar's, so deleting its line
removes it -- for what you installed by hand and now want managed as if shtar
had. Nothing is checked or installed; the claim is your word. From the shell:
shtar claim apt ripgrep. A config can claim what ADOPT finds."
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
