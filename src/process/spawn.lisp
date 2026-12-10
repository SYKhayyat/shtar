(in-package :shtar.process)

(defun spawn (command out stderr &key wait)
  "Start COMMAND. stdout goes to OUT, stderr to STDERR, where NIL discards: the
difference between a manager's items and its warnings."
  (sb-ext:run-program *shell* (list "-c" (format nil "{ ~a ; }" command))
                      :output out :error stderr :wait wait
                      :search #+win32 t #-win32 nil
                      :environment (environment)))
