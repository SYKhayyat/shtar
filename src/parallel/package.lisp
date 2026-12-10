;;;; Threads, and nothing else.

(in-package :cl-user)

(defpackage :shtar.parallel
  (:use :cl)
  (:export #:over-groups))
