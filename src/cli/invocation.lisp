;;;; What each verb takes, checked before it runs. Verbs do not ignore words.

(in-package :shtar.cli)

(defparameter *global-options*
  '(:config :dir :backend-dir :lib-dir :record :no-record :help :version)
  "Options every verb accepts.")

(defparameter *verb-options*
  '((:sync :prune) (:commands :all) (:forget :gone))
  "The options one verb alone accepts.")

(defparameter *verb-arity*
  '((:check 0 0) (:sync 0 0) (:emit 0 1) (:adopt 1 1) (:backends 0 0)
    (:commands 0 1) (:describe 1 1) (:doctor 0 0) (:init 0 1) (:repl 0 0)
    (:completion 0 1) (:claim 1 1000) (:forget 0 1000) (:help 0 1) (:version 0 0))
  "Words a verb takes after its name: fewest, most. Forget judges its own.")

(defun check-invocation (verb options)
  "Refuse an option or a word VERB does not take, instead of ignoring it."
  (check-verb-options verb options)
  (check-verb-words verb (getf options :positional)))

(defun check-verb-options (verb options)
  (loop for (key value) on options by #'cddr
        when (and value (not (eq key :positional))
                  (not (option-allowed-p (verb-name verb) key)))
          do (fail 'config-error "~(~a~) does not take --~(~a~)" (verb-word verb) key)))

(defun option-allowed-p (name key)
  (or (member key *global-options*)
      (member key (cdr (assoc name *verb-options*)))))

(defun check-verb-words (verb words)
  (destructuring-bind (low high) (verb-bounds (verb-name verb))
    (unless (<= low (length words) high)
      (fail 'config-error "~a takes ~a, not ~a word~:p: ~s"
            (verb-word verb) (expectation low high) (length words) words))))

(defun verb-bounds (name)
  (or (cdr (assoc name *verb-arity*)) (list 0 1000)))

(defun expectation (low high)
  (cond ((= low high) (format nil "~a" low))
        ((>= high 1000) "some words")
        (t (format nil "~a to ~a" low high))))
