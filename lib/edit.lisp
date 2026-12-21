;;;; edit -- change the file from the shell, then sync: the file stays the truth.
;;;;
;;;;   (include "edit")
;;;;   shtar add apt ripgrep     appends (apt "ripgrep") to the config, and syncs
;;;;   shtar drop apt ripgrep    deletes that exact line, and syncs, which removes it

(defun edit-line (backend args) (format nil "(~(~a~)~{ ~s~})" backend args))

(defun edit-lines ()
  (with-open-file (in (config-path)) (loop for l = (read-line in nil) while l collect l)))

(defun edit-write (lines)
  (let ((temporary (format nil "~a.tmp" (config-path))))
    (with-open-file (out temporary :direction :output :if-exists :supersede)
      (format out "~{~a~%~}" lines))
    (rename-file temporary (config-path))))

(defun edit-sync (statements)
  (let ((results (sync-all statements)))
    (print-results results)
    (summary-line results)))

(defun add (backend &rest args)
  (cond ((null (config-path)) "add needs a config file, not standard input")
        ((member (edit-line backend args) (edit-lines) :test #'string=)
         (format nil "~a is already in ~a" (edit-line backend args) (config-path)))
        (t (edit-write (append (edit-lines) (list (edit-line backend args))))
           (apply (find-symbol (string-upcase backend) :shtar-user) args)
           (edit-sync (statements)))))

(defun drop (backend &rest args)
  (if (null (config-path))
      "drop needs a config file, not standard input"
      (drop-from-file backend args)))

(defun drop-from-file (backend args)
  "Delete the line for BACKEND ARGS and sync: the thing goes in the same run."
  (let* ((lines (edit-lines))
         (kept (remove-if (lambda (l) (drop-match-p l backend args)) lines)))
    (if (= (length kept) (length lines))
        (drop-missing backend args)
        (progn (edit-write kept) (edit-sync (drop-statements backend args))))))

(defun drop-match-p (line backend args)
  "Does LINE declare BACKEND ARGS, written as typed, expanded, or folded to ~?"
  (let ((text (string-trim " " line))
        (forms (list args
                     (mapcar #'arg-string args)
                     (mapcar #'home-fold args))))
    (member text (mapcar (lambda (form) (edit-line backend form)) forms)
            :test #'string=)))

(defun home-fold (arg)
  "ARG with this machine's home prefix folded back to ~, so a line written
that way is the same line as the expanded one."
  (let ((text (arg-string arg))
        (base (concatenate 'string (home) "/")))
    (cond ((string= text (home)) "~")
          ((and (>= (length text) (length base))
                (string= text base :end1 (length base) :end2 (length base)))
           (concatenate 'string "~/" (subseq text (length base))))
          (t text))))

(defun drop-missing (backend args)
  (format nil "no line ~a in ~a (drop matches the line exactly)"
          (edit-line backend args) (config-path)))

(defun drop-statements (backend args)
  "STATEMENTS without the ones BACKEND ARGS names, comparing expanded args."
  (let ((wanted (mapcar #'arg-string args)))
    (remove-if (lambda (s)
                 (and (string-equal (statement-backend s) backend)
                      (equal (mapcar #'arg-string (statement-args s)) wanted)))
               (statements))))
