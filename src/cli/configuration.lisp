(in-package :shtar.cli)

(defun read-configuration (options)
  "Load backends, then read the config. Reading records statements and runs
nothing, so it is safe in every verb.

An empty backend directory is not an error yet: a config can define its own
backends with DEFBACKEND, and `shtar init' writes one that does."
  (load-backends (backend-directory options))
  (clear-statements)
  (read-and-eval-file (config-file options))
  (check-backends-found)
  (statements))
