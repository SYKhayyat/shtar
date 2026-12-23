(in-package :shtar.run)

(defun lock-capable-p (backend)
  (and (backend-lock backend) t))

(defun lock-of (statement)
  "What STATEMENT resolved to, as the backend's :lock reports it, or NIL.
A template or :run answers with its first line of output; a function or a
:lisp backend answers with a value, printed. Failure is NIL, not an error: a
lock that cannot be read is a missing fact, and the run goes on."
  (let* ((backend (find-backend (stmt-backend statement)))
         (value (read-lock backend (stmt-args statement))))
    (when value (lock-text value))))

(defun read-lock (backend args)
  "A config error from a lock is still an error; anything else is a missing fact."
  (handler-case (lock-value backend args)
    (shtar-error (condition) (error condition))
    (error () nil)))

(defun lock-value (backend args)
  (let ((lock (backend-lock backend)))
    (cond
      ((null lock) nil)
      ((and (eq lock t) (backend-lisp backend))
       (funcall (backend-lisp backend) :lock args))
      ((or (stringp lock) (eq lock t)) (command-lock backend args))
      (t (funcall (resolve-function lock :lock (backend-name backend)) args)))))

(defun command-lock (backend args)
  (let ((command (command-for backend :lock args)))
    (when command
      (multiple-value-bind (output code) (backend-sh backend command :stdout-only t)
        (when (succeeded code) (first-line output))))))

(defun lock-text (value)
  (let ((text (string-trim '(#\Space #\Tab #\Newline)
                           (if (stringp value) value (princ-to-string value)))))
    (unless (zerop (length text)) text)))
