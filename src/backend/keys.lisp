;;;; What a backend key may hold. A wrong type is a config error at load, not a
;;;; worker crash the first time a statement runs.

(in-package :shtar.backend)

(defparameter *backend-keys*
  '(:check :apply :revert :list :check-many :covers :run :after :parallel
    :list-complete :retry :timeout :when :on-failure :lisp :lock)
  "Every key a DEFBACKEND form may name.")

(defun check-key-names (name keys)
  "Refuse a key no backend knows, so a typo in a backend file is not silence."
  (loop for (key value) on keys by #'cddr
        unless (member key *backend-keys*)
          do (fail 'backend-error "backend ~s has an unknown key ~s" name key))
  (check-repeated-keys name keys))

(defun check-repeated-keys (name keys)
  "Refuse a key named twice: the first value would win unseen."
  (let ((seen '()))
    (loop for (key value) on keys by #'cddr
          do (when (member key seen)
               (fail 'backend-error
                     "backend ~s names the key ~(~s~) twice" name key))
             (push key seen))))

(defun check-key-types (backend)
  "Refuse a backend whose keys hold something the engine cannot use."
  (check-key-strings backend)
  (check-key-numbers backend)
  (check-designators backend))

(defun check-key-strings (backend)
  (loop for slot in '(check apply revert list check-many covers run)
        for value = (slot-value backend slot)
        unless (or (null value) (stringp value))
          do (fail 'backend-error "backend ~s: :~(~a~) takes a command string, not ~s"
                   (backend-name backend) slot value)))

(defun check-key-numbers (backend)
  (let ((timeout (backend-timeout backend)) (retry (backend-retry backend)))
    (unless (or (null timeout) (and (realp timeout) (not (minusp timeout))))
      (fail 'backend-error "backend ~s: :timeout takes seconds, not ~s"
            (backend-name backend) timeout))
    (unless (or (null retry) (and (integerp retry) (not (minusp retry))))
      (fail 'backend-error "backend ~s: :retry takes a count, not ~s"
            (backend-name backend) retry))))

(defun check-designators (backend)
  (loop for slot in '(when on-failure lisp)
        for value = (slot-value backend slot)
        unless (valid-policy-p value)
          do (fail 'backend-error "backend ~s: :~(~a~) takes a function name or lambda, not ~s"
                   (backend-name backend) slot value))
  (unless (valid-lock-p (backend-lock backend))
    (fail 'backend-error "backend ~s: :lock takes a template, a function name, or T, not ~s"
          (backend-name backend) (backend-lock backend))))

(defun valid-policy-p (value)
  (or (null value) (functionp value) (symbolp value) (lambda-form-p value)))

(defun valid-lock-p (value)
  (or (valid-policy-p value) (stringp value)))
