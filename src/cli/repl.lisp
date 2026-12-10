;;;; A REPL: the config language, live, and nothing written down.

(in-package :shtar.cli)

(defun run-repl (options)
  "Read forms from the terminal until :quit. The config is already loaded."
  (repl-load options)
  (format t "~&shtar ~a on ~a. :help lists the commands, (statements) the file.~%"
          (version) (config-file options))
  (repl-loop)
  0)

(defun repl-load (options)
  (handler-case (repl-loaded options)
    (error (condition) (repl-say "~a" condition))))

(defun repl-loaded (options)
  (load-backends (backend-directory options))
  (clear-statements)
  (read-and-eval-file (config-file options))
  (repl-say "~a statement~:p read." (length (statements))))

(defun repl-say (control &rest args)
  (format t "~&; ~?~%" control args))

(defun repl-loop ()
  (let ((form (repl-form)))
    (when form
      (repl-do form)
      (repl-loop))))

(defun repl-form ()
  (format t "~&shtar> ")
  (finish-output)
  (let ((line (read-line *standard-input* nil :eof)))
    (cond ((eq line :eof) nil)
          ((zerop (length (string-trim '(#\Space #\Tab #\Return) line))) (repl-form))
          (t (read-complete line)))))

(defun read-complete (text)
  (handler-case (read-text text)
    (end-of-file () (read-complete (more-text text)))))

(defun more-text (text)
  (format t "~&... ")
  (finish-output)
  (let ((line (read-line *standard-input* nil :eof)))
    (if (eq line :eof)
        (error 'end-of-file)
        (concatenate 'string text (string #\Newline) line))))

(defun read-text (text)
  (with-input-from-string (in text)
    (let ((*package* (find-package :shtar-user)) (*read-eval* nil))
      (read in nil :eof))))

(defun repl-do (form)
  (if (keywordp form) (repl-command form) (repl-eval form)))

(defun repl-eval (form)
  (let ((*package* (find-package :shtar-user)))
    (handler-case (repl-print (eval form))
      (error (condition) (repl-say "~a" condition)))))

(defun repl-print (value)
  (if (statement-list-p value)
      (repl-statements-of value)
      (let ((*print-length* 20) (*print-level* 5) (*print-circle* t))
        (format t "~&~a~%" value)))
  value)

(defun statement-list-p (value)
  (and (consp value) (every #'stmt-p value)))

(defun repl-statements-of (statements)
  (dolist (statement statements) (repl-statement statement))
  (format t "~&; ~a statement~:p~%" (length statements)))

(defun repl-command (keyword)
  (let ((name (string-downcase (symbol-name keyword))))
    (cond ((member name '("quit" "q") :test #'string=) (sb-ext:exit :code 0))
          ((member name '("help" "h") :test #'string=) (repl-help))
          ((string= name "check") (repl-report (check-all (statements))))
          ((string= name "sync") (repl-report (sync-all (statements))))
          ((string= name "emit") (princ (emit (statements) "sh")) (terpri))
          ((string= name "statements") (repl-statements))
          (t (repl-say "no command ~a. :help lists them" name)))))

(defun repl-report (results)
  (print-results results)
  (summary-line results))

(defun repl-statements () (repl-statements-of (statements)))

(defun repl-statement (statement)
  (format t "~&~@[absent ~](~(~a~)~{ ~s~})~%" (stmt-inverted statement)
          (stmt-backend statement) (stmt-args statement)))

(defun repl-help ()
  (format t "~&; :help            this list~%; :check           probe the file, change nothing~%; :sync            converge the machine to the file~%; :emit            print the run as a shell script~%; :statements      what the file asked for, one per line~%; :quit            leave~%; anything else is Common Lisp, evaluated in the config's package~%"))
