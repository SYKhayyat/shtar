;;;; :after, resolved into the layers that may run at once.

(in-package :shtar.backend)

(defun layers (names)
  "Order NAMES into layers by the :after declarations.
Each layer can run at once; layers run in order. A cycle is an error naming the
backends in it, because a silent arbitrary order is worse than a refusal."
  (let ((pending (mapcar (lambda (name) (cons name (dependencies name names))) names)))
    (collect-layers names pending)))

(defun collect-layers (names pending)
  (loop with done = '() with result = '()
        for ready = (ready-names pending done)
        do (if (null ready)
               (return (finished-layers names done result))
               (progn (push ready result)
                      (setf done (append done ready))))))

(defun finished-layers (names done result)
  "The layers so far, or an error when some backend never became ready."
  (unless (= (length done) (length names))
    (fail 'backend-error "backend ordering is circular: ~{~a~^, ~}"
          (set-difference names done :test #'string-equal)))
  (nreverse result))

(defun dependencies (name names)
  "The NAMES that NAME says must finish first."
  (remove-if-not (lambda (dependency) (member dependency names :test #'string-equal))
                 (backend-after (find-backend name))))

(defun ready-names (pending done)
  "Names not yet done whose dependencies all are."
  (loop for (name . dependencies) in pending
        unless (member name done :test #'string-equal)
          when (every (lambda (dependency) (member dependency done :test #'string-equal))
                      dependencies)
            collect name))
