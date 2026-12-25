;;;; The table of backends, and what defines one.

(in-package :shtar.backend)

(defvar *backends* (make-hash-table :test 'equal))

(defvar *backend-origin* (make-hash-table :test 'equal)
  "Backend name -> the file that defined it, so a shadow can be told from a
mistake: a second definition in the *same* file is an error.")

(defvar *backend-dir* nil
  "The search path LOAD-BACKENDS read, kept for messages.")

(defun register (name &rest keys)
  "Add a backend and make it callable in the config file."
  (let ((key (string-downcase (string name))))
    (when (defined-in-current-file-p key)
      (fail 'backend-error "backend ~s is defined twice in one file" key))
    (store key (built-backend key name keys))
    (shtar.statement:define-verb! name)
    key))

(defun built-backend (key name keys)
  "The backend REGISTER stores, or an error when it contradicts itself."
  (let ((backend (apply #'make-backend :name key
                        :lisp (lisp-function name (getf keys :lisp))
                        (backend-settings keys))))
    (check-contract backend)
    backend))

(defun backend-settings (keys)
  "Every struct slot but the name, with the function-valued ones resolved."
  (append (loop for slot in '(:check :apply :revert :list :check-many :covers :run :after
                              :parallel :list-complete :retry :timeout)
                for value = (getf keys slot)
                when value append (list slot value))
          (loop for slot in '(:when :on-failure :lock)
                for value = (getf keys slot)
                append (list slot (if (stringp value) value
                                      (normalize-function value))))))

(defun store (key backend)
  (setf (gethash key *backends*) backend
        (gethash key *backend-origin*) (car *site*))
  key)
