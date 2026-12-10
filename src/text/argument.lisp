;;;; One config argument as the text a command carries.

(in-package :shtar.text)

(defun arg-string (arg)
  "A string is taken verbatim (a leading ~ means $HOME), a symbol loses its
case, a number is printed. Anything else is a mistake in the config."
  (typecase arg
    (string (home-expand arg))
    (symbol (string-downcase (symbol-name arg)))
    ((or integer float) (princ-to-string arg))
    (t (fail 'config-error
             "an argument must be a string, a symbol or a number, got ~s" arg))))
