;;;; THE CONTRACT, in one line: a backend is a command that is given an action
;;;; word and the statement's arguments.
;;;;
;;;;   apt check ripgrep        -> exit 0 means satisfied
;;;;   apt apply ripgrep        -> make it so
;;;;   apt revert ripgrep       -> make it not so
;;;;   apt list                 -> one item per line, everything it provides
;;;;
;;;; Four action words, one command. The :check/:apply/:revert/:list keys are
;;;; sugar for the same thing: the tool generates the dispatcher for you when you
;;;; would rather not write one.

(in-package :shtar.backend)

(defstruct (backend (:constructor make-backend
                                  (&key name check apply revert list check-many covers run
                                        after parallel list-complete
                                        when retry on-failure lisp timeout lock)))
  (name "" :read-only t)
  check apply revert list      ; templates with {} {1}.. -- sugar
  check-many                   ; one template for the whole group: what is satisfied
  covers                       ; one template for a prune: the listed items the file covers
  run                          ; the command that receives the action word
  after                        ; backend names that must finish first
  parallel                     ; statements of this backend may run together
  list-complete                ; is :list the whole truth, or only the top of it?
  ;; The four opinions the engine would otherwise hold on your behalf.
  when                         ; (function of the statement) -> should it run here?
  retry                        ; how many extra attempts an apply failure earns
  on-failure                   ; (function of statement and result) -> :stop or not
  lisp                         ; (function of action and args) instead of a command
  timeout                      ; seconds a statement may take before it is abandoned
  lock)                        ; what a statement resolved to: a template, a function
                               ; of the args, or T to ask the :run command / :lisp function

(defun backend-fields (backend)
  "The keys BACKEND sets, in the order a reader wants them: what it can do."
  (loop for slot in '(check apply revert list check-many covers run after parallel
                      list-complete retry timeout when on-failure lisp lock)
        for value = (slot-value backend slot)
        when value collect (cons slot value)))
