;;;; cli.lisp -- arguments, paths, and the four verbs you actually type.

(in-package :shtar.cli)

(defparameter *usage*
  "shtar -- the file says what shall be, the backends say how.

usage: shtar [VERB] [options]

verbs
  check              probe every statement; change nothing. exit 1 if unsatisfied
  sync               probe, then apply what is missing. --prune also removes
  emit FORMAT        print what a sync would run: sh (default), sexp, json,
                     or any format a config defines with DEFRENDERER
  adopt BACKEND      print statements for what BACKEND already provides
  backends           list the backends it found
  forget BACKEND ARG...  drop it from the record without removing it: deleting
                     its line afterwards leaves it installed
  claim BACKEND ARG...   the reverse: record it as shtar's, so deleting its
                     line removes it
  ANY OTHER WORD     a function your config defines, called with the remaining
                     arguments as strings; a string it returns is printed.
                     That is also how you get another report format: write
                     (defun check-json () ...) over (check-all).

options
  --config PATH      config file (default <dir>/config.lisp); a single dash reads stdin
  --dir PATH         the shtar directory (default $SHTAR_DIR, then
                     $XDG_CONFIG_HOME/shtar, then ~/.config/shtar)
  --backend-dir PATH backends directory, or several separated by a colon
                     (default <dir>/backends); later ones shadow earlier
  --lib-dir PATH     where (include \"name\") looks after the including file's
                     own directory (default <dir>/lib); colon separated too
  --prune            sync only: remove everything a :list backend has and the file
                     does not declare -- including what shtar never installed
  --record PATH      where shtar remembers what it installed (default
                     $XDG_STATE_HOME/shtar/record.sexp, then ~/.local/state/...)
  --no-record        remember nothing: deleting a line stops managing it, and
                     never removes it
  --help, --version

A backend may also name functions from your config for the decisions the tool
would otherwise make for you: :when, :retry, :on-failure. Events (:statement-ok,
:statement-changed, :statement-failed, :sync-finished) are announced to whatever
your config attached with ADD-HOOK.

A backend file is four commands in one place:

  (defbackend apt
    :check  \"dpkg -s {}\"                  ; exit 0 means already satisfied
    :apply  \"sudo apt-get install -y {}\"  ; make it so
    :revert \"sudo apt-get remove -y {}\"   ; make it not so
    :list   \"dpkg-query -f '\\${binary:Package}\\n' -W\")

or a Lisp function instead of commands at all:

  (defbackend note :lisp (lambda (action args) ...))   ; :check :apply :revert :list

or, the same thing as one command that is given the action word:

  (defbackend apt :run \"apt-dispatch\")   ; apt-dispatch check ripgrep, etc.
")

(defun environment (name) (sb-ext:posix-getenv name))

(defun arguments ()
  "The command line, minus the interpreter's own words. Works both for the
saved image (argv = shtar check ...) and the script wrapper (sbcl run.lisp ...)."
  (loop for argument in (rest sb-ext:*posix-argv*)
        unless (or (string= argument "--")
                   (string= argument "--end-runtime-options")
                   (search "run.lisp" argument))
          collect argument))

(defun parse (argv)
  (let ((verb nil) (options '()) (positional '()))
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
                 ((string= argument "--lib-dir")
                  (setf (getf options :lib-dir) (value argument)))
                 ((string= argument "--prune") (setf (getf options :prune) t))
                 ((string= argument "--record")
                  (setf (getf options :record) (value argument)))
                 ((string= argument "--no-record") (setf (getf options :no-record) t))
                 ((string= argument "--help") (setf verb :help))
                 ((string= argument "--version") (setf verb :version))
                 ((and (not verb) (not (search "--" argument)))
                  (setf verb (intern (string-upcase argument) :keyword)))
                 ;; emit and adopt take a word; being explicit in the transcript
                 ;; beats accepting anything
                   ((not (search "--" argument))
                  (if verb
                      (push argument positional)
                      (setf verb (intern (string-upcase argument) :keyword))))
                 (t (fail 'config-error "unexpected argument ~s (try --help)" argument))))
      (setf (getf options :positional) (nreverse positional))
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

(defun lib-directory (options)
  (or (getf options :lib-dir)
      (format nil "~a/lib" (shtar-directory options))))

(defun config-path ()
  "The config file being run, as an absolute path; NIL for standard input."
  *record-key*)

(defun record-file (options)
  "Machine state, so never in the config directory: that one is meant for git,
and what one machine installed is not a fact about another."
  (or (getf options :record)
      (and (environment "XDG_STATE_HOME")
           (format nil "~a/shtar/record.sexp" (environment "XDG_STATE_HOME")))
      (format nil "~a/.local/state/shtar/record.sexp" (or (environment "HOME") ""))))

(defun config-identity (options)
  "The absolute path the record files this config's entries under, or NIL for
standard input -- a config with no name has nothing to come back to."
  (let ((file (config-file options)))
    (unless (string= file "-")
      (namestring (or (probe-file file) (merge-pathnames file))))))

(defun prepare (options)
  "The one place the derived paths are decided, so a backend can read them from
its own environment instead of re-deriving them."
  (setf shtar.run:*env*
        (list (format nil "SHTAR_DIR=~a" (shtar-directory options))
              (format nil "SHTAR_BACKEND_DIR=~a" (backend-directory options)))
        *record-path* (unless (getf options :no-record) (record-file options))
        *record-key* (config-identity options)
        *include-path* (mapcar #'shtar.backend::as-directory
                               (shtar.backend::split-path (lib-directory options))))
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
      (:emit (princ (emit (read-configuration options)
                          (or (first (getf options :positional)) "sh")))
             0)
      (:adopt (let ((name (or (first (getf options :positional))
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
      (t (config-command verb options)))))

(defun config-command (verb options)
  "Any word that is not a shtar verb is a function from the config file, called
with the rest of the command line as strings. The M-x of this program: if you can
write it in the config, you can run it by name, and what it returns is printed."
  (read-configuration options)
  (let* ((name (symbol-name verb))
         (symbol (find-symbol name :shtar-user)))
    (cond
      ((and symbol (fboundp symbol) (not (member symbol '(nil))))
       (let ((result (apply (symbol-function symbol) (getf options :positional))))
         (when (stringp result) (princ result) (terpri))
         0))
      (t (format *error-output*
                 "shtar: ~(~a~) is not a shtar verb, and the config defines no function by that name. Try --help.~%"
                 name)
         2))))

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

;;; The last of the config vocabulary: the pieces that live in modules loaded
;;; after render, imported once everything exists.
(eval-when (:load-toplevel :execute)
  (let ((package (find-package :shtar-user)))
    (dolist (symbol (list 'shtar.engine:check-all 'shtar.engine:sync-all
                          'shtar.engine:prune 'shtar.engine:plan 'config-path
                          'shtar.report:print-results 'shtar.report:summary-line
                          'shtar.engine:result-state 'shtar.engine:result-detail
                          'shtar.run:items
                          'shtar.backend:find-backend 'shtar.backend:backend-names))
      (import symbol package))))
