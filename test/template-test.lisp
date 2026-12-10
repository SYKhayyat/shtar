;;;; template-test.lisp -- the pure parts, tested without a machine.

(require :asdf)

(let ((here (make-pathname :defaults *load-truename* :name nil :type nil :version nil)))
  (asdf:load-asd (merge-pathnames "../shtar.asd" here)))

(asdf:load-system :shtar)

(in-package :shtar.template)

(defvar *failures* 0)
(defvar *checks* 0)

(defun is (label expected actual)
  (incf *checks*)
  (cond ((equal expected actual) (format t "ok   ~a~%" label))
        (t (incf *failures*)
           (format t "FAIL ~a~%       expected: ~s~%       actual:   ~s~%" label expected actual))))

(defun is-error (label thunk)
  (incf *checks*)
  (handler-case
      (progn (funcall thunk)
             (incf *failures*)
             (format t "FAIL ~a (expected an error, got none)~%" label))
    (shtar.conditions:config-error () (format t "ok   ~a~%" label))))

;;; ${...} is the shell's, so the shipped apt :list and a ${X:-default} work.
(is "shell braces are left alone" "dpkg-query -f '${binary:Package}' -W ripgrep"
    (expand "dpkg-query -f '${binary:Package}' -W {1}" '("ripgrep")))
(is "a shell default beside a placeholder" "echo ${V:-1.0} x" (expand "echo ${V:-1.0} {1}" '("x")))

;;; {} and {*}: every argument, in order.
(is "all arguments" "a x y b" (expand "a {} b" '("x" "y")))
(is "star is the same as empty braces" "x y" (expand "{*}" '("x" "y")))
(is "no arguments expands to nothing" "[]" (expand "[{}]" '()))

;;; {N}: one argument, 1-based.
(is "positional" "x-y" (expand "{1}-{2}" '("x" "y")))
(is "positional repeats" "x x" (expand "{1} {1}" '("x" "y")))

;;; Argument kinds.
(is "a string is verbatim" "ripgrep" (expand "{}" '("ripgrep")))
(is "a symbol loses its case" "ripgrep" (expand "{}" '(ripgrep)))
(is "a number prints" "42" (expand "{}" '(42)))
(is "a leading tilde is the home directory"
    (concatenate 'string (home) "/-x")
    (expand "{}" '("~/-x")))
(is "a bare tilde is the home directory" (home) (expand "{}" '("~")))
(is "a tilde in the middle is left alone" "a~/b" (expand "{}" '("a~/b")))

;;; Text that is not a placeholder.
(is "plain text passes through" "dpkg -s" (expand "dpkg -s" '()))
(is "an unclosed brace is literal" "a{b" (expand "a{b" '()))
(is "shell variables are not placeholders" "$HOME/x" (expand "$HOME/x" '()))

;;; Mistakes are errors with the reason, never silent.
(is-error "a position past the end" (lambda () (expand "{3}" '("a"))))
(is-error "an unknown placeholder" (lambda () (expand "{name}" '("a"))))
(is-error "a list is not an argument" (lambda () (expand "{}" '((1 2)))))

;;; Quoting: what /bin/sh reads back is what we meant.
(is "plain word" "'abc'" (sh-quote "abc"))
(is "an embedded quote" "'it'\\''s'" (sh-quote "it's"))
(is "spaces survive" "'a b'" (sh-quote "a b"))

;;; Output lines.
(is "trim, drop blanks, keep order" '("a" "b" "c") (lines " a 

 b
c
"))

(format t "~%~a checks, ~a failure~:p~%" *checks* *failures*)
(sb-ext:exit :code (if (zerop *failures*) 0 1))
