(in-package :shtar.cli)

(defun dispatch (arguments)
  (multiple-value-bind (verb options) (parse arguments)
    (prepare options)
    (case verb
      ((nil :help) (print-usage))
      (:version (print-version))
      (:backends (list-backends options))
      (:emit (run-emit options))
      (:adopt (run-adopt options))
      (:check (run-check options))
      (:sync (run-sync options))
      (t (config-command verb options)))))
