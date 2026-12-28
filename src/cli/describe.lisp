;;;; What one name means: C-h f, without the keys.

(in-package :shtar.cli)

(defun run-describe (options)
  "Explain one name: a verb, a backend, or a function."
  (discover-load options)
  (princ (describe-text (describe-name options)))
  0)

(defun describe-name (options)
  (or (first (getf options :positional))
      (fail 'config-error "describe needs a name: a verb, a backend, or a function")))

(defun describe-text (name)
  (let ((verb (find-verb (intern (string-upcase name) :keyword))))
    (cond (verb (verb-text verb))
          ((backend-named name) (backend-text (backend-named name)))
          ((user-function name) (function-text name))
          (t (unknown-text name)))))

(defun backend-named (name) (ignore-errors (find-backend name)))

(defun user-function (name)
  (let ((symbol (find-symbol (string-upcase name) :shtar-user)))
    (and symbol (fboundp symbol)
         (or (eq (symbol-package symbol) (find-package :shtar-user))
             (member symbol shtar-user:*provided*))
         symbol)))

(defun verb-text (verb)
  (format nil "~a~%~a~%~%~a~%" (verb-left verb) (verb-summary verb)
          (or (documentation (verb-function verb) 'function) "No docstring.")))

(defun backend-text (backend)
  (with-output-to-string (out)
    (format out "~a  (backend, defined in ~a)~%~%" (backend-name backend)
            (or (gethash (backend-name backend) *backend-origin*) "?"))
    (dolist (field (backend-fields backend))
      (format out "  :~(~a~) ~s~%" (car field) (cdr field)))
    (format out "~%Say (~a ARG...) in the config to use it.~%" (backend-name backend))))

(defun function-text (name)
  (let ((symbol (user-function name)))
    (format nil "~(~a~)  (~a)~%~%~a~%" (symbol-name symbol)
            (if (member symbol shtar-user:*provided*)
                "provided by shtar" "defined in the config")
            (or (documentation symbol 'function) "No docstring."))))

(defun unknown-text (name)
  (fail 'config-error
        "no name ~a: not a verb, a backend, or a function in the config. shtar commands lists what there is"
        name))
