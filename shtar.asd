;;;; shtar.asd -- the load order, and the only place it is written down.
;;;;
;;;; Each file depends only on the files above it. There is no cycle and no
;;;; module reaches backwards: the reader cannot run anything, and the runner
;;;; cannot parse text.

(asdf:defsystem "shtar"
  :version "0.1.0"
  :description "Declarative machine state: the file says what shall be, the backends say how."
  :license "MIT"
  :serial t
  :components
  ((:module "src"
    :serial t
    :components
    ((:file "packages")
     (:file "conditions")
     (:file "template")
     (:file "statement")
     (:file "sexp")
     (:file "verbs")
     (:file "backend")
     (:file "run")
     (:file "record")
     (:file "render")
     (:file "parallel")
     (:file "hook")
     (:file "engine")
     (:file "report")
     (:file "cli")))))
