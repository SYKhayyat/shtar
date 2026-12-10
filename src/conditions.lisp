;;;; conditions.lisp -- one error family, and where it happened.

(in-package :shtar.conditions)

;;; The (file . line) of the form currently being evaluated. The reader binds
;;; this; every statement captures it; every error reports it.
(defvar *site* nil)

(defun error-where (c)
  "\"file:line\", or NIL when the failure has no place in a file."
  (let ((file (error-file c)) (line (error-line c)))
    (cond ((and file line) (format nil "~a:~a" file line))
          (file (princ-to-string file))
          (t nil))))

(define-condition shtar-error (error)
  ((detail :initarg :detail :reader error-detail)
   (file   :initarg :file :initform nil :reader error-file)
   (line   :initarg :line :initform nil :reader error-line))
  (:report (lambda (c stream)
             (if (error-where c)
                 (format stream "~a: ~a" (error-where c) (error-detail c))
                 (format stream "~a" (error-detail c))))))

;;; Three classes so a caller can tell "your file is wrong" from "the machine
;;; said no" -- the first is always the user's, the second never is.
(define-condition config-error (shtar-error) ())
(define-condition backend-error (shtar-error) ())
(define-condition run-error (shtar-error) ())

(defun fail (kind control &rest args)
  "Signal KIND, carrying the current site and a formatted message.
Defaults to the site of the form being evaluated, so callers say only what
went wrong, never where."
  (error kind
         :detail (apply #'format nil control args)
         :file (car *site*)
         :line (cdr *site*)))
