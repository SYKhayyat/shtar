(in-package :shtar.text)

(defun sh-quote (string)
  "A string that /bin/sh reads back as exactly STRING."
  (with-output-to-string (out)
    (princ #\' out)
    (loop for char across string
          do (if (char= char #\')
                 (princ "'\\''" out)
                 (princ char out)))
    (princ #\' out)))
