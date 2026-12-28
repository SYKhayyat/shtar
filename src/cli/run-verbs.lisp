;;;; The verbs that read a machine: check, sync, emit, adopt, backends.

(in-package :shtar.cli)

(defun list-backends (options)
  "List the backends found on the search path, one per line."
  (load-backends (backend-directory options))
  (format t "~{~a~%~}" (check-backends-found))
  0)

(defun run-emit (options)
  "Print the run as a script, in FORMAT, for a machine without shtar."
  (princ (emit (read-configuration options)
               (or (first (getf options :positional)) "sh")))
  0)

(defun run-adopt (options)
  "Print statements that would declare what BACKEND already provides."
  (let ((name (or (first (getf options :positional))
                  (fail 'config-error "adopt needs a backend name"))))
    (ignore-errors (load-backends (backend-directory options)))
    (handler-case (progn (clear-statements) (read-and-eval-file (config-file options)))
      (error () nil))
    (princ (adopt name))
    0))

(defun run-check (options)
  "Probe every statement and report. Nothing is changed, ever."
  (let ((results (check-all (read-configuration options))))
    (print-results results)
    (summary-line results)
    (if (unsatisfied results) 1 0)))

(defun run-sync (options)
  "Probe, apply what is missing, and report. The record makes removals safe."
  (let ((results (sync-all (read-configuration options)
                           :prune (getf options :prune))))
    (print-results results)
    (summary-line results)
    (if (plusp (failed-count results)) 1 0)))
