(in-package :shtar.cli)

(defun environment (name)
  (sb-ext:posix-getenv name))

(defun arguments ()
  "The command line, minus the interpreter's own words. Works both for the
saved image (argv = shtar check ...) and the script wrapper (sbcl run.lisp ...)."
  (loop for argument in (rest sb-ext:*posix-argv*)
        unless (interpreter-word-p argument)
          collect argument))

(defun interpreter-word-p (argument)
  "Words that belong to the interpreter rather than to shtar."
  (or (string= argument "--")
      (string= argument "--end-runtime-options")
      (search "run.lisp" argument)))
