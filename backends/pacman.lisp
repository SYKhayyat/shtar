;;;; pacman -- Arch packages.
(defbackend pacman
  :check  "pacman -Qi -- {1} >/dev/null 2>&1"
  :check-many "printf '%s ' {} | xargs -n 200 pacman -Q -- 2>/dev/null | cut -d' ' -f1"
  :apply  "sudo pacman -S --needed --noconfirm -- {1}"
  :revert "sudo pacman -Rns --noconfirm -- {1}"
  :list   "pacman -Qqe"
  :lock   "pacman -Q -- {1} | cut -d' ' -f2")
