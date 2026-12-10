(in-package :shtar.backend)

(defun register (name &key check apply revert list run after parallel
                       when retry on-failure lisp timeout lock)
  "Add a backend and make it callable in the config file."
  (let ((key (string-downcase (string name))))
    (when (defined-in-current-file-p key)
      (fail 'backend-error "backend ~s is defined twice in one file" key))
    (let ((function (lisp-function name lisp)))
      (check-contract key function run check apply lock)
      (store key (built-backend :key key :function function :check check
                                :apply apply :revert revert :list list
                                :run run :after after :parallel parallel
                                :when when :retry retry :on-failure on-failure
                                :timeout timeout :lock lock))
      (shtar.statement:define-verb! name)
      key)))

(defun built-backend (&key key function check apply revert list run after
                           parallel when retry on-failure timeout lock)
  "The backend struct REGISTER stores, with the function-valued keys resolved."
  (make-backend :name key :check check :apply apply :revert revert
                :list list :run run :after after :parallel parallel
                :when (normalize-function when) :retry retry
                :on-failure (normalize-function on-failure)
                :lisp function :timeout timeout
                :lock (if (stringp lock) lock (normalize-function lock))))

(defun store (key backend)
  (setf (gethash key *backends*) backend
        (gethash key *backend-origin*) (car *site*))
  key)
