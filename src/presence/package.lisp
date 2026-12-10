;;;; Is this command about to fail because its program is not on this machine at
;;;; all?
;;;;
;;;; A config travels: the same file is read on a laptop with apt and a desktop
;;;; without it, and `(apt "ripgrep")' on the desktop is not a machine that failed
;;;; to converge -- it is a line with nothing to do here. One question separates
;;;; them, asked only of a command that has already failed: is its program on
;;;; PATH? That is about *this machine*, so it needs no knowledge of what apt is.

(in-package :cl-user)

(defpackage :shtar.presence
  (:use :cl :shtar.conditions)
  (:import-from :shtar.text #:sh-quote)
  (:import-from :shtar.process #:run-sh)
  (:export #:missing #:program-of))
