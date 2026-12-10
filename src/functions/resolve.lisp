(in-package :shtar.functions)

(defun resolve-function (designator what &optional backend)
  "DESIGNATOR as a callable, or a config error naming WHAT and BACKEND.
A symbol is looked up now, so it follows its current definition."
  (cond
    ((null designator) nil)
    ((functionp designator) designator)
    ((and (symbolp designator) (fboundp designator)) (symbol-function designator))
    ((lambda-form-p designator) (compile nil designator))
    (t (fail 'config-error
             "~@[backend ~s: ~]~(~a~) names ~s, and the config defines no such function"
             backend what designator))))
