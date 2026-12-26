;;;; shtar.asd -- the load order, and the only place it is written down.
;;;;
;;;; Every folder is one concept and one package, and each depends only on the
;;;; folders above it. There is no cycle and no module reaches backwards: the
;;;; reader cannot run anything, and the runner cannot parse text.

(asdf:defsystem "shtar"
  :version "0.3.0"
  :description "Declarative machine state: the file says what shall be, the backends say how."
  :license "MIT"
  :serial t
  :components
  ((:module "src"
    :serial t
    :components
    ((:module "conditions"
      :serial t
      :components ((:file "package") (:file "site") (:file "conditions")))
     (:module "functions"
      :serial t
      :components ((:file "package") (:file "functions")))
     (:module "text"
      :serial t
      :components ((:file "package") (:file "argument") (:file "join")
                   (:file "expand") (:file "quote") (:file "json")))
     (:module "statement"
      :serial t
      :components ((:file "package") (:file "statement") (:file "print")
                   (:file "verb")))
     (:module "reader"
      :serial t
      :components ((:file "package") (:file "state") (:file "slurp")
                   (:file "depth") (:file "depth-walk") (:file "form") (:file "hint")
                   (:file "read-file")))
     (:module "backend"
      :serial t
      :components ((:file "package") (:file "struct") (:file "keys") (:file "register")
                   (:file "contract") (:file "arity") (:file "define") (:file "lookup")
                   (:file "load") (:file "layers")))
     (:module "process"
      :serial t
      :components ((:file "package") (:file "environment") (:file "signals")
                   (:file "run")))
     (:module "presence"
      :serial t
      :components ((:file "package") (:file "presence")))
     (:module "run"
      :serial t
      :components ((:file "package") (:file "facts") (:file "command")
                   (:file "perform") (:file "probe") (:file "enact")
                   (:file "items") (:file "lock")))
     (:module "record"
      :serial t
      :components ((:file "package") (:file "state") (:file "identity")
                   (:file "read") (:file "write") (:file "entries")
                   (:file "lockfile") (:file "ownership") (:file "orphans")
                   (:file "lifecycle")))
     (:module "parallel"
      :serial t
      :components ((:file "package") (:file "threads")))
     (:module "hook"
      :serial t
      :components ((:file "package") (:file "hooks")))
     (:module "engine"
      :serial t
      :components ((:file "package") (:file "result") (:file "groups")
                   (:file "phases") (:file "policy") (:file "locks")
                   (:file "batch") (:file "check") (:file "recorder") (:file "apply")
                   (:file "sync") (:file "orphans") (:file "prune")
                   (:file "plan") (:file "adopt")))
     (:module "render"
      :serial t
      :components ((:file "package") (:file "registry") (:file "define")
                   (:file "vocabulary") (:file "guard") (:file "guarded")
                   (:file "builtins")))
     (:module "report"
      :serial t
      :components ((:file "package") (:file "results") (:file "summary")))
     (:module "config"
      :serial t
      :components ((:file "package") (:file "builtins") (:file "vocabulary")))
     (:module "cli"
      :serial t
      :components ((:file "package") (:file "version") (:file "verbs")
                   (:file "usage") (:file "parse") (:file "invocation") (:file "paths")
                   (:file "configuration") (:file "run-verbs") (:file "forget")
                   (:file "user-commands") (:file "discover") (:file "describe")
                   (:file "doctor") (:file "programs")
                   (:file "init") (:file "repl") (:file "completion")
                   (:file "reference") (:file "dispatch") (:file "main")))))))
