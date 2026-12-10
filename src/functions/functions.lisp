;;;; A function-valued key can be written three ways, and all three are one
;;;; thing: a symbol (resolved late, so redefining it in the config still works),
;;;; a function object, or an inline (lambda ...) form in the same file. The
;;;; config is code, so there is no reason to make the author leave it to define
;;;; one.

(in-package :shtar.functions)

(defun lambda-form-p (designator)
  "Is DESIGNATOR an inline (lambda ...) form from the config file?"
  (and (consp designator)
       (symbolp (car designator))
       (string-equal (symbol-name (car designator)) "LAMBDA")))

(defun normalize-function (designator)
  "An inline lambda becomes a function now; anything else is resolved when it is
called, so a symbol stays late-bound and redefining it takes effect."
  (if (lambda-form-p designator) (compile nil designator) designator))

(defun resolve-function (designator what &optional backend)
  "DESIGNATOR as a callable, or a config error naming WHAT and BACKEND."
  (cond
    ((or (null designator) (functionp designator)) designator)
    ((and (symbolp designator) (fboundp designator)) (symbol-function designator))
    ((lambda-form-p designator) (compile nil designator))
    (t (fail 'config-error
             "~@[backend ~s: ~]~(~a~) names ~s, and the config defines no such function"
             backend what designator))))
