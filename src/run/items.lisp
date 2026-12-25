(in-package :shtar.run)
(defun covered-items (backend declared)
  "The listed items DECLARED already covers, as the backend's :covers command says.
A backend without one covers nothing beyond an exact name, which prune knows."
  (let ((command (and (backend-covers backend) declared
                      (command-for backend :covers declared))))
    (when command
      (multiple-value-bind (output code) (backend-sh backend command :stdout-only t)
        (when (succeeded code) (lines output))))))
(defun items (backend)
  "Everything BACKEND provides, or NIL when it cannot say. A Lisp backend returns
the list; a command backend returns lines of text."
  (call-fact (list :items (backend-name backend))
             (lambda () (items-of backend))))
(defun items-of (backend)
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
    (when (listp result)
      (remove-duplicates (mapcar #'princ-to-string result) :test #'string= :from-end t))))
(defun call-list (function seconds)
  (if seconds
      (sb-ext:with-timeout seconds (funcall function :list nil))
      (funcall function :list nil)))
(defun can-list-p (backend)
  "Can BACKEND say what it provides? :lisp can; a command backend when :list resolves."
  (or (backend-lisp backend) (and (command-for backend :list nil) t)))
(defun command-items (backend)
  "Items from a command backend's :list. A manager this machine does not have is
silence; a manager that is here and failed is a failure, not an empty list."
  (let ((command (command-for backend :list nil)))
    (when command
      (multiple-value-bind (output code) (backend-sh backend command :stdout-only t)
        (cond ((succeeded code) (lines output))
              ((list-manager-absent-p backend command) nil)
              (t (fail 'run-error "backend ~s :list failed (exit ~a)~@[ -- ~a~]"
                       (backend-name backend) code (first-line output))))))))

(defun list-manager-absent-p (backend command)
  "Is the program this :list names gone at both ends -- list and check?"
  (and (missing command)
       (missing-template-p backend)))

(defun missing-template-p (backend)
  "Is the program of BACKEND's own check template not on this machine?"
  (let ((template (or (backend-run backend) (backend-check backend))))
    (and template (missing template))))
