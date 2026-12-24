;;;; Run a command and read its output. Nothing outlives the call.
;;;;
;;;; Both streams go to one place in the order written, unless STDOUT-ONLY:
;;;; what :list and :lock read is items, and a manager's warning on stderr is not
;;;; one. An interrupted run takes its command down with it, or an install
;;;; continues after the person stopped it.

(in-package :shtar.process)

(defun spawn (command out stderr &key wait)
  "Start COMMAND. stdout goes to OUT, stderr to STDERR, where NIL discards.
A command the operating system will not start is a run error, never a crash."
  (handler-case
      (sb-ext:run-program *shell* (list "-c" (format nil "{ ~a ; }" command))
                          :output out :error stderr :wait wait
                          :search #+win32 t #-win32 nil
                          :environment (environment))
    (error (condition)
      (fail 'run-error "cannot start ~a: ~a" *shell* condition))))

(defun run-sh (command &key stdout-only)
  "Run COMMAND. Values: its output, and its exit code."
  (let ((out (make-string-output-stream)))
    (let ((process (spawn command out (unless stdout-only out) :wait nil)))
      (unwind-protect
           (progn (sb-ext:process-wait process)
                  (sb-ext:process-close process)
                  (values (output-text out)
                          (or (sb-ext:process-exit-code process) -1)))
        (abandon process)))))

(defun output-text (stream)
  (string-trim '(#\Newline #\Space) (get-output-stream-string stream)))

(defun run-sh-with-timeout (command seconds)
  "Run COMMAND and stop it if it outstays SECONDS. Values: output, code,
timed-out-p. A watchdog in this thread, not a second one: one stack to read."
  (let ((out (make-string-output-stream)))
    (let ((process (spawn command out out :wait nil)))
      (unwind-protect (timed-result out process seconds)
        (abandon process)
        (ignore-errors (sb-ext:process-close process))))))

(defun timed-result (out process seconds)
  (let ((timed-out (await-deadline process seconds)))
    (stop-or-finish process timed-out)
    (timeout-values out process timed-out)))

(defun stop-or-finish (process timed-out)
  (if timed-out (abandon process) (finish-process process)))
(defun timeout-values (out process timed-out)
  ;; Do not wait for the output pipe to close on a timeout: a grandchild that
  ;; outlived the group still holds it.
  (values (get-output-stream-string out)
          (unless timed-out (or (sb-ext:process-exit-code process) -1))
          timed-out))

(defun await-deadline (process seconds)
  "Wait for PROCESS, and return T when SECONDS ran out first."
  (let ((deadline (+ (get-internal-real-time)
                     (round (* seconds internal-time-units-per-second)))))
    (loop
      (unless (sb-ext:process-alive-p process) (return nil))
      (when (> (get-internal-real-time) deadline) (return t))
      (sleep 0.01))))

(defun finish-process (process)
  (ignore-errors (sb-ext:process-wait process 0.2))
  (ignore-errors (sb-ext:process-close process)))
