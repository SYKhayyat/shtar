;;;; Pure text: placeholders, quoting, and the strings around them.
;;;; No I/O, no globals, testable on its own.

(in-package :cl-user)

(defpackage :shtar.text
  (:use :cl :shtar.conditions)
  (:export #:expand #:arg-string #:sh-quote #:join-args #:lines #:first-line
           #:home-expand #:home-fold #:home #:json-string #:brief #:same-name-p
           #:literal-namestring #:verb-name))
