;;;; Completion, generated from the same tables the parser uses.

(in-package :shtar.cli)

(defun run-completion (options)
  "Print a completion script for bash or zsh."
  (let ((shell (string-downcase (or (first (getf options :positional)) "bash"))))
    (cond ((string= shell "bash") (princ (bash-completion)))
          ((string= shell "zsh") (princ (zsh-completion)))
          (t (fail 'config-error "completion takes bash or zsh, not ~s" shell))))
  0)

(defun option-words ()
  (append (mapcar #'car *value-options*) (mapcar #'car *flag-options*)))

(defun completion-words () (append (verb-words) (option-words)))

(defun bash-completion ()
  (format nil "_shtar() {~%    local words=\"~{~a~^ ~}\"~%    COMPREPLY=($(compgen -W \"$words\" -- \"${COMP_WORDS[COMP_CWORD]}\"))~%}~%complete -F _shtar shtar~%"
          (completion-words)))

(defun zsh-completion ()
  (format nil "#compdef shtar~%~%_shtar() {~%    _arguments '1:verb:(~{~a~^ ~})' '*:file:_files'~%}~%compdef _shtar shtar~%"
          (verb-words)))
