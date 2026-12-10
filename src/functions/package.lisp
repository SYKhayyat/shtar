;;;; A function-valued key: a symbol, a function, or an inline lambda.

(in-package :cl-user)

(defpackage :shtar.functions
  (:use :cl :shtar.conditions)
  (:export #:lambda-form-p #:normalize-function #:resolve-function))
