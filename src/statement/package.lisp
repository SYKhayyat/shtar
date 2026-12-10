;;;; What the config asked for, and nothing else.

(in-package :cl-user)

(defpackage :shtar.statement
  (:use :cl :shtar.conditions)
  (:export #:stmt #:stmt-p #:make-stmt #:stmt-backend #:stmt-args #:stmt-inverted
           #:stmt-site #:*statements* #:record #:statements #:clear-statements
           #:verb-symbol #:define-verb! #:short #:site-label))
