;;;; The vocabulary a config gets, in one place. Every name the tool offers is
;;;; imported here; nothing else reaches into a package.

(in-package :cl-user)

(eval-when (:load-toplevel :execute)
  (let ((package (find-package :shtar-user)))
    (dolist (symbol (list
                     ;; Statements and backends.
                     'shtar.statement:statements
                     'shtar.backend:defbackend
                     'shtar.backend:find-backend
                     'shtar.backend:backend-names
                     ;; Text.
                     'shtar.text:arg-string 'shtar.text:home
                     'shtar.text:join-args 'shtar.text:lines
                     'shtar.text:json-string
                     ;; Results.
                     'shtar.engine:check-all 'shtar.engine:sync-all
                     'shtar.engine:prune 'shtar.engine:plan
                     'shtar.engine:result-state 'shtar.engine:result-detail
                     'shtar.engine:*guard-limit* 'shtar.engine:*protected*
                     'shtar.report:print-results 'shtar.report:summary-line
                     'shtar.report:result-backend 'shtar.report:result-args
                     'shtar.report:result-inverted 'shtar.engine:result-lock
                     'shtar.run:items
                     ;; Record.
                     'shtar.record:record-entries 'shtar.record:record-generations
                     'shtar.record:forget 'shtar.record:claim
                     'shtar.run:*lock*
                     ;; Hooks.
                     'shtar.hook:add-hook 'shtar.hook:remove-hook
                     'shtar.hook:hooks 'shtar.hook:hook-names
                     ;; Renderers.
                     'shtar.render:defrenderer
                     'shtar.render:statement-backend 'shtar.render:statement-args
                     'shtar.render:statement-inverted 'shtar.render:statement-site
                     'shtar.render:statement-check 'shtar.render:statement-action
                     'shtar.render:statement-command))
      (import symbol package))
    ;; What the tool provided, captured once the imports are in place: CL's own
    ;; symbols are inherited here, and a backend's verb is invented per config,
    ;; so neither belongs in the list.
    (setf shtar-user:*provided*
          (loop for symbol being the symbols of package
                for status = (nth-value 1 (find-symbol (symbol-name symbol) package))
                when (and (fboundp symbol) (not (eq status :inherited)))
                  collect symbol))))
