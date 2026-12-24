;;;; github -- a repository, checked out. (github REPO DESTINATION)
;;;; Nothing here knows about GitHub: it is git, and the name is the user's.

(defbackend github
  :check  "test -e {2}/.git"
  :apply  "git clone --depth 1 -- {1} {2}"
  :revert "test -e {2}/.git && rm -rf -- {2}")
