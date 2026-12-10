(in-package :shtar.cli)

(defun read-configuration (options)
  "Load backends, then read the config. Reading records statements and runs
nothing, so it is safe in every verb."
  (load-backends (backend-directory options))
  (clear-statements)
  (read-and-eval-file (config-file options))
  (statements))
