(in-package :shtar.cli)
(defun read-configuration (options)
  "Load backends, then read the config: statements are recorded, not run.
An empty backend directory is fine until the config has been read."
  (load-backends (backend-directory options))
  (clear-statements)
  (read-and-eval-file (config-file options))
  (validate-configuration))
(defun validate-configuration ()
  "Check loaded backends and statements; return the statements."
  (check-backends-found)
  (check-statement-arity (statements))
  (statements))
