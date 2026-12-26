(in-package :shtar.reader)

(defun hint (condition)
  "The mistake a new author actually makes, worded where they are looking.
A verb is a function, so its arguments are evaluated -- a literal name wants a
quote, a string, or a variable that holds one."
  (typecase condition
    (unbound-variable (unbound-hint condition))
    (undefined-function (undefined-backend-hint condition))
    (t nil)))

(defun name-text (name)
  "NAME as text without assuming it is a symbol."
  (if (symbolp name) (symbol-name name) (princ-to-string name)))

(defun unbound-hint (condition)
  (let ((name (name-text (cell-error-name condition))))
    (format nil "a verb is a function, so its arguments are evaluated: quote it as '~(~a~)', write \"~(~a~)\", or pass a variable holding it."
            name name)))

(defun undefined-backend-hint (condition)
  (format nil "no backend defines ~(~a~). A backend is one file in the backend directory, holding a DEFBACKEND form."
          (cell-error-name condition)))
