;;;; hook.lisp -- the events shtar announces, and who hears them.
;;;;
;;;; A hook notices that something happened. Every function attached to it runs,
;;;; the return value is ignored, and one broken hook cannot stop the others or
;;;; the run. A *policy* decides what happens instead, and its return value is
;;;; the point -- that is the difference, and it is why they are two mechanisms
;;;; and not one.
;;;;
;;;; Symbols are stored, never function objects: a function object is a snapshot,
;;;; so redefining the function would leave the hook calling the old one. This is
;;;; the mistake LatticeWM wrote down, so it does not get made twice here.

(in-package :shtar.hook)

(defvar *hooks* (make-hash-table :test 'equal))

(defun hook-key (name) (string-downcase (string name)))

(defun add-hook (name function)
  "Attach FUNCTION (a symbol, or a function) to the event NAME.
Adding the same name again replaces rather than accumulates, so evaluating a
config file twice does not run your hook twice."
  (let ((key (hook-key name)))
    (setf (gethash key *hooks*)
          (cons function (remove function (gethash key *hooks*) :test #'equal)))
    key))

(defun remove-hook (name function)
  (let ((key (hook-key name)))
    (setf (gethash key *hooks*) (remove function (gethash key *hooks*) :test #'equal))
    key))

(defun hooks (name) (gethash (hook-key name) *hooks*))

(defun hook-names ()
  (sort (loop for key being the hash-keys of *hooks* collect key) #'string<))

(defun run-hooks (name &rest arguments)
  (dolist (designator (reverse (hooks name)))
    (handler-case
        (apply (if (functionp designator) designator (symbol-function designator))
               arguments)
      (error (e)
        (format *error-output* "shtar: hook ~a, on ~a, failed: ~a~%"
                designator (hook-key name) e))))
  (values))

;;; The config language gets these names.
(eval-when (:load-toplevel :execute)
  (let ((package (find-package :shtar-user)))
    (dolist (symbol '(add-hook remove-hook hooks hook-names))
      (import symbol package))))
