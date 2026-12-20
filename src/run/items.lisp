(in-package :shtar.run)
(defun items (backend)
  "Everything BACKEND provides, or NIL when it cannot say. A Lisp backend returns
the list; a command backend returns lines of text."
  (if (backend-lisp backend)
      (lisp-items backend)
      (command-items backend)))
(defun lisp-items (backend)
  (handler-case (lisp-list backend)
    (sb-ext:timeout ()
      (fail 'run-error "backend ~s :list timed out after ~a second~:p"
            (backend-name backend) (backend-timeout backend)))
    (error (condition)
      (fail 'run-error "backend ~s :list signalled: ~a"
            (backend-name backend) condition))))
(defun lisp-list (backend)
  (let ((result (call-list (backend-lisp backend) (backend-timeout backend))))
    (when (listp result) (mapcar #'princ-to-string result))))
(defun call-list (function seconds)
  (if seconds
      (sb-ext:with-timeout seconds (funcall function :list nil))
      (funcall function :list nil)))
(defun command-items (backend)
  (let ((command (command-for backend :list nil)))
    (when command
      (multiple-value-bind (output code) (run-sh command :stdout-only t)
        (when (succeeded code) (lines output))))))
