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
(defun check-contract (backend)
  "Reject a backend that says two contradictory things about itself."
  (check-key-types backend)
  (check-one-shape backend)
  (check-after-shape backend)
  (check-lock-answerable backend)
  (check-list-answerable backend))
(defun proper-list-p (value)
  (loop while (consp value) do (setf value (cdr value))
        finally (return (null value))))
(defun after-names-p (after)
  (and (proper-list-p after)
       (every (lambda (name) (or (stringp name) (symbolp name))) after)))
(defun check-after-shape (backend)
  (let ((after (backend-after backend)))
    (when (and after (not (after-names-p after)))
      (fail 'backend-error
            "backend ~s says :after ~s -- :after takes a list of backend names, like (first second)"
            (backend-name backend) after))))
(defun check-after-targets ()
  "Every name a backend waits for is a backend this tool knows."
  (dolist (name (backend-names))
    (dolist (target (backend-after (find-backend name)))
      (let ((wanted (string-downcase (string target))))
        (unless (gethash wanted *backends*)
          (fail 'backend-error
                "backend ~s says :after ~a, and no backend named ~a exists"
                name target wanted))))))
(defun check-one-shape (backend)
  (let ((commands (loop for slot in '(run check apply revert list check-many covers)
                        thereis (slot-value backend slot))))
    (when (and (backend-lisp backend) commands)
      (fail 'backend-error
            "backend ~s has both :lisp and commands; a backend is one or the other"
            (backend-name backend)))))
(defun check-list-answerable (backend)
  "A list cannot be `complete' when there is no list."
  (when (and (backend-list-complete backend) (not (backend-list backend)))
    (fail 'backend-error
          "backend ~s says :list-complete t, and has no :list to complete"
          (backend-name backend))))
(defun check-lock-answerable (backend)
  (when (and (eq (backend-lock backend) t)
             (not (or (backend-run backend) (backend-lisp backend))))
    (fail 'backend-error
          "backend ~s says :lock t, which asks its :run command or :lisp function -- and it has neither. Give :lock a template instead, like \"dpkg-query -W -f '${Version}' {1}\""
          (backend-name backend))))
