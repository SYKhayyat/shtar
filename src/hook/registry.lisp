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
