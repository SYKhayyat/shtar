;;;; check / sync / prune / adopt, expressed over statements.

(in-package :cl-user)

(defpackage :shtar.engine
  (:use :cl :shtar.conditions :shtar.text :shtar.statement :shtar.functions
        :shtar.backend :shtar.run :shtar.parallel :shtar.hook :shtar.record)
  (:import-from :shtar.process #:run-sh #:succeeded)
  (:export #:result #:make-result #:result-stmt #:result-state #:result-detail
           #:result-lock
           #:check-all #:sync-all #:sync-all-held #:prune #:plan #:adopt
           #:*guard-limit* #:*protected* #:guard
           #:layers-of #:applies-p #:entry-table #:recorded-lock))
