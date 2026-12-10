(in-package :shtar.engine)

(defun next-entries (entries results)
  "The record after a run: an entry is written when shtar made a statement true,
kept while its line is in the file, refreshed when its lock is read, dropped when
the statement is made untrue (ABSENT, deletion, --prune). A failure changes
nothing: what is not known is not forgotten."
  (let ((table (entry-table entries))
        (order (mapcar #'entry-key entries)))
    (dolist (result results)
      (setf order (apply-result table order result)))
    (loop for key in order
          for entry = (gethash key table)
          when entry collect entry)))

(defun apply-result (table order result)
  "Update TABLE for RESULT, and return ORDER, which gains a key when one is new."
  (let* ((statement (result-stmt result))
         (key (statement-key statement))
         (old (gethash key table)))
    (cond
      ((eq (result-state result) :forgotten) (remhash key table) order)
      ((and (stmt-inverted statement)
            (member (result-state result) '(:ok :changed :pruned)))
       (remhash key table) order)
      ((stmt-inverted statement) order)
      ((eq (result-state result) :changed)
       (store-entry table order key
                    (make-entry statement :owned t :lock (result-lock result))))
      ((and (member (result-state result) '(:ok :drift)) (result-lock result))
       (store-entry table order key
                    (make-entry statement :owned (getf old :owned)
                                         :lock (result-lock result))))
      (t order))))

(defun store-entry (table order key entry)
  (unless (gethash key table)
    (setf order (append order (list key))))
  (setf (gethash key table) entry)
  order)
