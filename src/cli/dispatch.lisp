(in-package :shtar.cli)

(defun dispatch (arguments)
  "Read the command line, prepare the paths, and run the verb."
  (multiple-value-bind (word options) (parse arguments)
    (prepare options)
    (let ((verb (and word (find-verb word))))
      (cond (verb (check-invocation verb options)
                  (funcall (verb-function verb) options))
            (word (config-command word options))
            (t (print-usage options))))))

(defun print-version (&optional options)
  "Print the version, and nothing else: what a script asks before it trusts."
  (declare (ignore options))
  (format t "shtar ~a~%" (version))
  0)
