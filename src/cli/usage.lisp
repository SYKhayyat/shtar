(in-package :shtar.cli)

(defparameter *usage*
  "shtar -- the file says what shall be, the backends say how.  README.org is the
manual; this is the shape of it.

usage: shtar [VERB] [options]

  check              probe every statement, change nothing; exit 1 if unsatisfied
  sync               probe, then apply what is missing; --prune also removes
  emit FORMAT        print the run: sh (default), sexp, or a config's DEFRENDERER
  adopt BACKEND      print statements for what BACKEND already provides
  backends           list the backends found
  forget|claim BACKEND ARG...  stop, or start, treating a thing as shtar's --
                     deleting the line removes it only if the record says so
  ANY OTHER WORD     a function the config defines, called with the rest of the
                     command line as strings; a string it returns is printed

  --config PATH      config file (default <dir>/config.lisp); - reads stdin
  --dir PATH         $SHTAR_DIR, then $XDG_CONFIG_HOME/shtar, then ~/.config/shtar
  --backend-dir PATH backends directory, or several split on a colon; later ones
                     shadow earlier (default <dir>/backends)
  --lib-dir PATH     where (include \"name\") looks after the file's own directory
  --prune            sync only: remove everything a :list backend has and the file
                     does not declare -- including what shtar never installed
  --record PATH      where shtar remembers what it installed ($XDG_STATE_HOME/
                     shtar/record.sexp, then ~/.local/state/...)
  --no-record        remember nothing: deleting a line stops managing it
  --help, --version

A backend is four commands (check, apply, revert, list), or one command given the
action word (:run), or a Lisp function (:lisp); README.org has the rest.

exit: 0 fine, 1 missing or failed, 2 your file or a backend is wrong, 3 the
machine refused, 4 shtar broke, 130 interrupted.
")
