(in-package :shtar.text)

(defun join-args (args &optional (separator " "))
  "ARGS as one string, separated by SEPARATOR."
  (with-output-to-string (out)
    (loop for (arg . rest) on args
          do (princ arg out)
          when rest do (princ separator out))))

(defun lines (text)
  "Non-empty trimmed lines of command output."
  (let ((out '()))
    (with-input-from-string (in text)
      (loop for line = (read-line in nil nil)
            while line
            for trimmed = (string-trim '(#\Space #\Tab #\Return) line)
            unless (zerop (length trimmed))
              do (push trimmed out)))
    (nreverse out)))
