(in-package :shtar.statement)

(defun short (form &optional (length 80))
  "FORM as a string, at most LENGTH characters, for error messages."
  (let ((text (prin1-to-string form)))
    (if (> (length text) length)
        (concatenate 'string (subseq text 0 length) " ...")
        text)))
