(in-package :shtar.text)

(defun json-string (text)
  "TEXT as a JSON string literal. Escapes what must be escaped and nothing else."
  (with-output-to-string (out)
    (princ #\" out)
    (loop for char across (princ-to-string text)
          do (write-json-char out char))
    (princ #\" out)))

(defun write-json-char (out char)
  "CHAR as JSON, escaped when it must be."
  (let ((escape (json-escape char)))
    (cond (escape (princ escape out))
          ((< (char-code char) 32) (format out "\\u~4,'0x" (char-code char)))
          (t (princ char out)))))

(defun json-escape (char)
  "The short escape for CHAR, or NIL when it needs none of those."
  (cdr (assoc char '((#\" . "\\\"") (#\\ . "\\\\") (#\Newline . "\\n")
                     (#\Return . "\\r") (#\Tab . "\\t")
                     (#\Backspace . "\\b") (#\Page . "\\f")))))
