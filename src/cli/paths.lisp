(in-package :shtar.cli)
(defun shtar-directory (options)
  (or (getf options :dir)
      (environment-nonempty "SHTAR_DIR")
      (environment-path "XDG_CONFIG_HOME" "/shtar")
      (format nil "~a/.config/shtar" (or (home-directory) ""))))
(defun literal-namestring (string)
  "STRING, a file name as the user typed it, spelled as a Lisp namestring in which
* ? and [ are ordinary characters and not a wildcard."
  (namestring (sb-ext:parse-native-namestring string)))
(defun config-file (options)
  (literal-namestring
   (or (getf options :config)
       (format nil "~a/config.lisp" (shtar-directory options)))))
(defun backend-directory (options)
  "The search path: the backends shipped with this shtar, then yours.
Later directories win in LOAD-BACKENDS, so a user backend shadows a shipped one."
  (or (getf options :backend-dir)
      (search-path (format nil "~a/backends" (shtar-directory options))
                   (shipped "backends"))))
(defun search-path (own shipped)
  "OWN and SHIPPED as one search path, joined with the platform's separator.
The shipped directory comes first because later directories win in LOAD-BACKENDS,
so OWN shadows whatever SHIPPED defines with the same name."
  (if shipped (join-path (list shipped own)) own))
(defun shipped (kind)
  "KIND ('backends' or 'lib') from the installed share directory, when it exists.
$SHTAR_SHIPPED names that directory outright, which a checkout and a test use."
  (let ((root (shipped-root)))
    (when root
      (let ((path (ignore-errors (probe-file (merge-pathnames (format nil "~a/" kind) root)))))
        (and path (string-right-trim "/" (namestring path)))))))
(defun shipped-root ()
  (let ((directory (or (environment-nonempty "SHTAR_SHIPPED") (installed-root))))
    (and directory (ignore-errors (probe-file directory)) (as-directory directory))))
(defun installed-root ()
  "PREFIX/share/shtar, from the binary's own directory: bin/shtar -> ../share/shtar."
  (let ((binary (binary-path)))
    (when binary
      (merge-pathnames "../share/shtar/"
                       (make-pathname :defaults (pathname binary)
                                      :name nil :type nil :version nil)))))
(defun binary-path ()
  (or (probe-file "/proc/self/exe") (first sb-ext:*posix-argv*)))
(defun lib-directory (options)
  "Where (include \"name\") looks after the file's own directory: shipped, then yours."
  (or (getf options :lib-dir)
      (search-path (format nil "~a/lib" (shtar-directory options)) (shipped "lib"))))
(defun record-file (options)
  "Machine state, so never in the config directory: that one is meant for git,
and what one machine installed is not a fact about another."
  (or (getf options :record)
      (environment-path "XDG_STATE_HOME" "/shtar/record.sexp")
      (format nil "~a/.local/state/shtar/record.sexp"
              (or (home-directory) ""))))
(defun absolute-pathname (thing)
  (merge-pathnames (shtar.text:home-expand (princ-to-string thing))))
(defun absolute-directory (thing)
  (let* ((path (as-directory (absolute-pathname thing)))
         (name (string-right-trim "/" (namestring path))))
    (if (zerop (length name)) "/" name)))
(defun resolved-config-path (file)
  (let* ((full (absolute-pathname file))
         (parent (make-pathname :defaults full :name nil :type nil :version nil)))
    (if (ignore-errors (probe-file parent))
        (merge-pathnames (file-namestring full) (truename parent))
        full)))
(defun config-identity (options)
  "The absolute path the record files this config's entries under, or NIL for
standard input -- a config with no name has nothing to come back to."
  (let ((file (config-file options)))
    (unless (string= file "-")
      (namestring (or (ignore-errors (probe-file file)) (resolved-config-path file))))))
(defun prepare (options)
  "Decide every derived path once, for the backends and for this run."
  (setf shtar.run:*env* (backend-environment options)
        *record-path* (unless (getf options :no-record) (record-file options))
        *record-key* (config-identity options)
        *include-path* (mapcar #'as-directory
                               (split-path (lib-directory options))))
  (values))
(defun backend-environment (options)
  (list (format nil "SHTAR_DIR=~a" (absolute-directory (shtar-directory options)))))
