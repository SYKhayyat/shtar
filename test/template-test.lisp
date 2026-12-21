;;;; template-test.lisp -- the pure parts, tested without a machine.

(require :asdf)

(let ((here (make-pathname :defaults *load-truename* :name nil :type nil :version nil)))
  (asdf:load-asd (merge-pathnames "../shtar.asd" here)))

(asdf:load-system :shtar)

(in-package :shtar.text)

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
(is "shell braces are left alone" "dpkg-query -f '${binary:Package}' -W 'ripgrep'"
    (expand "dpkg-query -f '${binary:Package}' -W {1}" '("ripgrep")))
(is "a shell default beside a placeholder" "echo ${V:-1.0} 'x'" (expand "echo ${V:-1.0} {1}" '("x")))

;;; {} and {*}: every argument, in order, each one shell word.
(is "all arguments" "a 'x' 'y' b" (expand "a {} b" '("x" "y")))
(is "star is the same as empty braces" "'x' 'y'" (expand "{*}" '("x" "y")))
(is "no arguments expands to nothing" "[]" (expand "[{}]" '()))
(is "an argument with a space is one word" "'a b'" (expand "{}" '("a b")))
(is "an argument with a quote cannot break out" "'a'\\''b'" (expand "{}" '("a'b")))
(is "an argument with a newline is one word" "'a
b'" (expand "{}" '("a
b")))
(is "an empty argument is an empty word" "''" (expand "{}" '("")))

;;; {N}: one argument, 1-based.
(is "positional" "'x'-'y'" (expand "{1}-{2}" '("x" "y")))
(is "positional repeats" "'x' 'x'" (expand "{1} {1}" '("x" "y")))

;;; The raw forms are the text itself, for a template that needs it.
(is "raw all arguments" "x y" (expand "{raw}" '("x" "y")))
(is "raw star is the same" "x y" (expand "{raw*}" '("x" "y")))
(is "raw positional" "x-y" (expand "{raw1}-{raw2}" '("x" "y")))
(is "raw keeps a quote loose" "a'b" (expand "{raw1}" '("a'b")))
(is "raw past the end is an error"
    "error"
    (handler-case (progn (expand "{raw3}" '("a")) "no")
      (shtar.conditions:config-error () "error")))

;;; Argument kinds.
(is "a string is quoted" "'ripgrep'" (expand "{}" '("ripgrep")))
(is "a symbol loses its case" "'ripgrep'" (expand "{}" '(ripgrep)))
(is "a number prints" "'42'" (expand "{}" '(42)))
(is "a leading tilde is the home directory"
    (concatenate 'string "'" (home) "/-x'")
    (expand "{}" '("~/-x")))
(is "a bare tilde is the home directory" (concatenate 'string "'" (home) "'")
    (expand "{}" '("~")))
(is "a tilde in the middle is left alone" "'a~/b'" (expand "{}" '("a~/b")))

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

;;; ---- The population, not examples: every template the backends ship ---------
;;;
;;; The checks above are the author's imagination. These read the tree: each
;;; template in backends/*.lisp is expanded with exactly the arguments its own
;;; placeholders ask for, and with one fewer on purpose. A template that names
;;; {3} while its siblings name {1} -- a copy-paste in a backend -- is red here,
;;; before anyone runs a config against it.

;;; Captured while loading: *load-truename* is only meaningful during the load,
;;; so a function that reads it later would look in the wrong directory.
(defparameter *here*
  (make-pathname :defaults *load-truename* :name nil :type nil :version nil))

(defun backend-template-files ()
  (sort (directory (merge-pathnames "../backends/*.lisp" *here*))
        #'string< :key #'namestring))

(defun brace-numbers (text)
  "Every {N} in TEXT, as numbers. {} and {*} and ${X} are not counted.
A raw form ({raw1}) asks for the same argument."
  (let ((keys '()) (i 0))
    (loop
      (let ((open (position #\{ text :start i)))
        (when (null open) (return (nreverse keys)))
        (let ((close (position #\} text :start (1+ open))))
          (when (null close) (return (nreverse keys)))
          (let* ((key (subseq text (1+ open) close))
                 (key (if (and (>= (length key) 4)
                               (string= key "raw" :end1 3 :end2 3))
                          (subseq key 3)
                          key)))
            (when (and (plusp (length key)) (every #'digit-char-p key))
              (push (parse-integer key) keys)))
          (setf i (1+ close)))))))

(defun templates-in (file)
  "The template strings in one backend file, as (KEY . TEXT)."
  (let ((out '()))
    (with-open-file (in file :external-format :utf-8)
      (loop for line = (read-line in nil nil)
            while line
            do (let ((trimmed (string-left-trim '(#\Space #\Tab) line)))
                 (unless (or (zerop (length trimmed)) (char= (char trimmed 0) #\;))
                   (let ((open (position #\" line)))
                     (when open
                       (let ((key (string-trim " ()" (subseq line 0 open)))
                             (close (position #\" line :from-end t)))
                         (when (and (plusp (length key))
                                    (char= (char key 0) #\:)
                                    close (> close open))
                           (push (cons (subseq key 1) (subseq line (1+ open) close))
                                 out)))))))))
    (nreverse out)))

(let ((templates '()))
  (dolist (file (backend-template-files))
    (dolist (pair (templates-in file))
      (push (list (pathname-name file) (car pair) (cdr pair)) templates)))
  (setf templates (nreverse templates))
  (incf *checks*)
  (if (plusp (length templates))
      (format t "ok   the backends ship ~a template~:p to check~%" (length templates))
      (progn (incf *failures*) (format t "FAIL no templates found under backends/~%")))
  (dolist (entry templates)
    (destructuring-bind (backend key template) entry
      (let* ((arity (reduce #'max (brace-numbers template) :initial-value 0))
             (args (loop for n from 1 to arity collect (format nil "a~a" n)))
             (expanded (handler-case (expand template args)
                         (condition (c) (format nil "<error: ~a>" c)))))
        (is (format nil "~a :~a expands with its own ~a argument~:p and no placeholder left"
                    backend key arity)
            t
            (and (not (char= (char expanded 0) #\<))
                 (null (brace-numbers expanded))))
        (when (>= arity 2)
          (is-error (format nil "~a :~a refuses ~a argument~:p, naming the placeholder"
                            backend key (1- arity))
                    (lambda () (expand template (butlast args)))))))))

(format t "~%~a checks, ~a failure~:p~%" *checks* *failures*)
(sb-ext:exit :code (if (zerop *failures*) 0 1))
