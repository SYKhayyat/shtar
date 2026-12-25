;;;; The events, who hears them, and how they are told.

(in-package :shtar.hook)

(defvar *hooks* (make-hash-table :test 'equal))

(defun hook-key (name)
  (string-downcase (string name)))

(defun add-hook (name function)
  "Attach FUNCTION (a symbol, or a function) to the event NAME.
Adding the same name again replaces rather than accumulates, so evaluating a
config file twice does not run your hook twice."
  (let ((key (hook-key name))
        (normalized (normalize-function function)))
    (setf (gethash key *hooks*)
          (cons normalized (remove normalized (gethash key *hooks*) :test #'equal)))
    key))

(defun remove-hook (name function)
  "Detach FUNCTION from the event NAME. Returns NAME."
  (let ((key (hook-key name))
        (normalized (normalize-function function)))
    (setf (gethash key *hooks*)
          (remove normalized (gethash key *hooks*) :test #'equal))
    key))

(defun hooks (name)
  (gethash (hook-key name) *hooks*))

(defun hook-names ()
  (sort (loop for key being the hash-keys of *hooks* collect key) #'string<))

(defun call-hook (designator arguments)
  (apply (if (functionp designator) designator (symbol-function designator))
         arguments))

(defun run-hooks (name &rest arguments)
  "Tell everyone on NAME, ignoring what they say and any mistake they make."
  (dolist (designator (reverse (hooks name)))
    (handler-case (call-hook designator arguments)
      (sb-sys:interactive-interrupt (condition) (error condition))
      (serious-condition (condition)
        (format *error-output* "shtar: hook ~a, on ~a, failed: ~a~%"
                designator (hook-key name) condition))))
  (values))

(defun ask-hooks (name &rest arguments)
  "The first string any function on NAME returns, or NIL: the string is why to
stop. One that errors stops it too -- a guard that cannot decide must not wave
a removal through."
  (dolist (designator (reverse (hooks name)))
    (let ((answer (handler-case (call-hook designator arguments)
                    (error (condition)
                      (format nil "~a failed: ~a" designator condition)))))
      (when (stringp answer) (return answer)))))
