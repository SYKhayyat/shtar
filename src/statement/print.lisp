(in-package :shtar.statement)

(defun short (form &optional (length 80))
  "FORM as a string, at most LENGTH characters, for error messages."
  (let ((text (prin1-to-string form)))
    (if (> (length text) length)
        (concatenate 'string (subseq text 0 length) " ...")
        text)))

(defun site-label (statement)
  "file:line of the form that declared STATEMENT, or NIL when it has no form.
A statement read from standard input, or made by the record, has no site."
  (let ((site (stmt-site statement)))
    (when (and site (car site) (cdr site))
      (format nil "~a:~a" (short-file (car site)) (cdr site)))))

(defun short-file (file)
  "The last two parts of FILE's path: enough to tell one config from another."
  (let* ((path (pathname file))
         (parts (remove-if #'keywordp (pathname-directory path)))
         (tail (last parts 2)))
    (format nil "~{~a/~}~a~@[.~a~]" tail (pathname-name path) (pathname-type path))))
