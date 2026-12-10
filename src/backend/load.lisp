(in-package :shtar.backend)

(defun load-backends (directories)
  "Read every backends/*.lisp along DIRECTORIES, in order.

Later directories win, which is the Emacs load-path rule and what makes a
user's own backends shadow the shipped ones."
  (let ((dirs (split-path directories)))
    (setf *backend-dir* (format nil "~{~a~^:~}" dirs))
    (clrhash *backends*)
    (clrhash *backend-origin*)
    (mapc #'load-backend-directory dirs))
  (check-backends-found))

(defun load-backend-directory (dir)
  (dolist (file (directory-files dir))
    (shtar.reader:read-and-eval-file file)))

(defun directory-files (dir)
  (sort (cl:directory (merge-pathnames "*.lisp" (as-directory dir)))
        #'string< :key #'princ-to-string))

(defun check-backends-found ()
  (when (zerop (hash-table-count *backends*))
    (fail 'backend-error
          "no backends in ~a -- a config can say nothing without one"
          *backend-dir*))
  (backend-names))
