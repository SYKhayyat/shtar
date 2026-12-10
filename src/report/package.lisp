;;;; Results in, lines out.

(in-package :cl-user)

(defpackage :shtar.report
  (:use :cl :shtar.conditions :shtar.text :shtar.statement :shtar.backend
        :shtar.engine)
  (:export #:print-results #:summary-line #:failed-count #:unsatisfied
           #:result-backend #:result-args #:result-inverted))
