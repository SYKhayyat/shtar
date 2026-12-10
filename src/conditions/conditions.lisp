;;;; One error family: your file, a backend, this machine, or shtar itself.

(in-package :shtar.conditions)

(define-condition shtar-error (error)
  ((detail :initarg :detail :reader error-detail)
   (file   :initarg :file :initform nil :reader error-file)
   (line   :initarg :line :initform nil :reader error-line))
  (:report (lambda (condition stream)
             (if (error-where condition)
                 (format stream "~a: ~a" (error-where condition)
                         (error-detail condition))
                 (format stream "~a" (error-detail condition))))))

;;; Three classes so a caller can tell "your file is wrong" from "the machine
;;; said no" -- the first is always the user's, the second never is.
(define-condition config-error (shtar-error) ())
(define-condition backend-error (shtar-error) ())
(define-condition run-error (shtar-error) ())

(defun fail (kind control &rest args)
  "Signal KIND with the current site and a formatted message.
Callers say only what went wrong, never where: the site knows."
  (error kind
         :detail (apply #'format nil control args)
         :file (car *site*)
         :line (cdr *site*)))
