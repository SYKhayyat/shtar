(in-package :shtar.backend)

(defun find-backend (name)
  (or (gethash (string-downcase (string name)) *backends*)
      (fail 'backend-error
            "no backend named ~s. Looked in ~a; backends there: ~{~a~^, ~}"
            name (or *backend-dir* "<no backend directory>")
            (if (zerop (hash-table-count *backends*))
                '("none")
                (backend-names)))))

(defun backend-names ()
  (sort (loop for key being the hash-keys of *backends* collect key) #'string<))
