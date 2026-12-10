;;;; github -- a repository, checked out. (github REPO DESTINATION)
;;;; Nothing here knows about GitHub: it is git, and the name is the user's.

(defbackend github
  :check  "test -d '{2}'"
  :apply  "git clone --depth 1 '{1}' '{2}'"
  :revert "rm -rf '{2}'")
