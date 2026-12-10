(in-package :shtar.run)

(defun items (backend)
  "Everything BACKEND provides, or NIL when it cannot say. A Lisp backend returns
the list; a command backend returns lines of text."
  (if (backend-lisp backend)
      (lisp-items backend)
      (command-items backend)))

(defun lisp-items (backend)
  (let ((result (funcall (backend-lisp backend) :list nil)))
    (when (listp result) (mapcar #'princ-to-string result))))

(defun command-items (backend)
  (let ((command (command-for backend :list nil)))
    (when command
      (multiple-value-bind (output code) (run-sh command :stdout-only t)
        (when (succeeded code) (lines output))))))
