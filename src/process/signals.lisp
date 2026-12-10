(in-package :shtar.process)

(defun kill-tree (process &optional (signal 15))
  "Signal PROCESS and everything it started."
  (let ((pid (sb-ext:process-pid process)))
    (when pid
      #+win32 (ignore-errors
                (sb-ext:run-program "taskkill" (list "/T" "/F" "/PID" (princ-to-string pid))
                                    :search t :output nil :error nil))
      #-win32 (ignore-errors (sb-posix:kill (- pid) signal)))))

(defun abandon (process)
  "Stop PROCESS and its tree: politely, then not."
  (when (sb-ext:process-alive-p process)
    (kill-tree process 15)
    (loop repeat 20 until (not (sb-ext:process-alive-p process)) do (sleep 0.01))
    (when (sb-ext:process-alive-p process) (kill-tree process 9))
    (ignore-errors (sb-ext:process-wait process 0.5))))
