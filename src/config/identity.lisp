(in-package :shtar-user)

(defun config-path ()
  "The config file being run, as an absolute path; NIL for standard input."
  shtar.record:*record-key*)
