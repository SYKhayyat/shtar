;;;; What this machine has, and what is missing from it. Read-only.

(in-package :shtar.cli)

(defun row (label text state) (list label text state))

(defun run-doctor (options)
  "Report the shell, the backends, the config and the record. Exit 1 on a problem."
  (let* ((rows (doctor-rows options))
         (bad (count :bad rows :key #'third)))
    (print-rows rows)
    (format t "~%~:[what a config needs is here~;~a thing~:p needs you~]~%" (plusp bad) bad)
    (if (plusp bad) 1 0)))

(defun print-rows (rows)
  (dolist (entry rows)
    (format t "~16a  ~a~%" (first entry) (second entry))))

(defun doctor-rows (options)
  (multiple-value-bind (state text) (backends-state options)
    (append (tool-rows)
            (list (row "config dir" (shtar-directory options) :ok))
            (list (config-row options))
            (record-rows)
            (list (row "backends" text state))
            (program-rows))))

(defun tool-rows ()
  (list (row "shtar" (version) :ok)
        (row "sbcl" (lisp-implementation-version) :ok)
        (shell-row)))

(defun shell-row ()
  (if (shell-here-p)
      (row "shell" shtar.process:*shell* :ok)
      (row "shell" (format nil "~a (not found)" shtar.process:*shell*) :bad)))

(defun shell-here-p () (not (shtar.presence:missing shtar.process:*shell*)))

;;; the file ----------------------------------------------------------------

(defun config-row (options)
  (multiple-value-bind (state detail) (config-state options)
    (row "config" (format nil "~a ~a" (config-file options) detail) state)))

(defun config-state (options)
  (if (not (probe-file (config-file options)))
      (values :bad "(not found: shtar init writes one)")
      (handler-case (progn (clear-statements) (read-and-eval-file (config-file options))
                           (values :ok (format nil "(~a statements)" (length (statements)))))
        (error (condition) (values :bad (bad-line condition))))))

(defun bad-line (condition)
  (format nil "(~a)" (shtar.text:first-line (princ-to-string condition))))

;;; the record --------------------------------------------------------------

(defun record-rows ()
  (if (not *record-path*)
      (list (row "record" "--no-record: nothing is remembered" :ok))
      (list (record-row *record-path*))))

(defun record-row (path)
  (let ((directory (directory-of path)))
    (cond ((not (probe-file directory))
           (row "record" (format nil "~a (will be created)" path) :ok))
          ((writable-p directory) (row "record" (format nil "~a (writable)" path) :ok))
          (t (row "record" (format nil "~a (NOT writable)" path) :bad)))))

(defun directory-of (path)
  (let ((name (pathname path)))
    (if (pathname-name name)
        (make-pathname :defaults name :name nil :type nil :version nil)
        name)))

(defun writable-p (directory)
  (let ((probe (merge-pathnames "shtar-doctor.tmp" directory)))
    (handler-case (progn (with-open-file (out probe :direction :output :if-exists :supersede)
                           (close out))
                         (delete-file probe)
                         t)
      (error () nil))))

;;; the backends ------------------------------------------------------------

(defun backends-state (options)
  (handler-case
      (progn (load-backends (backend-directory options))
             (values :ok (format nil "~a in ~a" (length (backend-names))
                                 (backend-directory options))))
    (shtar-error (condition) (values :bad (bad-line condition)))))
