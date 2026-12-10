(in-package :shtar.backend)

(defun lisp-function (name designator)
  "The function a :lisp backend answers the four actions with. An inline lambda is
compiled here, once; a symbol stays late-bound so redefining it still works."
  (let ((form (normalize-function designator)))
    (cond ((null form) nil)
          ((functionp form) form)
          ((and (symbolp form) (fboundp form)) (symbol-function form))
          (t (fail 'backend-error
                   "backend ~s :lisp names ~s, and the config defines no such function"
                   (string-downcase (string name)) designator)))))

(defun defined-in-current-file-p (key)
  "Was KEY already defined by the file being read right now?"
  (and (gethash key *backends*)
       (equal (gethash key *backend-origin*) (car *site*))))

(defun check-contract (key function run check apply lock)
  "Reject a backend that says two contradictory things about itself."
  (when (and function (or run check apply))
    (fail 'backend-error
          "backend ~s has both :lisp and commands; a backend is one or the other" key))
  (when (and (eq lock t) (not (or run function)))
    (fail 'backend-error
          "backend ~s says :lock t, which asks its :run command or :lisp function -- and it has neither. Give :lock a template instead, like \"dpkg-query -W -f '${Version}' {1}\"" key)))
