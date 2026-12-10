(in-package :shtar.backend)

(defmacro defbackend (name &body keys)
  "Declare a backend. The shape of the whole tool: a name, and what to run.

  (defbackend apt :check \"dpkg -s {1}\" :apply \"sudo apt-get install -y {1}\")
  (defbackend apt :run \"apt-dispatch\")

Every value is taken literally, not evaluated: a backend is data, and `:after
(first)' must mean the backend called FIRST even when FIRST is also a Lisp
function. Use ~ or a variable in the *config*, not here."
  `(register ',name
             ,@(loop for (key value) on keys by #'cddr
                     append (list key
                                  ;; :lisp is the one key that is evaluated, so a
                                  ;; lambda can be written inline. Everything else
                                  ;; is data -- (:after (first)) must mean backend
                                  ;; FIRST, not CL's FIRST.
                                  (if (eq key :lisp) value `',value)))))
