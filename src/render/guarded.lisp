(in-package :shtar.render)
(defun guarded (out statement label &optional (action :apply) (args nil args-given))
  "Write one guarded statement: its comment, then the command under its check."
  (let* ((backend (find-backend (stmt-backend statement)))
         (args (if args-given args (stmt-args statement))))
    (write-comment out statement label)
    (write-guard out statement action
                 (command-for backend :check args)
                 (command-for backend action args))))
(defun write-comment (out statement label)
  (format out "~%# ~a  (~a)~@[  ~a~]~%" label
          (if (stmt-inverted statement) "must be absent" "must be present")
          (site-label statement)))
(defun write-guard (out statement action check command)
  (cond
    ((null command) (write-no-command out statement action))
    ((null check) (format out "~a~%" command))
    ((stmt-inverted statement)
     (format out "if ~a >/dev/null 2>&1; then ~a; fi~%" check command))
    (t (format out "if ! { ~a ; } >/dev/null 2>&1; then ~a; fi~%" check command))))
(defun write-no-command (out statement action)
  "A Lisp backend has no shell form, and the file says so instead of lying."
  (if (backend-lisp (find-backend (stmt-backend statement)))
      (format out "# backend ~a is a Lisp function: it has no shell form~%"
              (stmt-backend statement))
      (format out "echo 'no ~(~a~) command in backend ~a' >&2~%"
              action (stmt-backend statement))))
(defun write-env (out)
  "The environment a backend script needs, baked in at emit time."
  (dolist (assignment shtar.run:*env*)
    (let ((at (position #\= assignment)))
      (when at
        (format out "export ~a=~a~%" (subseq assignment 0 at)
                (sh-quote (subseq assignment (1+ at))))))))
