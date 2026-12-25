(in-package :shtar.text)

(defun join-args (args &optional (separator " "))
  "ARGS as one string, separated by SEPARATOR."
  (with-output-to-string (out)
    (loop for (arg . rest) on args
          do (princ arg out)
          when rest do (princ separator out))))

(defun first-line (text)
  "TEXT up to its first newline: one line of a command's output, for a report."
  (let ((newline (position #\Newline text)))
    (if newline (subseq text 0 newline) text)))

(defun lines (text)
  "Non-empty trimmed lines of command output, each once, in order."
  (let ((out '()))
    (with-input-from-string (in text)
      (loop for line = (read-line in nil nil)
            while line
            for trimmed = (string-trim '(#\Space #\Tab #\Return) line)
            unless (or (zerop (length trimmed)) (member trimmed out :test #'string=))
              do (push trimmed out)))
    (nreverse out)))

(defun brief (condition)
  "CONDITION as one line, with no printed object inside: an error message is
read by a person, not by the debugger."
  (let* ((line (first-line (princ-to-string condition)))
         (cut (search "#<" line)))
    (string-right-trim " :,;(" (if cut (subseq line 0 cut) line))))
