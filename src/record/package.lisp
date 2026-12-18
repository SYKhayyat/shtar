;;;; What shtar did to this machine, so it can undo exactly that.
;;;;
;;;; Without a record, deleting a line can only mean "stop caring", never "take it
;;;; back out". The smallest thing that closes that gap: one entry per statement
;;;; shtar made true, per config file, outside the config repo. It must survive a
;;;; crash mid-write, and must never claim what shtar did not install -- the claim
;;;; is what licenses a removal.
;;;;
;;;;   (:backend "apt" :args ("ripgrep") :owned t :lock "14.1.0-1")
;;;;
;;;; :owned  shtar applied it, so it may revert it when the line goes away.
;;;; :lock   what the backend's :lock said -- a version, a commit, a checksum.
(in-package :cl-user)
(defpackage :shtar.record
  (:use :cl :shtar.conditions :shtar.text :shtar.statement :shtar.backend)
  (:export #:*record-path* #:*record-key* #:recording-p #:statement-key #:entry-key
           #:make-entry #:entry-statement #:record-entries #:save-entries
           #:orphans #:orphan-statements #:with-record-held #:forget #:claim
           #:record-generations #:*generations* #:dead-section-count
           #:forget-config #:forget-dead))
