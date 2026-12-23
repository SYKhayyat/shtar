;;;; The verbs, as data: the word, what it takes, one line of summary, and what
;;;;
;;;; runs. This table is the source of `shtar help', `shtar commands', the
;;;; completion script and doc/reference.org, so a verb cannot exist in one of
;;;; them and be missing from the others.
(in-package :shtar.cli)
(defstruct verb
  (name nil :read-only t)         ; the keyword PARSE returns
  (args "" :read-only t)          ; what follows the word, for usage
  (summary "" :read-only t)       ; one line, no full stop missing
  (function nil :read-only t))    ; the symbol called with the options
(defparameter *verbs*
  (list
   (make-verb :name :check :function 'run-check
              :summary "Probe every statement, change nothing. Exit 1 if unsatisfied.")
   (make-verb :name :sync :function 'run-sync
              :summary "Probe, then apply what is missing. --prune also removes.")
   (make-verb :name :emit :args "FORMAT" :function 'run-emit
              :summary "Print the run as a script: sh (default), sexp, or a DEFRENDERER.")
   (make-verb :name :adopt :args "BACKEND" :function 'run-adopt
              :summary "Print statements for what BACKEND already provides.")
   (make-verb :name :backends :function 'list-backends
              :summary "List the backends found on the search path.")
   (make-verb :name :commands :args "[PATTERN]" :function 'run-commands
              :summary "List the verbs, the backends, and the functions in your config.")
   (make-verb :name :describe :args "NAME" :function 'run-describe
              :summary "Explain one name: a verb, a backend, or a function.")
   (make-verb :name :doctor :function 'run-doctor
              :summary "Say what this machine has: shell, backends, config, record.")
   (make-verb :name :init :args "[DIR]" :function 'run-init
              :summary "Write a config that already works, into DIR.")
   (make-verb :name :repl :function 'run-repl
              :summary "Read config forms from the terminal, one line at a time.")
   (make-verb :name :completion :args "SHELL" :function 'run-completion
              :summary "Print a completion script for bash or zsh.")
   (make-verb :name :claim :args "BACKEND ARG..." :function 'run-claim
              :summary "Claim an entry in the record, so deleting its line removes it.")
   (make-verb :name :forget :args "[BACKEND ARG...]" :function 'run-forget
              :summary "Forget a recorded entry, or sections whose config is gone.")
   (make-verb :name :help :args "[VERB]" :function 'print-usage
              :summary "Print the manual, or one verb's usage and docstring.")
   (make-verb :name :version :function 'print-version
              :summary "Print the version, and nothing else."))
  "Every word shtar itself spells, in the order `shtar help' lists them.")
(defun find-verb (name) (find name *verbs* :key #'verb-name))
(defun verb-word (verb) (string-downcase (symbol-name (verb-name verb))))
(defun verb-words () (mapcar #'verb-word *verbs*))
