;;;; Sections of the record whose config file is no longer there.
(in-package :shtar.record)
(defun require-record ()
  (unless *record-path*
    (fail 'config-error "forget needs a record, and this run keeps none")))
(defun dead-section-p (section)
  (let ((path (getf section :config)))
    (and path (not (probe-file path)))))
(defun dead-section-count (&optional (path *record-path*))
  (count-if #'dead-section-p (read-sections path)))
(defun without-section (sections key)
  (remove key sections :key (lambda (section) (getf section :config))
          :test #'equal))
(defun forget-config (key)
  "Drop the record section for KEY. Values: dropped-p and the number kept."
  (require-record)
  (with-record-held
    (let* ((sections (read-sections))
           (kept (without-section sections key))
           (dropped (/= (length kept) (length sections))))
      (when dropped (write-sections kept))
      (values dropped (length kept)))))
(defun forget-dead ()
  "Drop every record section whose config file is gone. Values: dropped, kept."
  (require-record)
  (with-record-held
    (let* ((sections (read-sections))
           (kept (remove-if #'dead-section-p sections))
           (dropped (- (length sections) (length kept))))
      (when (plusp dropped) (write-sections kept))
      (values dropped (length kept)))))
