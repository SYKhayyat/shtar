;;;; The reference manual is generated; this fails when it is stale.

(require :asdf)

(defun slurp (file)
  (with-open-file (in file :external-format :utf-8)
    (let ((text (make-string-output-stream)))
      (loop for line = (read-line in nil nil)
            while line do (write-line line text))
      (get-output-stream-string text))))

(let* ((here (make-pathname :defaults *load-truename* :name nil :type nil :version nil))
       (root (merge-pathnames "../" here)))
  (asdf:load-asd (merge-pathnames "shtar.asd" root))
  (let ((*standard-output* (make-broadcast-stream)))
    (asdf:load-system :shtar)))

(let* ((here (make-pathname :defaults *load-truename* :name nil :type nil :version nil))
       (root (merge-pathnames "../" here))
       (file (merge-pathnames "doc/reference.org" root)))
  (cond
    ((not (probe-file file))
     (format t "FAIL doc/reference.org is missing: run make doc~%")
     (sb-ext:exit :code 1))
    ((string= (shtar.cli::reference-text) (slurp file))
     (format t "ok   doc/reference.org is current~%"))
    (t (format t "FAIL doc/reference.org is out of date: run make doc~%")
       (sb-ext:exit :code 1))))
