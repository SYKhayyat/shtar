(in-package :shtar.record)

(defun write-sections (sections)
  "Write the whole record beside itself, then rename over it: a crash leaves the
old record or the new one, never half of either."
  (let ((path (pathname *record-path*))
        (temporary (temporary-path *record-path*)))
    (ensure-directories-exist path)
    (when (probe-file path) (keep-generation path))
    (write-forms temporary sections)
    (rename-file temporary path)))

(defun temporary-path (path)
  (make-pathname :defaults path
                 :type (format nil "~a.tmp" (or (pathname-type path) ""))))

(defun keep-generation (path)
  "The record now becomes generation 1; older ones shift down."
  (rotate-generations)
  (when (plusp *generations*) (copy-file path (generation-path 1))))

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
