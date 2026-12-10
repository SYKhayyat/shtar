;;;; run.lisp -- development entry point: load the system, then run it.
;;;; The released binary is built from this same system with `make image'.

(require :asdf)

(let ((here (make-pathname :defaults *load-truename* :name nil :type nil :version nil)))
  (asdf:load-asd (merge-pathnames "shtar.asd" here)))

;;; Compiler chatter goes to stderr, always: `shtar emit sh > file' must produce a
;;; file of shell, not a file of shell with ASDF notes in it.
(let ((*standard-output* *error-output*))
  (asdf:load-system :shtar))

(sb-ext:exit :code (shtar.cli:main (shtar.cli:arguments)))
