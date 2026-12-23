(in-package :shtar.render)
(defun guarded (out statement label &optional (action :apply) (args nil args-given))
  "Write one guarded statement: its comment, then the command under its check."
  (let* ((backend (find-backend (stmt-backend statement)))
         (args (if args-given args (stmt-args statement))))
    (write-comment out statement label)
    (write-backend-env out statement)
    (write-guard out statement action
                 (command-for backend :check args)
                 (command-for backend action args))))
(defun write-backend-env (out statement)
  "Export SHTAR_BACKEND_DIR as the directory the backend itself was loaded from."
  (let ((dir (backend-origin-directory (stmt-backend statement))))
    (when dir
      (format out "export SHTAR_BACKEND_DIR=~a~%" (sh-quote dir)))))

(defun write-comment (out statement label)
  (format out "~%# ~a  (~a)~@[  ~a~]~%" (comment-text label)
          (if (stmt-inverted statement) "must be absent" "must be present")
          (comment-site statement)))

(defun comment-site (statement)
  "The site as comment text, or NIL when the statement has no form."
  (let ((site (site-label statement)))
    (and site (comment-text site))))

(defun comment-text (text)
  "TEXT on one line: a control character becomes a visible escape, so an
argument can never end the comment line and run as a command."
  (with-output-to-string (out)
    (loop for char across (princ-to-string text)
          do (if (control-char-p char)
                 (format out "\\x~2,'0x" (char-code char))
                 (princ char out)))))

(defun control-char-p (char)
  "A character that would break the line the comment sits on."
  (or (< (char-code char) 32) (= (char-code char) 127)))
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
