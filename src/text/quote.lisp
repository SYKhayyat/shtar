(in-package :shtar.text)

(defun literal-namestring (string)
  "STRING, a file name as the user typed it, spelled as a Lisp namestring in which
* ? and [ are ordinary characters and not a wildcard."
  (namestring (sb-ext:parse-native-namestring string)))

(defun sh-quote (string)
  "A string that /bin/sh reads back as exactly STRING."
  (with-output-to-string (out)
    (princ #\' out)
    (loop for char across string
          do (if (char= char #\')
                 (princ "'\\''" out)
                 (princ char out)))
    (princ #\' out)))
