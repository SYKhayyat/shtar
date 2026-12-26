;;;; forget: an entry, one dead section, or every dead section.
(in-package :shtar.cli)
(defun run-claim (options)
  "Claim a recorded entry: deleting its line will remove it."
  (princ (apply #'shtar.record:claim (getf options :positional)))
  (terpri)
  0)

(defun run-forget (options)
  "Forget one recorded entry, or drop record sections: --gone for every
section whose config file is gone, or --config PATH for that one."
  (let ((words (getf options :positional)))
    (cond ((getf options :gone) (forget-gone-only words))
          ((getf options :config) (forget-config-only words))
          (words (forget-entry words))
          (t (fail 'config-error "forget needs BACKEND ARG... or --gone or --config PATH")))))

(defun forget-gone-only (words)
  "forget --gone, which takes no backend names."
  (when words (fail 'config-error "forget --gone takes no backend: ~s" words))
  (forget-gone))

(defun forget-config-only (words)
  "forget --config PATH, which takes no backend names."
  (when words (fail 'config-error "forget --config PATH takes no backend: ~s" words))
  (forget-section))

(defun forget-entry (words)
  (princ (apply #'shtar.record:forget words))
  (terpri)
  0)
(defun forget-gone ()
  (multiple-value-bind (dropped kept) (shtar.record:forget-dead)
    (if (plusp dropped)
        (format t "forgot ~a dead section~:p (~a kept)~%" dropped kept)
        (format t "nothing recorded for a config that is gone~%"))
    0))
(defun report-section (key dropped)
  (if dropped
      (format t "forgot the section for ~a~%" key)
      (format t "nothing recorded for ~a~%" key))
  0)
(defun forget-section ()
  (let ((key *record-key*))
    (unless key (fail 'config-error "forget --config needs a config file path"))
    (when (ignore-errors (probe-file key))
      (fail 'config-error "~a still exists: its section is live" key))
    (multiple-value-bind (dropped kept) (shtar.record:forget-config key)
      (declare (ignore kept))
      (report-section key dropped))))
(defun dead-count ()
  (if (and *record-path* (probe-file *record-path*))
      (shtar.record:dead-section-count *record-path*)
      0))
(defun dead-row ()
  (handler-case (dead-row-count (dead-count))
    (error (condition) (row "dead record" (bad-line condition) :bad))))
(defun dead-row-count (count)
  (row "dead record"
       (if (zerop count)
           "no section names a config that is gone"
           (format nil "~a section~:p: the config file is not there (shtar forget --gone)" count))
       (if (zerop count) :ok :bad)))
