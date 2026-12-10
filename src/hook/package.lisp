;;;; The events shtar announces, and who hears them.
;;;;
;;;; A hook notices; a *policy* decides. Every function attached runs, the answer
;;;; is ignored, and one broken hook cannot stop the rest. :before-sync is the one
;;;; event whose answer is read (ASK-HOOKS): handed the plan, a string back stops
;;;; the sync before anything runs.
;;;;
;;;; Symbols are stored, never function objects: an object is a snapshot, so
;;;; redefining the function would leave the hook calling the old one.

(in-package :cl-user)

(defpackage :shtar.hook
  (:use :cl :shtar.conditions :shtar.functions)
  (:export #:add-hook #:remove-hook #:run-hooks #:ask-hooks #:hooks #:hook-names))
