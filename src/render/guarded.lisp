(in-package :shtar.render)

(defun guarded (out statement label &optional (action :apply) (args nil args-given))
  "Write one guarded statement: its comment, then the command under its check."
  (let* ((backend (find-backend (stmt-backend statement)))
         (args (if args-given args (stmt-args statement)))
         (check (command-for backend :check args))
         (command (command-for backend action args)))
    (format out "~%# ~a  (~a)~%" label
            (if (stmt-inverted statement) "must be absent" "must be present"))
    (write-guard out statement action check command)))

(defun write-guard (out statement action check command)
  (cond
    ((and (null command) (backend-lisp (find-backend (stmt-backend statement))))
     (format out "# backend ~a is a Lisp function: it has no shell form~%"
             (stmt-backend statement)))
    ((null command)
     (format out "echo 'no ~(~a~) command in backend ~a' >&2~%"
             action (stmt-backend statement)))
    ((null check) (format out "~a~%" command))
    ((stmt-inverted statement)
     (format out "if ~a >/dev/null 2>&1; then ~a; fi~%" check command))
    (t (format out "if ! { ~a ; } >/dev/null 2>&1; then ~a; fi~%" check command))))
