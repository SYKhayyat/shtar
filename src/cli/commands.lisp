(in-package :shtar.cli)

(defparameter *commands*
  '((:help . print-usage) (:version . print-version) (:backends . list-backends)
    (:emit . run-emit) (:adopt . run-adopt) (:check . run-check)
    (:sync . run-sync))
  "The verbs the tool itself spells; any other word is a config function.")

(defun dispatch (arguments)
  "Read the command line, prepare the paths, and run the verb."
  (multiple-value-bind (verb options) (parse arguments)
    (prepare options)
    (let ((command (cdr (assoc verb *commands*))))
      (cond (command (funcall command options))
            (verb (config-command verb options))
            (t (print-usage))))))

(defun print-usage (options)
  (declare (ignore options))
  (format t "~a" *usage*)
  0)

(defun print-version (options)
  (declare (ignore options))
  (format t "shtar 0.1.0~%")
  0)

(defun list-backends (options)
  (load-backends (backend-directory options))
  (format t "~{~a~%~}" (backend-names))
  0)

(defun run-emit (options)
  (princ (emit (read-configuration options)
               (or (first (getf options :positional)) "sh")))
  0)

(defun run-adopt (options)
  (let ((name (or (first (getf options :positional))
                  (fail 'config-error "adopt needs a backend name"))))
    (load-backends (backend-directory options))
    (princ (adopt name))
    0))

(defun run-check (options)
  (let ((results (check-all (read-configuration options))))
    (print-results results)
    (summary-line results)
    (if (unsatisfied results) 1 0)))

(defun run-sync (options)
  (let ((results (sync-all (read-configuration options)
                           :prune (getf options :prune))))
    (print-results results)
    (summary-line results)
    (if (plusp (failed-count results)) 1 0)))

(defun config-command (verb options)
  "Any word that is not a shtar verb is a function from the config file, called
with the rest of the command line as strings. The M-x of this program: if you can
write it in the config, you can run it by name, and what it returns is printed."
  (read-configuration options)
  (let ((symbol (find-symbol (symbol-name verb) :shtar-user)))
    (if (and symbol (fboundp symbol))
        (call-config-function symbol options)
        (unknown-command verb))))

(defun call-config-function (symbol options)
  (let ((result (apply (symbol-function symbol) (getf options :positional))))
    (when (stringp result) (princ result) (terpri))
    0))

(defun unknown-command (verb)
  (format *error-output*
          "shtar: ~(~a~) is not a shtar verb, and the config defines no function by that name. Try --help.~%"
          (symbol-name verb))
  2)
