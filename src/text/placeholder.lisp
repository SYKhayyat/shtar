(in-package :shtar.text)

(defun placeholder-value (key args)
  "The text {KEY} stands for."
  (cond
    ((or (string= key "") (string= key "*")) (join-args args))
    ((every #'digit-char-p key) (positional-value key args))
    (t (fail 'config-error "unknown placeholder {~a} (use {} {*} or {1}..{n})" key))))

(defun positional-value (key args)
  "The KEY-th argument, counting from one."
  (let ((number (parse-integer key)))
    (unless (<= 1 number (length args))
      (fail 'config-error "placeholder {~a} but only ~a argument~:p: ~a"
            key (length args) (join-args args)))
    (nth (1- number) args)))
