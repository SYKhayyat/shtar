;;;; The manual's shape, and the per-verb page. The verb list is generated from
;;;; the table in verbs.lisp, so usage cannot fall behind the dispatch.
(in-package :shtar.cli)
(defparameter *usage-head*
  "shtar -- the file says what shall be, the backends say how.  README.org is the
manual; this is the shape of it.
usage: shtar [VERB] [options]
")
(defparameter *usage-tail*
  "
  ANY OTHER WORD     a function the config defines, called with the rest of the
                     command line as strings; a string it returns is printed
  --config PATH      config file (default <dir>/config.lisp); - reads stdin
  --dir PATH         $SHTAR_DIR, then $XDG_CONFIG_HOME/shtar, then ~/.config/shtar
  --backend-dir PATH backends directory, or several split on a colon (on
                     Windows a semicolon); later ones shadow earlier
                     (default <dir>/backends)
  --lib-dir PATH     where (include \"name\") looks after the file's own directory
  --                 end the options: every later word is an argument, not an option
  --prune            sync only: remove everything a :list backend has and the file
                     does not declare -- including what shtar never installed
  --record PATH      where shtar remembers what it installed ($XDG_STATE_HOME/
                     shtar/record.sexp, then ~/.local/state/...)
  --no-record        remember nothing: deleting a line stops managing it
  --all              commands only: also list the functions shtar provides
  --gone             forget only: drop record sections whose config file is gone
  --help, --version
A backend is four commands (check, apply, revert, list), or one command given the
action word (:run), or a Lisp function (:lisp); README.org has the rest.
exit: 0 fine, 1 missing or failed, 2 your file or a backend is wrong, 3 the
machine refused, 4 shtar broke, 130 interrupted.
")
(defun usage-text () (concatenate 'string *usage-head* (verb-table) *usage-tail*))
(defun verb-table ()
  (with-output-to-string (out)
    (dolist (verb *verbs*) (write-verb-line out verb))))
(defun verb-left (verb)
  (string-trim " " (format nil "~a ~a" (verb-word verb) (verb-args verb))))
(defun write-verb-line (out verb)
  (format out "  ~va~a~%" 22 (verb-left verb) (verb-summary verb)))
(defun print-usage (&optional options)
  "The whole manual, or one verb's page when it is named."
  (let ((name (first (and options (getf options :positional)))))
    (if name (verb-page name) (format t "~a" (usage-text))))
  0)
(defun verb-page (name)
  (let ((verb (find-verb (intern (string-upcase name) :keyword))))
    (unless verb
      (fail 'config-error "no verb ~a. shtar commands lists them" name))
    (format t "~a~%~a~%~%~a~%" (verb-left verb) (verb-summary verb)
            (or (documentation (verb-function verb) 'function) ""))))
