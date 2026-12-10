;;;; The one error family, and where a failure happened.

(in-package :cl-user)

(defpackage :shtar.conditions
  (:use :cl)
  (:export #:shtar-error #:config-error #:backend-error #:run-error
           #:error-detail #:error-file #:error-line #:error-where
           #:fail #:*site*))
