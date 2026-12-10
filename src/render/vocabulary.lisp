;;;; Short names, no package prefixes in a config file.

(in-package :shtar.render)

(defun statement-backend (statement) (stmt-backend statement))
(defun statement-args (statement) (stmt-args statement))
(defun statement-inverted (statement) (stmt-inverted statement))
(defun statement-site (statement) (stmt-site statement))
(defun statement-action (statement) (if (stmt-inverted statement) :revert :apply))
(defun statement-check (statement) (statement-command statement :check))

(defun statement-command (statement &optional (action :apply))
  "The command a statement means for ACTION (:check, :apply, :revert)."
  (command-for (find-backend (stmt-backend statement)) action (stmt-args statement)))
