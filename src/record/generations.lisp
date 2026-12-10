(in-package :shtar.record)

(defvar *generations* 5
  "How many earlier records are kept beside the record, as record.sexp.1 (the
newest) to .5. A rollback is a function over them; the tool only keeps them.")

(defun generation-path (number)
  (if (zerop number)
      *record-path*
      (format nil "~a.~d" (namestring *record-path*) number)))

(defun record-generations ()
  "The earlier records that exist, as the numbers RECORD-ENTRIES takes."
  (when (recording-p)
    (loop for number from 1 to *generations*
          when (probe-file (generation-path number)) collect number)))
