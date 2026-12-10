(in-package :shtar.render)

(defmacro defrenderer (name (statements) &body body)
  "Define the renderer NAME in the config file.

  (defrenderer markdown (statements)
    (with-output-to-string (out)
      (dolist (s statements)
        (format out \"- `~a ~{~a~^ ~}`~%\" (statement-backend s) (statement-args s)))))

The body sees STATEMENTS and returns a string. Helpers available in the config:
STATEMENT-BACKEND, STATEMENT-ARGS, STATEMENT-INVERTED, STATEMENT-SITE,
STATEMENT-CHECK, STATEMENT-ACTION, STATEMENT-COMMAND."
  `(register-renderer ,(string name) (lambda (,statements) ,@body)))
