(in-package :shtar.text)

(defun json-string (text)
  "TEXT as a JSON string literal. Escapes what must be escaped and nothing else."
  (with-output-to-string (out)
    (princ #\" out)
    (loop for char across (princ-to-string text)
          do (write-json-char out char))
    (princ #\" out)))

(defun write-json-char (out char)
  (case char
    (#\" (princ "\\\"" out))
    (#\\ (princ "\\\\" out))
    (#\Newline (princ "\\n" out))
    (#\Tab (princ "\\t" out))
    (t (princ char out))))
