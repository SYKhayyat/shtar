;;;; Text in, evaluated forms out, every form carrying file:line.

(in-package :cl-user)

(defpackage :shtar.reader
  (:use :cl :shtar.conditions :shtar.statement)
  (:export #:slurp #:read-and-eval-file #:*include-stack* #:*include-path*
           #:text-of-file #:too-deep-p))
