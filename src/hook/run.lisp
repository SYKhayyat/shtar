(in-package :shtar.hook)

(defun call-hook (designator arguments)
  (apply (if (functionp designator) designator (symbol-function designator))
         arguments))

(defun run-hooks (name &rest arguments)
  "Tell everyone on NAME, ignoring what they say and any mistake they make."
  (dolist (designator (reverse (hooks name)))
    (handler-case (call-hook designator arguments)
      (error (condition)
        (format *error-output* "shtar: hook ~a, on ~a, failed: ~a~%"
                designator (hook-key name) condition))))
  (values))

(defun ask-hooks (name &rest arguments)
  "The first string any function on NAME returns, or NIL: the string is why to
stop. One that errors stops it too -- a guard that cannot decide must not wave
a removal through."
  (dolist (designator (reverse (hooks name)))
    (let ((answer (handler-case (call-hook designator arguments)
                    (error (condition)
                      (format nil "~a failed: ~a" designator condition)))))
      (when (stringp answer) (return answer)))))
