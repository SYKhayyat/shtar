(in-package :shtar.cli)

(defun shtar-directory (options)
  (or (getf options :dir)
      (environment "SHTAR_DIR")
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

(defun record-file (options)
  "Machine state, so never in the config directory: that one is meant for git,
and what one machine installed is not a fact about another."
  (or (getf options :record)
      (and (environment "XDG_STATE_HOME")
           (format nil "~a/shtar/record.sexp" (environment "XDG_STATE_HOME")))
      (format nil "~a/.local/state/shtar/record.sexp"
              (or (environment "HOME") ""))))

(defun config-identity (options)
  "The absolute path the record files this config's entries under, or NIL for
standard input -- a config with no name has nothing to come back to."
  (let ((file (config-file options)))
    (unless (string= file "-")
      (namestring (or (probe-file file) (merge-pathnames file))))))

(defun prepare (options)
  "The one place the derived paths are decided, so a backend reads them from its
own environment instead of re-deriving them."
  (setf shtar.run:*env*
        (list (format nil "SHTAR_DIR=~a" (shtar-directory options))
              (format nil "SHTAR_BACKEND_DIR=~a" (backend-directory options)))
        *record-path* (unless (getf options :no-record) (record-file options))
        *record-key* (config-identity options)
        *include-path* (mapcar #'as-directory
                               (split-path (lib-directory options))))
  (values))
