;;;; packages.lisp -- every package, in one place, in dependency order.

(in-package :cl-user)

;;; Errors. Used by everything, depends on nothing.
(defpackage :shtar.conditions
  (:use :cl)
  (:export #:shtar-error #:config-error #:backend-error #:run-error
           #:error-detail #:error-file #:error-line #:error-where
           #:fail #:*site* #:resolve-function #:normalize-function))

;;; Pure text: placeholder expansion and quoting. No I/O at all.
(defpackage :shtar.template
  (:use :cl :shtar.conditions)
  (:export #:expand #:arg-string #:sh-quote #:join-args #:lines #:home-expand
           #:home #:json-string))

;;; The statement list: what the config asked for, and nothing else.
(defpackage :shtar.statement
  (:use :cl :shtar.conditions)
  (:export #:stmt #:stmt-p #:make-stmt #:stmt-backend #:stmt-args #:stmt-inverted
           #:stmt-site #:*statements* #:record #:statements #:clear-statements
           #:verb-symbol #:define-verb! #:short))

;;; The reader: text in, forms evaluated with a file:line attached.
(defpackage :shtar.sexp
  (:use :cl :shtar.conditions :shtar.statement)
  (:export #:slurp #:read-and-eval-file #:*include-stack* #:*include-path*))

;;; A backend: one name, one command, and the policies around it.
(defpackage :shtar.backend
  (:use :cl :shtar.conditions)
  (:export #:backend #:backend-name #:backend-check #:backend-apply
           #:backend-revert #:backend-list #:backend-run
           #:backend-after #:backend-parallel
           #:backend-when #:backend-retry #:backend-on-failure
           #:backend-lisp #:backend-timeout #:backend-lock
           #:register #:find-backend #:load-backends #:backend-names
           #:layers #:*backends* #:*backend-dir*))

;;; The only code that touches the operating system.
(defpackage :shtar.run
  (:use :cl :shtar.conditions :shtar.template :shtar.statement :shtar.backend)
  (:export #:run-sh #:command-for #:probe #:enact #:items #:succeeded #:*env*
           #:lock-of #:lock-capable-p #:*lock*))

;;; What shtar did, so that deleting a line can take the thing back out.
(defpackage :shtar.record
  (:use :cl :shtar.conditions :shtar.template :shtar.statement :shtar.backend)
  (:export #:*record-path* #:*record-key* #:recording-p #:statement-key #:entry-key
           #:make-entry #:entry-statement #:record-entries #:save-entries
           #:orphans #:orphan-statements #:with-record-held #:forget #:claim
           #:record-generations #:*generations*))

;;; Events, and who hears them. No dependency on the engine, so both can use it.
(defpackage :shtar.hook
  (:use :cl)
  (:export #:add-hook #:remove-hook #:run-hooks #:ask-hooks #:hooks #:hook-names))

;;; The output half of emit: formats, and how to add one.
(defpackage :shtar.render
  (:use :cl :shtar.conditions :shtar.template :shtar.statement :shtar.backend :shtar.run)
  (:import-from :shtar.record #:orphan-statements)
  (:export #:emit #:defrenderer #:register-renderer #:renderer #:renderer-names
           #:statements #:arg-string #:home #:join-args #:lines
           #:statement-backend #:statement-args #:statement-inverted #:statement-site
           #:statement-action #:statement-check #:statement-command))

;;; Threads.
(defpackage :shtar.parallel
  (:use :cl)
  (:export #:over-groups))

;;; check / sync / emit / prune / adopt, expressed over statements.
(defpackage :shtar.engine
  (:use :cl :shtar.conditions :shtar.template :shtar.statement
        :shtar.backend :shtar.run :shtar.parallel :shtar.hook :shtar.record)
  (:export #:result #:make-result #:result-stmt #:result-state #:result-detail
           #:result-lock
           #:check-all #:sync-all #:prune #:plan #:adopt))

;;; Turning results into lines.
(defpackage :shtar.report
  (:use :cl :shtar.conditions :shtar.template :shtar.statement :shtar.backend
        :shtar.engine)
  (:export #:print-results #:summary-line #:failed-count #:unsatisfied
           #:result-backend #:result-args #:result-inverted))

;;; The command line.
(defpackage :shtar.cli
  (:use :cl :shtar.conditions :shtar.statement :shtar.backend
        :shtar.sexp :shtar.engine :shtar.render :shtar.report)
  (:import-from :shtar.record #:*record-path* #:*record-key*)
  (:export #:main #:main-entry #:arguments))

;;; The config language. Its verbs are interned here at load time, one per
;;; backend, plus the three builtins. It uses CL, so the config file is Lisp:
;;; `if`, `dolist`, `mapcar`, `let`, `defun` all work, because it *is* CL.
(defpackage :shtar-user
  (:use :cl)
  (:shadow #:absent #:include))
