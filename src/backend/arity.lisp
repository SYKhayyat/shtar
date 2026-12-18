;;;; Argument counts for template-only backends.
(in-package :shtar.backend)
(defun brace-key (key)
  "KEY as a positive argument number, or NIL when it is not one."
  (when (and (plusp (length key)) (every #'digit-char-p key))
    (parse-integer key)))
(defun next-brace (text open)
  (let ((close (position #\} text :start (1+ open))))
    (if close (1+ close) (length text))))
(defun brace-value (text open)
  (let ((close (position #\} text :start (1+ open))))
    (when (and close (not (and (plusp open)
                               (char= (char text (1- open)) #\$))))
      (brace-key (subseq text (1+ open) close)))))
(defun largest-brace-key (text)
  "The largest {N} in TEXT, ignoring ${X} and {*}."
  (loop with max = 0 with index = 0
        for open = (position #\{ text :start index)
        while open do (setf max (max max (or (brace-value text open) 0))
                            index (next-brace text open))
        finally (return max)))
(defun template-only-p (backend)
  (and (not (backend-run backend)) (not (backend-lisp backend))))
(defun template-arity (backend)
  "The most arguments BACKEND's templates ask for, and at least one."
  (max 1
       (reduce #'max
               (loop for value in (list (backend-check backend)
                                        (backend-apply backend)
                                        (backend-revert backend)
                                        (backend-list backend))
                     when (stringp value) collect (largest-brace-key value))
               :initial-value 0)))
(defun warn-surplus (statement backend)
  (format *error-output*
          "shtar: ~a: backend ~s is a :run/:lisp command, so shtar cannot check how many arguments it uses (got ~a)~@[  (~a)~]~%"
          (backend-name backend) (backend-name backend)
          (length (shtar.statement:stmt-args statement))
          (shtar.statement:site-label statement)))
(defun check-statement-arity (statements)
  "Template-only backends refuse an argument past their arity."
  (dolist (statement statements)
    (let* ((backend (find-backend (shtar.statement:stmt-backend statement)))
           (arity (template-arity backend))
           (args (shtar.statement:stmt-args statement)))
      (if (template-only-p backend)
          (check-template-args statement backend arity args)
          (when (> (length args) 1) (warn-surplus statement backend))))))
(defun check-template-args (statement backend arity args)
  (when (> (length args) arity)
    (let ((*site* (shtar.statement:stmt-site statement)))
      (fail 'config-error "~s takes at most ~a argument~:p, so it ignores ~s"
            (backend-name backend) arity (nthcdr arity args)))))
