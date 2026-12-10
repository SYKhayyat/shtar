;;;; make doc: write doc/reference.org from the source.
;;;;
;;;; Two top-level forms on purpose: the reader reads a whole form before it
;;;; evaluates it, so the system must be loaded before SHTAR.CLI is named.

(require :asdf)

(let* ((here (make-pathname :defaults *load-truename* :name nil :type nil :version nil))
       (root (merge-pathnames "../" here)))
  (asdf:load-asd (merge-pathnames "shtar.asd" root))
  (let ((*standard-output* (make-broadcast-stream)))
    (asdf:load-system :shtar)))

(let* ((here (make-pathname :defaults *load-truename* :name nil :type nil :version nil))
       (root (merge-pathnames "../" here)))
  (with-open-file (out (merge-pathnames "doc/reference.org" root)
                       :direction :output :if-exists :supersede :external-format :utf-8)
    (write-string (shtar.cli::reference-text) out))
  (format t "wrote doc/reference.org~%"))
