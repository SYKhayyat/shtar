;;;; shtar.asd -- the load order, and the only place it is written down.
;;;;
;;;; Every folder is one concept and one package, and each depends only on the
;;;; folders above it. There is no cycle and no module reaches backwards: the
;;;; reader cannot run anything, and the runner cannot parse text.

(asdf:defsystem "shtar"
  :version "0.1.0"
  :description "Declarative machine state: the file says what shall be, the backends say how."
  :license "MIT"
  :serial t
  :components
  ((:module "src"
    :serial t
    :components
    ((:module "conditions"
      :serial t
      :components ((:file "package") (:file "site") (:file "conditions")
                   (:file "fail")))
     (:module "functions"
      :serial t
      :components ((:file "package") (:file "inline") (:file "resolve")))
     (:module "text"
      :serial t
      :components ((:file "package") (:file "home") (:file "argument")
                   (:file "join") (:file "placeholder") (:file "expand")
                   (:file "quote") (:file "json")))
     (:module "statement"
      :serial t
      :components ((:file "package") (:file "statement") (:file "collection")
                   (:file "print") (:file "verb")))
     (:module "reader"
      :serial t
      :components ((:file "package") (:file "state") (:file "slurp")
                   (:file "form") (:file "hint") (:file "read-file")))
     (:module "backend"
      :serial t
      :components ((:file "package") (:file "struct") (:file "registry")
                   (:file "contract") (:file "register") (:file "define")
                   (:file "lookup") (:file "paths") (:file "load")
                   (:file "layers")))
     (:module "process"
      :serial t
      :components ((:file "package") (:file "environment") (:file "spawn")
                   (:file "signals") (:file "run")))
     (:module "presence"
      :serial t
      :components ((:file "package") (:file "presence")))
     (:module "run"
      :serial t
      :components ((:file "package") (:file "command") (:file "perform")
                   (:file "probe") (:file "enact") (:file "items")
                   (:file "lock")))
     (:module "record"
      :serial t
      :components ((:file "package") (:file "state") (:file "identity")
                   (:file "generations") (:file "read") (:file "write")
                   (:file "entries") (:file "lockfile") (:file "forget")
                   (:file "claim") (:file "orphans")))
     (:module "render"
      :serial t
      :components ((:file "package") (:file "registry") (:file "define")
                   (:file "vocabulary") (:file "guarded") (:file "sh")
                   (:file "sexp")))
     (:module "parallel"
      :serial t
      :components ((:file "package") (:file "threads")))
     (:module "hook"
      :serial t
      :components ((:file "package") (:file "registry") (:file "run")))
     (:module "engine"
      :serial t
      :components ((:file "package") (:file "result") (:file "groups")
                   (:file "phases") (:file "policy") (:file "locks")
                   (:file "check") (:file "recorder") (:file "record-update")
                   (:file "apply") (:file "sync") (:file "orphans")
                   (:file "prune")
                   (:file "plan") (:file "adopt")))
     (:module "report"
      :serial t
      :components ((:file "package") (:file "tags") (:file "results")
                   (:file "summary")))
     (:module "config"
      :serial t
      :components ((:file "package") (:file "builtins") (:file "identity")
                   (:file "vocabulary")))
     (:module "cli"
      :serial t
      :components ((:file "package") (:file "usage") (:file "arguments")
                   (:file "parse") (:file "paths") (:file "configuration")
                   (:file "dispatch") (:file "commands") (:file "main")))))))
