(in-package :shtar.conditions)

(defun fail (kind control &rest args)
  "Signal KIND, carrying the current site and a formatted message.
Callers say only what went wrong, never where: the site knows."
  (error kind
         :detail (apply #'format nil control args)
         :file (car *site*)
         :line (cdr *site*)))
