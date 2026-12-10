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
  (let* ((line (edit-line backend args))
         (kept (remove line (edit-lines) :test #'string= :key (lambda (l) (string-trim " " l)))))
    (cond ((null (config-path)) "drop needs a config file, not standard input")
          ((= (length kept) (length (edit-lines)))
           (format nil "no line ~a in ~a (drop matches the line exactly)" line (config-path)))
          (t (edit-write kept)
             (edit-sync (remove-if (lambda (s) (and (string-equal (statement-backend s) backend)
                                                    (equal (mapcar #'arg-string (statement-args s)) args)))
                                   (statements)))))))
