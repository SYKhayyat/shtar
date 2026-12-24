(in-package :shtar.record)

(defun statement-key (statement)
  "Backend and argument text: (apt 'ripgrep) and (apt \"ripgrep\") are one thing."
  (cons (stmt-backend statement) (mapcar #'arg-string (stmt-args statement))))

(defun entry-key (entry)
  (cons (getf entry :backend) (getf entry :args)))

(defun spoken-key (backend args)
  "BACKEND ARGS as typed in a shell or a config, as the key the record uses."
  (cons (string-downcase (string backend))
        (mapcar (lambda (arg) (if (stringp arg) (home-expand arg) (string-downcase (string arg))))
                args)))

(defun make-entry (statement &key owned lock)
  (append (list :backend (stmt-backend statement)
                :args (mapcar #'arg-string (stmt-args statement)))
          (when owned (list :owned t))
          (when lock (list :lock lock))))

(defun entry-statement (entry)
  "An entry as the statement that would take it back out."
  (make-stmt (getf entry :backend) (copy-list (getf entry :args)) t nil))
