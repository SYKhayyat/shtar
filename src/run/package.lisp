;;;; A statement becomes a command, and its answer comes back.
;;;;
;;;; Nothing here starts a process (that is shtar.process) and nothing here decides
;;;; whether a statement should run (that is the engine). Two shapes meet in
;;;; PERFORM and are one shape above it: a template to fill in, and a function to
;;;; call.

(in-package :cl-user)

(defpackage :shtar.run
  (:use :cl :shtar.conditions :shtar.functions :shtar.text :shtar.statement
        :shtar.backend :shtar.process :shtar.presence)
  (:import-from :shtar.process #:*env* #:*lock*)
  (:export #:command-for #:probe #:enact #:items #:can-list-p #:covered-items
           #:enact-action #:absent-manager-p
           #:begin-facts #:end-facts #:forget-facts
           #:lock-of #:lock-capable-p #:*env* #:*lock* #:backend-env #:backend-sh))
