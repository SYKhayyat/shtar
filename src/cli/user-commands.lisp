;;;; M-x: any word that is not a shtar verb is a function from the config.
(in-package :shtar.cli)
(defun require-config (verb options)
  (let ((file (config-file options)))
    (unless (or (string= file "-") (ignore-errors (probe-file file)))
      (fail 'config-error
            "~(~a~) is not a shtar verb, and there is no config at ~a to define one. Try --help."
            (symbol-name verb) file))))
(defun config-command (verb options)
  "Call the config's function VERB, by name, from the config."
  (require-config verb options)
  (read-configuration options)
  (let ((symbol (find-symbol (symbol-name verb) :shtar-user)))
    (if (and symbol (fboundp symbol))
        (call-config-function symbol options)
        (unknown-command verb))))
(defun call-config-function (symbol options)
  (let ((result (apply (symbol-function symbol) (getf options :positional))))
    (when (stringp result) (princ result) (terpri))
    (if (integerp result) result 0)))
(defun unknown-command (verb)
  (format *error-output*
          "shtar: ~(~a~) is not a shtar verb, and the config defines no function by that name. Try --help.~%"
          (symbol-name verb))
  2)
