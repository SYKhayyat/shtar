;;;; One call, many answers. A backend may offer to settle a whole group of
;;;; statements at once: :check-many prints the arguments that are satisfied, and
;;;; :list-complete says its :list is already the whole truth. Both are optional:
;;;; without them every statement is asked on its own, exactly as before. A batch
;;;; command that fails is no answer at all -- every statement is asked on its
;;;; own, so a wrong command costs time, never a wrong result.

(in-package :shtar.engine)

(defvar *batch* nil
  "This group's one-call answer: (T . NAMES), or NIL when the backend offered
none. The T is there even for an empty list, so `nothing is satisfied' and `no
answer at all' are different facts.")

(defun group-batch (backend decisions)
  "The group's one-call answer, or NIL when this backend offers none."
  (let ((args (batch-args decisions)))
    (when args
      (multiple-value-bind (names ok) (fetch-batch backend args)
        (when ok (cons t names))))))

(defun batch-pairs (backend pairs)
  "Each pair with the answer :when gives it; a signalling :when is its condition."
  (mapcar (lambda (pair) (cons pair (batch-applies-p backend (cdr pair)))) pairs))

(defun batch-applies-p (backend statement)
  (handler-case (applies-p backend statement)
    (shtar-error (condition) condition)))

(defun accepted-pairs (decisions)
  "The entries whose :when answer says apply; its failure answer counts as yes."
  (remove-if-not #'cdr decisions))

(defun fetch-batch (backend args)
  "Values: the names answered satisfied, and whether the command could answer."
  (let ((command (batch-command backend args)))
    (if (null command)
        (values nil nil)
        (multiple-value-bind (output code) (backend-sh backend command :stdout-only t)
          (values (lines output) (succeeded code))))))

(defun batch-command (backend args)
  "The one command that answers many, or NIL when the backend offers none."
  (unless (backend-lisp backend)
    (cond ((backend-check-many backend)
           (expand (backend-check-many backend) args))
          ((and (backend-list-complete backend) (stringp (backend-list backend)))
           (expand (backend-list backend) '())))))

(defun batch-args (decisions)
  "The arguments one call can answer for, from the statements it can settle."
  (loop for entry in (accepted-pairs decisions)
        for argument = (batch-argument (cdr (car entry)))
        when argument collect argument))

(defun batch-argument (statement)
  "STATEMENT's one argument when a batch may settle it, otherwise NIL."
  (let ((args (stmt-args statement)))
    (when (and args (null (cdr args)) (not (stmt-inverted statement)))
      (arg-string (first args)))))

(defun batch-answer (statement)
  "What the group's one call says about STATEMENT, or NIL to ask the backend."
  (let ((argument (and *batch* (batch-argument statement))))
    (when argument
      (if (member argument (cdr *batch*) :test #'same-name-p) :satisfied :missing))))
