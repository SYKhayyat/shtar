;;;; Where the record lives, and which generation of it is being read.

(in-package :shtar.record)

(defvar *record-path* nil
  "The record file, or NIL when this run keeps no record (--no-record, or a
config read from standard input, which has no identity to file entries under).")

(defvar *record-key* nil
  "Which config the entries belong to: its absolute path. One machine, several
configs, and syncing one must never revert what another installed.")

(defvar *generations* 5
  "How many earlier records are kept beside the record, as record.sexp.1 (the
newest) to .5. A rollback is a function over them; the tool only keeps them.")

(defun recording-p ()
  (and *record-path* *record-key* t))

(defun generation-path (number)
  (if (zerop number)
      *record-path*
      (format nil "~a.~d" (namestring *record-path*) number)))

(defun record-generations ()
  "The earlier records that exist, as the numbers RECORD-ENTRIES takes."
  (when (recording-p)
    (loop for number from 1 to *generations*
          when (probe-file (generation-path number)) collect number)))
