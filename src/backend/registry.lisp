(in-package :shtar.backend)

(defvar *backends* (make-hash-table :test 'equal))

(defvar *backend-origin* (make-hash-table :test 'equal)
  "Backend name -> the file that defined it, so a shadow can be told from a
mistake: a second definition in the *same* file is an error, one further along
the search path replaces what it shadows.")

(defvar *backend-dir* nil
  "The search path LOAD-BACKENDS read, kept for messages.")
