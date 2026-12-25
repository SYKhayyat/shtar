(in-package :shtar.run)

(defun command-for (backend action args)
  "The shell command for BACKEND doing ACTION with ARGS, or NIL if the backend
cannot do that action.

Two ways to write a backend, one meaning: the :check/:apply/:revert/:list keys
are templates the tool fills in, and :run is a command that receives the action
word. Sugar and dispenser, same contract."
  (or (template-command backend action args)
      (dispatch-command backend action args)))

(defun backend-env (backend)
  "SHTAR_BACKEND_DIR for BACKEND, pointing at the file that defined it."
  (let ((dir (backend-origin-directory (backend-name backend))))
    (when dir (list (format nil "SHTAR_BACKEND_DIR=~a" dir)))))

(defun backend-sh (backend command &key stdout-only)
  "Run a command belonging to BACKEND, with its own SHTAR_BACKEND_DIR."
  (let ((*env* (append *env* (backend-env backend))))
    (run-sh command :stdout-only stdout-only)))

(defun template-command (backend action args)
  "The ACTION template for BACKEND, filled in, or NIL when there is none."
  (let ((template (action-template backend action)))
    (when (and template (string/= template ""))
      (expand template args))))

(defun action-template (backend action)
  (case action
    (:check (backend-check backend))
    (:apply (backend-apply backend))
    (:revert (backend-revert backend))
    (:list (backend-list backend))
    (:covers (backend-covers backend))
    (:lock (and (stringp (backend-lock backend)) (backend-lock backend)))))

(defun dispatch-command (backend action args)
  "The :run command, given the action word instead of a template."
  (when (and (backend-run backend)
             (or (not (eq action :lock)) (eq (backend-lock backend) t)))
    (let ((word (string-downcase (symbol-name action))))
      (if args
          (format nil "~a ~a ~a" (backend-run backend) word
                  (join-args (mapcar (lambda (arg) (sh-quote (arg-string arg))) args)))
          (format nil "~a ~a" (backend-run backend) word)))))
