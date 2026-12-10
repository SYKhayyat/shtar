(in-package :shtar.reader)

(defun slurp (path)
  "The whole file. \"-\" means standard input, so an emitted config can be piped
back in: shtar emit sexp | shtar check --config -"
  (if (standard-input-p path)
      (slurp-standard-input)
      (slurp-file path)))

(defun standard-input-p (path)
  (and (stringp path) (string= path "-")))

(defun slurp-standard-input ()
  (with-output-to-string (out)
    (loop for line = (read-line *standard-input* nil nil)
          while line
          do (write-line line out))))

(defun slurp-file (path)
  (handler-case
      (with-open-file (in path :external-format :utf-8)
        (let ((text (make-string (file-length in))))
          (subseq text 0 (read-sequence text in))))
    (error (condition)
      (fail 'config-error "cannot read ~a: ~a" path condition))))
