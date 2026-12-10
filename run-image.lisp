;;;; run-image.lisp -- build the standalone `shtar-core' executable.

(require :asdf)

(let ((here (make-pathname :defaults *load-truename* :name nil :type nil :version nil)))
  (asdf:load-asd (merge-pathnames "shtar.asd" here)))

(asdf:load-system :shtar)

(sb-ext:save-lisp-and-die "shtar-core" :toplevel #'shtar.cli:main-entry :executable t)
