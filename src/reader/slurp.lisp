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
  "Standard input as one string."
  (with-output-to-string (out)
    (loop for line = (read-line *standard-input* nil nil)
          while line
          do (write-line line out))))

(defun slurp-file (path)
  "The whole file, read as a stream so a pipe or FIFO works too."
  (when (file-directory-p path)
    (fail 'config-error "cannot read ~a: it is a directory" path))
  (handler-case (text-of-file path)
    (error (condition)
      (fail 'config-error "cannot read ~a: ~a" path (shtar.text:brief condition)))))

(defun file-directory-p (path)
  "Is PATH an existing directory on disk?"
  (let ((found (probe-file path)))
    (and found (null (pathname-name found)))))

(defun text-of-file (path)
  "Every character of PATH: a pipe has no length, so read until the end."
  (with-open-file (in path :external-format :utf-8)
    (read-all in)))

(defun read-all (in)
  "IN as one string, in chunks."
  (with-output-to-string (out)
    (let ((buffer (make-string 4096)))
      (loop for n = (read-sequence buffer in)
            while (plusp n)
            do (write-string buffer out :end n)))))
