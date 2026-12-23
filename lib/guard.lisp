;;;; guard -- built into shtar: a sync that would remove more than
;;;; *guard-limit* things (10 by default), or anything in *protected*, stops
;;;; before it changes anything. SHTAR_GUARD=off lets one run through.
;;;;
;;;; This file stays so (include "guard") in an older config keeps working.
