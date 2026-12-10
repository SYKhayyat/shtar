;;;; cli.lisp -- arguments, paths, and the four verbs you actually type.

(in-package :shtar.cli)

(defparameter *usage*
  "shtar -- the file says what shall be, the backends say how.

usage: shtar [VERB] [options]

verbs
  check              probe every statement; change nothing. exit 1 if unsatisfied
  sync               probe, then apply what is missing. --prune also removes
  emit sh            print the shell script a sync would run
  adopt BACKEND      print statements for what BACKEND already provides
  backends           list the backends it found

options
  --config PATH      config file (default <dir>/config.lisp)
  --dir PATH         the shtar directory (default $SHTAR_DIR, then
                     $XDG_CONFIG_HOME/shtar, then ~/.config/shtar)
  --backend-dir PATH backends directory (default <dir>/backends)
  --jobs N           cap concurrent backend threads
  --prune            sync only: remove what a :list backend has and the file does not
  --help, --version

A backend file is four commands in one place:

  (defbackend apt
    :check  \"dpkg -s {}\"                  ; exit 0 means already satisfied
    :apply  \"sudo apt-get install -y {}\"  ; make it so
    :revert \"sudo apt-get remove -y {}\"   ; make it not so
    :list   \"dpkg-query -f '\\${binary:Package}\\n' -W\")

or, the same thing as one command that is given the action word:

  (defbackend apt :run \"apt-dispatch\")   ; apt-dispatch check ripgrep, etc.
")

(defun environment (name) (sb-ext:posix-getenv name))

(defun arguments ()
  "The command line, minus the interpreter's own words. Works both for the
saved image (argv = shtar check ...) and the script wrapper (sbcl run.lisp ...)."
  (loop for argument in (rest sb-ext:*posix-argv*)
        unless (or (string= argument "--")
                   (search "run.lisp" argument))
          collect argument))

(defun job-count (text)
  (let ((n (ignore-errors (parse-integer text))))
    (unless (and n (plusp n))
      (fail 'config-error "--jobs wants a positive whole number, got ~s" text))
    n))

(defun parse (argv)
  (let ((verb nil) (options '()))
    (flet ((value (option)
             ;; POP on the closed-over ARGV. A separate function would rebind its
             ;; own parameter and leave the value to be read as a positional.
             (or (pop argv)
                 (fail 'config-error "~a needs a value (try --help)" option))))
      (loop while argv
            for argument = (pop argv)
            do (cond
                 ((string= argument "--config")
                  (setf (getf options :config) (value argument)))
                 ((string= argument "--dir")
                  (setf (getf options :dir) (value argument)))
                 ((string= argument "--backend-dir")
                  (setf (getf options :backend-dir) (value argument)))
                 ((string= argument "--jobs")
                  (setf (getf options :jobs) (job-count (value argument))))
                 ((string= argument "--prune") (setf (getf options :prune) t))
                 ((string= argument "--help") (setf verb :help))
                 ((string= argument "--version") (setf verb :version))
                 ((and (not verb) (not (search "--" argument)))
                  (setf verb (intern (string-upcase argument) :keyword)))
                 ;; emit and adopt take a word; being explicit in the transcript
                 ;; beats accepting anything
                 ((member verb '(:emit :adopt))
                  (setf (getf options :argument) argument))
                 (t (fail 'config-error "unexpected argument ~s (try --help)" argument))))
      (values verb options))))

(defun shtar-directory (options)
  (or (getf options :dir)
      (and (environment "SHTAR_DIR") (environment "SHTAR_DIR"))
      (and (environment "XDG_CONFIG_HOME")
           (format nil "~a/shtar" (environment "XDG_CONFIG_HOME")))
      (format nil "~a/.config/shtar" (or (environment "HOME") ""))))

(defun config-file (options)
  (or (getf options :config)
      (format nil "~a/config.lisp" (shtar-directory options))))

(defun backend-directory (options)
  (or (getf options :backend-dir)
      (format nil "~a/backends" (shtar-directory options))))

(defun prepare (options)
  "The one place the derived paths are decided, so a backend can read them from
its own environment instead of re-deriving them."
  (setf shtar.run:*env*
        (list (format nil "SHTAR_DIR=~a" (shtar-directory options))
              (format nil "SHTAR_BACKEND_DIR=~a" (backend-directory options)))
        shtar.engine:*jobs* (getf options :jobs))
  (values))

(defun read-configuration (options)
  "Load backends, then read the config file. Reading records statements and
runs nothing, so this is safe in every verb."
  (load-backends (backend-directory options))
  (clear-statements)
  (read-and-eval-file (config-file options))
  (statements))

(defun dispatch (argv)
  (multiple-value-bind (verb options) (parse argv)
    (prepare options)
    (case verb
      ((nil :help) (format t "~a" *usage*) 0)
      (:version (format t "shtar 0.1.0~%") 0)
      (:backends (progn (load-backends (backend-directory options))
                        (format t "~{~a~%~}" (backend-names))
                        0))
      (:emit (let ((format-word (getf options :argument)))
               (unless (or (null format-word) (string-equal format-word "sh"))
                 (fail 'config-error "emit can write sh, and only sh; not ~s" format-word))
               (princ (emit-sh (read-configuration options)))
               0))
      (:adopt (let ((name (or (getf options :argument)
                              (fail 'config-error "adopt needs a backend name"))))
                (load-backends (backend-directory options))
                (princ (adopt name))
                0))
      (:check (let ((results (check-all (read-configuration options))))
                (print-results results)
                (summary-line results)
                (if (unsatisfied results) 1 0)))
      (:sync (let ((results (sync-all (read-configuration options)
                                      :prune (getf options :prune))))
               (print-results results)
               (summary-line results)
               (if (plusp (failed-count results)) 1 0)))
      (t (format *error-output* "shtar: unknown verb ~(~a~) (try --help)~%" verb) 2))))

(defun main (argv)
  "Every failure mode gets its own exit code, so a caller can tell `your config is
wrong' from `the machine refused' from `shtar itself broke'."
  (handler-case (dispatch argv)
    (config-error (e) (format *error-output* "shtar: ~a~%" e) 2)
    (backend-error (e) (format *error-output* "shtar: ~a~%" e) 2)
    (shtar-error (e) (format *error-output* "shtar: ~a~%" e) 3)
    (error (e) (format *error-output* "shtar: internal: ~a~%" e) 4)))

(defun main-entry ()
  (sb-ext:exit :code (main (arguments))))
