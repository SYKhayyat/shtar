;;;; run.lisp -- the only file that knows a shell exists.

(in-package :shtar.run)

(defvar *env* nil
  "NAME=VALUE strings added to every backend's environment: SHTAR_DIR and
SHTAR_BACKEND_DIR. A backend should not have to guess where it lives.")

(defun environment ()
  (append (sb-ext:posix-environ) *env*))

(defun run-sh (command)
  "Run COMMAND through /bin/sh. Returns (values output exit-code), output
holding both streams in the order they were written."
  (let ((code -1)
        (text ""))
    (setf text
          (with-output-to-string (out)
            (let ((process (sb-ext:run-program
                            "/bin/sh" (list "-c" (format nil "{ ~a ; }" command))
                            :output out :error out :wait t :search nil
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
                    (:list (backend-list backend)))))
    (cond
      ((and template (string/= template "")) (expand template args))
      ((backend-run backend)
       (let ((word (string-downcase (symbol-name action))))
         (if args
             (format nil "~a ~a ~a" (backend-run backend) word
                     (join-args (mapcar (lambda (a) (sh-quote (arg-string a))) args)))
             (format nil "~a ~a" (backend-run backend) word))))
      (t nil))))

(defun probe (statement)
  "Is STATEMENT already true? :satisfied, :missing, or :unknown (no check)."
  (let* ((backend (find-backend (stmt-backend statement)))
         (command (command-for backend :check (stmt-args statement))))
    (cond
      ((null command) :unknown)
      (t (multiple-value-bind (output code) (run-sh command)
           (declare (ignore output))
           (if (succeeded code)
               (if (stmt-inverted statement) :missing :satisfied)
               (if (stmt-inverted statement) :satisfied :missing)))))))

(defun enact (statement)
  "Make STATEMENT true (or, when inverted, untrue). Returns (values state detail)
where state is :changed, :failed or :drift."
  (let* ((backend (find-backend (stmt-backend statement)))
         (action (if (stmt-inverted statement) :revert :apply))
         (command (command-for backend action (stmt-args statement))))
    (cond
      ((null command)
       (if (stmt-inverted statement)
           (values :failed
                   (format nil "backend ~s has no revert command, so it cannot be absent"
                           (stmt-backend statement)))
           (values :drift
                   (format nil "backend ~s has no apply command: reported, not repaired"
                           (stmt-backend statement)))))
      (t (multiple-value-bind (output code) (run-sh command)
           (if (succeeded code)
               (values :changed command)
               (values :failed
                       (format nil "~a (exit ~a)~@[ -- ~a~]"
                               command code
                               (let ((line (first-line output)))
                                 (unless (zerop (length line)) line))))))))))

(defun items (backend)
  "Everything BACKEND currently provides, one per line. NIL when it cannot say."
  (let ((command (command-for backend :list nil)))
    (when command
      (multiple-value-bind (output code) (run-sh command)
        (when (succeeded code) (lines output))))))
