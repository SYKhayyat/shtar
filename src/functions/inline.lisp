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
