;;;; A backend: one name, one command, and the policies around it.
(in-package :cl-user)
(defpackage :shtar.backend
  (:use :cl :shtar.conditions :shtar.functions)
  (:export #:backend #:backend-name #:backend-check #:backend-apply #:backend-revert
           #:backend-list #:backend-check-many #:backend-covers #:backend-list-complete
           #:backend-run #:backend-after #:backend-parallel
           #:backend-when #:backend-retry #:backend-on-failure #:backend-lisp
           #:backend-timeout #:backend-lock #:register #:defbackend #:find-backend
           #:load-backends #:backend-names #:layers #:*backends* #:*backend-dir*
           #:as-directory #:split-path #:join-path #:*path-separator* #:*backend-origin* #:backend-fields #:check-backends-found
           #:backend-origin-directory
           #:check-statement-arity))
