(in-package :shtar.record)

(defun write-sections (sections &key (keep-history t))
  "Stage the new record and the old copy, commit the record, then rotate."
  (let* ((path (pathname *record-path*)) (state (list nil))
         (temporary (temporary-path *record-path*))
         (staged (and keep-history (staged-generation path))))
    (ensure-directories-exist path)
    (unwind-protect (sb-sys:without-interrupts
                      (commit-record path temporary staged sections state))
      (remove-staging temporary staged (car state)))))

(defun staged-generation (path)
  "The staged copy path for the old record, or NIL when no history is kept."
  (when (and (probe-file path) (plusp *generations*))
    (format nil "~a.staging" (generation-path 1))))

(defun commit-record (path temporary staged sections state)
  (write-forms temporary sections)
  (when staged (copy-file path staged))
  (rename-file temporary path)
  (setf (car state) t)
  (when staged (keep-generation staged)))

(defun remove-staging (temporary staged committed)
  (when temporary (ignore-errors (delete-file temporary)))
  (when staged
    (if committed
        (promote-staged staged)
        (ignore-errors (delete-file staged)))))

(defun promote-staged (staged)
  "The previous record left staged after a commit; put it at generation 1."
  (when (probe-file staged)
    (ignore-errors (delete-file (generation-path 1)))
    (ignore-errors (rename-file staged (generation-path 1)))))

(defun temporary-path (path)
  (make-pathname :defaults path
                 :type (format nil "~a.tmp" (or (pathname-type path) ""))))

(defun keep-generation (staged)
  "The record now becomes generation 1; older ones shift down."
  (rotate-generations)
  (rename-file staged (generation-path 1)))

(defun rotate-generations ()
  (loop for number from *generations* above 1
        when (probe-file (generation-path (1- number)))
          do (rename-file (generation-path (1- number))
                          (generation-path number))))

(defun copy-file (from to)
  (with-open-file (in from :element-type '(unsigned-byte 8))
    (with-open-file (out to :direction :output :if-exists :supersede
                            :element-type '(unsigned-byte 8))
      (let ((bytes (make-array (file-length in) :element-type '(unsigned-byte 8))))
        (write-sequence bytes out :end (read-sequence bytes in))))))

(defun write-forms (path sections)
  (with-open-file (out path :direction :output :if-exists :supersede
                            :external-format :utf-8)
    (with-standard-io-syntax
      ;; not readably: that prints a base-string as #A(...). Plain ~s of strings,
      ;; keywords and T is already exactly what READ gives back.
      (let ((*print-readably* nil)
            (*package* (find-package :shtar.record)))
        (format out ";;;; shtar record -- what shtar installed, per config. Data, not config.~%")
        (dolist (section sections)
          (write-section out section))))))

(defun write-section (out section)
  (format out "~%(:config ~s~%:entries (" (getf section :config))
  (dolist (entry (getf section :entries))
    (format out "~%  ~s" entry))
  (format out "))~%"))
