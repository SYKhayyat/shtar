;;;; Which backends the config uses have their program here: a note, never a refusal.

(in-package :shtar.cli)

(defun program-rows ()
  "The backends this file uses whose program is not here: a note, not a problem.
A config travels, and arriving where its manager does not exist is what travelling
means. A backend the file never mentions is not reported -- every machine lacks
most managers, and saying so is noise."
  (loop for name in (used-backends)
        for program = (probe-program name)
        when (and program (shtar.presence:missing program))
          collect (program-row name program)))

(defun program-row (name program)
  (row (format nil "  ~a" name)
       (format nil "~a is not on PATH, so its lines will skip" program)
       :note))

(defun used-backends ()
  (remove-duplicates (mapcar #'stmt-backend (statements)) :test #'string=))

(defun probe-program (name)
  "The program a backend's own command starts with, read from the template.
No argument is filled in: the first word is the program whatever the rest is."
  (handler-case
      (let* ((backend (find-backend name))
             (template (or (backend-run backend) (backend-check backend))))
        (and template (shtar.presence:program-of template)))
    (error () nil)))
