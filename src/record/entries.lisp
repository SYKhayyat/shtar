(in-package :shtar.record)

(defun record-entries (&optional (generation 0))
  "This config's entries, as plists. NIL when nothing is recorded or the run keeps
no record. Available in the config, so a report or a lockfile export is a function
you write over it. GENERATION 1 is the record before the last change, and so on."
  (when (and (recording-p) (probe-file (generation-path generation)))
    (copy-list (getf (section-for *record-key*
                                  (read-sections (generation-path generation)))
                     :entries))))

(defun save-entries (entries &key (keep-history t))
  "Replace this config's entries; every other config's are kept as they were."
  (when (and (recording-p) (not (equal entries (record-entries))))
    (write-sections (with-section (read-sections) *record-key* entries)
                    :keep-history keep-history)))

(defun section-for (key sections)
  (find key sections :key (lambda (section) (getf section :config)) :test #'equal))

(defun with-section (sections key entries)
  "SECTIONS with KEY holding ENTRIES, or without it when ENTRIES is empty."
  (let ((others (remove key sections
                        :key (lambda (section) (getf section :config))
                        :test #'equal)))
    (if entries
        (append others (list (list :config key :entries entries)))
        others)))
