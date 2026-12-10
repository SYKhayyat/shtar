;;;; What is callable: M-x, without the keys.

(in-package :shtar.cli)

(defun run-commands (options)
  "List the verbs, the backends, and the functions this config defines."
  (discover-load options)
  (princ (commands-text (first (getf options :positional)) (getf options :all)))
  0)

(defun discover-load (options)
  "Backends and the config, both best effort: a listing works on a broken config."
  (ignore-errors (load-backends (backend-directory options)))
  (handler-case (progn (clear-statements) (read-and-eval-file (config-file options)))
    (error () nil))
  (values))

(defun commands-text (pattern all)
  (with-output-to-string (out)
    (write-section out "verbs" (verb-lines pattern))
    (write-section out "backends" (backend-lines pattern))
    (write-section out "your functions" (function-lines pattern))
    (when all (write-section out "provided by shtar" (provided-lines pattern)))
    (format out "~%shtar describe NAME explains one.~%")))

(defun write-section (out title lines)
  (when lines
    (format out "~%~a~%" title)
    (dolist (line lines) (format out "  ~a~%" line))))

(defun column (left right) (format nil "~va~a" 20 left right))

(defun matches-p (pattern text)
  (or (null pattern) (search (string-downcase pattern) (string-downcase text))))

(defun verb-lines (pattern)
  (loop for verb in *verbs*
        when (matches-p pattern (verb-word verb))
          collect (column (verb-word verb) (verb-summary verb))))

(defun backend-lines (pattern)
  (let ((names (remove-if-not (lambda (name) (matches-p pattern name)) (backend-names))))
    (when names (list (format nil "~{~a~^  ~}" names)))))

(defun function-lines (pattern)
  (loop for symbol in (user-functions)
        for name = (string-downcase (symbol-name symbol))
        when (matches-p pattern name)
          collect (column name (summary-of symbol))))

(defun user-functions ()
  "The symbols your config interned itself: not what the tool provided, not backends."
  (let ((package (find-package :shtar-user)))
    (sort (loop for symbol being the symbols of package
                when (config-function-p symbol)
                  collect symbol)
          #'string< :key #'symbol-name)))

(defun config-function-p (symbol)
  (and (eq (symbol-package symbol) (find-package :shtar-user))
       (fboundp symbol)
       (not (member symbol shtar-user:*provided*))
       (not (member (string-downcase (symbol-name symbol))
                    (backend-names) :test #'string=))))

(defun provided-lines (pattern)
  (loop for symbol in (sort (copy-list shtar-user:*provided*) #'string< :key #'symbol-name)
        for name = (string-downcase (symbol-name symbol))
        when (matches-p pattern name)
          collect (column name (summary-of symbol))))

(defun summary-of (symbol)
  (let ((text (documentation symbol 'function)))
    (or (and text (shtar.text:first-line text)) "no docstring")))
