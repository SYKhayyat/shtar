;;;; run.lisp -- the only file that knows a shell exists.

(in-package :shtar.run)

(defvar *env* nil
  "NAME=VALUE strings added to every backend's environment: SHTAR_DIR and
SHTAR_BACKEND_DIR. A backend should not have to guess where it lives.")

(defvar *lock* nil
  "The lock the record holds for the statement being applied, or NIL. A command
backend sees it as $SHTAR_LOCK; a :lisp backend reads *LOCK*. Honoring it -- to
reinstall the version that was there -- is the backend's choice, not the tool's.")

(defparameter *shell* #-win32 "/bin/sh" #+win32 "sh"
  "Templates are shell. On Windows that is the sh on PATH, from Git or MSYS2.")

(defun environment ()
  (append (sb-ext:posix-environ) *env*
          (when *lock* (list (format nil "SHTAR_LOCK=~a" *lock*)))))

(defun run-sh (command)
  "Run COMMAND through *SHELL*. Returns (values output exit-code), output
holding both streams in the order they were written."
  (let ((code -1)
        (text ""))
    (setf text
          (with-output-to-string (out)
            (let ((process (sb-ext:run-program
                            *shell* (list "-c" (format nil "{ ~a ; }" command))
                            :output out :error out :wait t :search #+win32 t #-win32 nil
                            :environment (environment))))
              (setf code (or (sb-ext:process-exit-code process) -1)))))
    (values (string-trim '(#\Newline #\Space) text) code)))

(defun succeeded (code) (and (integerp code) (zerop code)))

(defun first-line (text)
  (let ((nl (position #\Newline text)))
    (if nl (subseq text 0 nl) text)))

(defun command-for (backend action args)
  "The shell command for BACKEND doing ACTION with ARGS, or NIL if the backend
cannot do that action.

Two ways to write a backend, one meaning: the :check/:apply/:revert/:list keys
are templates the tool fills in, and :run is a command that receives the action
word. Sugar and dispenser, same contract."
  (let ((template (case action
                    (:check (backend-check backend))
                    (:apply (backend-apply backend))
                    (:revert (backend-revert backend))
                    (:list (backend-list backend))
                    (:lock (and (stringp (backend-lock backend)) (backend-lock backend))))))
    (cond
      ((and template (string/= template "")) (expand template args))
      ((and (backend-run backend)
            (or (not (eq action :lock)) (eq (backend-lock backend) t)))
       (let ((word (string-downcase (symbol-name action))))
         (if args
             (format nil "~a ~a ~a" (backend-run backend) word
                     (join-args (mapcar (lambda (a) (sh-quote (arg-string a))) args)))
             (format nil "~a ~a" (backend-run backend) word))))
      (t nil))))

(defun perform (backend action args)
  "Do ACTION for BACKEND with ARGS. Returns (values done-p detail).
This is the one place a command backend and a Lisp backend meet: above it there
is one shape, below it there are two, and nothing else in the program knows."
  (let ((function (backend-lisp backend))
        (seconds (backend-timeout backend)))
    (cond
      (function
       (handler-case
           (if seconds
               (sb-ext:with-timeout seconds
                 (multiple-value-bind (done detail) (funcall function action args)
                   (values (and done t) detail)))
               (multiple-value-bind (done detail) (funcall function action args)
                 (values (and done t) detail)))
         (sb-ext:timeout ()
           (values nil (format nil "timed out after ~a second~:p" seconds)))))
      (t
       (let ((command (command-for backend action args)))
         (cond
           ((null command) (values nil nil))
           ((null seconds)
            (multiple-value-bind (output code) (run-sh command)
              (if (succeeded code)
                  (values t nil)
                  (values nil (report-failure command code output)))))
           (t
            (multiple-value-bind (output code timed-out) (run-sh-with-timeout command seconds)
              (cond (timed-out (values nil (format nil "timed out after ~a second~:p: ~a"
                                                   seconds command)))
                    ((succeeded code) (values t nil))
                    (t (values nil (report-failure command code output))))))))))))

(defun report-failure (command code output)
  (let ((line (first-line output)))
    (format nil "~a (exit ~a)~@[ -- ~a~]" command code
            (unless (zerop (length line)) line))))

(defun run-sh-with-timeout (command seconds)
  "Run COMMAND, and kill it if it outstays SECONDS. Returns (values output code
timed-out-p). A watchdog in this thread, not a second one: the process is polled
and the whole thing stays debuggable from one stack."
  (let ((out (make-string-output-stream))
        (deadline (+ (get-internal-real-time)
                     (round (* seconds internal-time-units-per-second))))
        (timed-out nil))
    (let ((process (sb-ext:run-program
                    *shell* (list "-c" (format nil "{ ~a ; }" command))
                    :output out :error out :wait nil :search #+win32 t #-win32 nil
                    :environment (environment))))
      (loop
        (unless (sb-ext:process-alive-p process) (return))
        (when (> (get-internal-real-time) deadline)
          (setf timed-out t)
          (ignore-errors (sb-ext:process-kill process 15))
          (loop repeat 20
                until (not (sb-ext:process-alive-p process))
                do (sleep 0.01))
          (ignore-errors (sb-ext:process-kill process 9))
          (return))
        (sleep 0.01))
      ;; Do not wait for the output pipe to close: a grandchild that outlived the
      ;; shell still holds it, and waiting would cost exactly the timeout we are
      ;; trying to enforce.
      (unless timed-out
        (ignore-errors (sb-ext:process-wait process 0.2))
        (ignore-errors (sb-ext:process-close process)))
      (values (get-output-stream-string out)
              (unless timed-out (or (sb-ext:process-exit-code process) -1))
              timed-out))))

(defun probe (statement)
  "Is STATEMENT already true? :satisfied, :missing, or :unknown (no check)."
  (let* ((backend (find-backend (stmt-backend statement)))
         (has-check (or (backend-lisp backend)
                        (command-for backend :check (stmt-args statement)))))
    (if (null has-check)
        :unknown
        (multiple-value-bind (done detail) (perform backend :check (stmt-args statement))
          (declare (ignore detail))
          (if done
              (if (stmt-inverted statement) :missing :satisfied)
              (if (stmt-inverted statement) :satisfied :missing))))))

(defun enact (statement)
  "Make STATEMENT true (or, when inverted, untrue). Returns (values state detail)
where state is :changed, :failed or :drift."
  (let* ((backend (find-backend (stmt-backend statement)))
         (action (if (stmt-inverted statement) :revert :apply))
         (has-command (or (backend-lisp backend)
                          (command-for backend action (stmt-args statement)))))
    (cond
      ((null has-command)
       (if (stmt-inverted statement)
           (values :failed
                   (format nil "backend ~s has no revert command, so it cannot be absent"
                           (stmt-backend statement)))
           (values :drift
                   (format nil "backend ~s has no apply command: reported, not repaired"
                           (stmt-backend statement)))))
      (t (multiple-value-bind (done detail) (perform backend action (stmt-args statement))
           (if done
               (values :changed (or detail (command-for backend action (stmt-args statement))))
               (values :failed (or detail
                                   (format nil "backend ~s said no" (stmt-backend statement))))))))))

(defun items (backend)
  "Everything BACKEND currently provides. NIL when it cannot say.
A Lisp backend returns the list itself; a command backend returns lines of text,
which is the whole difference this tier buys."
  (cond
    ((backend-lisp backend)
     (let ((result (funcall (backend-lisp backend) :list nil)))
       (when (listp result) (mapcar #'princ-to-string result))))
    (t (let ((command (command-for backend :list nil)))
         (when command
           (multiple-value-bind (output code) (run-sh command)
             (when (succeeded code) (lines output))))))))

(defun lock-capable-p (backend)
  (and (backend-lock backend) t))

(defun lock-of (statement)
  "What STATEMENT resolved to, as the backend's :lock reports it, or NIL.
A template or :run answers with its first line of output; a function or a
:lisp backend answers with a value, printed. Failure is NIL, not an error: a
lock that cannot be read is a missing fact, and the run goes on."
  (let* ((backend (find-backend (stmt-backend statement)))
         (lock (backend-lock backend))
         (args (stmt-args statement))
         (value
           (handler-case
               (cond
                 ((null lock) nil)
                 ((and (eq lock t) (backend-lisp backend))
                  (funcall (backend-lisp backend) :lock args))
                 ((or (stringp lock) (eq lock t))
                  (let ((command (command-for backend :lock args)))
                    (when command
                      (multiple-value-bind (output code) (run-sh command)
                        (when (succeeded code) (first-line output))))))
                 (t (funcall (resolve-function lock :lock (backend-name backend)) args)))
             (shtar-error (e) (error e))
             (error () nil))))
    (when value
      (let ((text (string-trim '(#\Space #\Tab #\Newline)
                               (if (stringp value) value (princ-to-string value)))))
        (unless (zerop (length text)) text)))))

(eval-when (:load-toplevel :execute)
  (import '*lock* (find-package :shtar-user)))
