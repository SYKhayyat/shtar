;;;; One writer at a time.
;;;;
;;;; A scheduled sync and a hand-run one must not both read the record, both
;;;; install, and have the slower one write over the faster one's entries. flock
;;;; on a file beside the record: the kernel drops it when the process dies, so a
;;;; crash never leaves a stale lock behind for a person to find and delete.

(in-package :shtar.record)

(defmacro with-record-held (&body body)
  "Run BODY as the only shtar that may change the record."
  `(call-with-record-held (lambda () ,@body)))

(defun call-with-record-held (function)
  (if (not (recording-p))
      (funcall function)
      (let ((path (format nil "~a.lock" (namestring *record-path*))))
        (handler-case (hold-record path function)
          (shtar-error (condition) (error condition))
          (error (condition) (record-refused condition))))))

(defun hold-record (path function)
  "Acquire the lock at PATH, then run FUNCTION with it held."
  (ensure-directories-exist path)
  #-win32 (hold-with-flock path function)
  #+win32 (hold-on-windows path function))

(defun record-refused (condition)
  "The record directory or file would not take a write: the machine refused."
  (fail 'run-error
        "cannot write the record at ~a (~a). Make its directory writable, or run with --no-record."
        *record-path* condition))

#-win32
(defun flock (file-descriptor operation)
  (sb-alien:alien-funcall
   (sb-alien:extern-alien "flock" (function sb-alien:int sb-alien:int sb-alien:int))
   file-descriptor operation))

#-win32
(defun hold-with-flock (path function)
  (with-open-file (lock path :direction :output :if-exists :append
                             :if-does-not-exist :create)
    (unless (zerop (flock (sb-sys:fd-stream-fd lock) 6)) ; LOCK_EX | LOCK_NB
      (fail 'run-error
            "another shtar is changing this machine (~a is held). Wait for it, or run with --no-record."
            path))
    (funcall function)))               ; closing the file releases the lock

;; No flock on Windows: the file existing is the lock, so a crash can leave it
;; behind, and the message says what to do about that.
#+win32
(defun hold-on-windows (path function)
  (let ((lock (open path :direction :output :if-exists nil :if-does-not-exist :create)))
    (unless lock
      (fail 'run-error
            "~a exists: another shtar is changing this machine, or one crashed. If none is running, delete it."
            path))
    (close lock)
    (unwind-protect (funcall function) (delete-file path))))
