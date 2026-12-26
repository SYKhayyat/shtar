(in-package :shtar.reader)

(defvar *include-path* '()
  "Directories INCLUDE searches when the file is not beside the one including it:
--lib-dir, later ones first. Where modules live: (include \"guard\").")

(defvar *include-stack* '()
  "Files being read, innermost newest. Used for messages and cycle detection.")

(defvar *max-include-depth* 100
  "How many files INCLUDE may nest before the chain is refused as a stack risk.")
