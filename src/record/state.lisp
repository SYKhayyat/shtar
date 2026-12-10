(in-package :shtar.record)

(defvar *record-path* nil
  "The record file, or NIL when this run keeps no record (--no-record, or a
config read from standard input, which has no identity to file entries under).")

(defvar *record-key* nil
  "Which config the entries belong to: its absolute path. One machine, several
configs, and syncing one must never revert what another installed.")

(defun recording-p ()
  (and *record-path* *record-key* t))
