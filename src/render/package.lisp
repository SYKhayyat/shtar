;;;; The output half of `emit`, and the place it is extensible.
;;;;
;;;; A renderer is a function of the statement list. sh carries a config to a
;;;; machine without shtar, sexp to another program (and reads back in), and a
;;;; config adds any other format with DEFRENDERER.

(in-package :cl-user)

(defpackage :shtar.render
  (:use :cl :shtar.conditions :shtar.text :shtar.statement :shtar.backend
        :shtar.run)
  (:import-from :shtar.record #:orphan-statements #:record-entries)
  (:import-from :shtar.engine #:layers-of #:applies-p #:entry-table #:recorded-lock #:guard #:plan)
  (:import-from :shtar.hook #:hooks #:ask-hooks)
  (:export #:emit #:defrenderer #:register-renderer #:renderer #:renderer-names
           #:statements #:arg-string #:home #:join-args #:lines
           #:statement-backend #:statement-args #:statement-inverted #:statement-site
           #:statement-action #:statement-check #:statement-command))
