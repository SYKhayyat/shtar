;;;; npm -- global node packages. (npm "typescript")
(defbackend npm
  :check  "npm ls -g --depth=0 -- {1} >/dev/null 2>&1"
  :apply  "npm install -g -- {1}"
  :revert "npm uninstall -g -- {1}"
  :list   "out=$(npm ls -g --depth=0 --parseable 2>/dev/null); code=$?; [ -n \"$out\" ] || exit \"$code\"; printf '%s\\n' \"$out\" | tail -n +2 | sed 's|.*[/\\]node_modules[/\\]||; s|\\\\|/|g'"
  :list-complete t
  :lock   "npm ls -g --depth=0 --json -- {1} | sed -n 's/.*\"version\": \"\\(.*\\)\".*/\\1/p' | head -1")
