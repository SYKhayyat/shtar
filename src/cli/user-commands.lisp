;;;; M-x: any word that is not a shtar verb is a function from the config.

(in-package :shtar.cli)

(defun config-command (verb options)
  "Call the config's function VERB with the rest of the command line as strings.
If you can write it in the config, you can run it by name."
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
