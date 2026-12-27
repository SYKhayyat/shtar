# Changelog

## Unreleased

### Fixed

- README's demo tour shows the detail line sync actually prints for the first
  changed directory: `mkdir -p -- '<dir>'`, with the `--` the `dir` template
  carries (#126).
- `emit sexp` writes a backend name that needs symbol quoting as `|...|`, so a
  config-defined backend whose name holds a space, a parenthesis, a bar or a
  backslash reads back as the same verb instead of another function or
  unreadable text; `adopt` writes its statements the same way.
- `emit sh` escapes control characters in the comment naming a `:lisp` backend,
  so a newline in a backend name stays inside the comment and cannot run as a
  command.

## 0.3.0 — 2026-12-21

### Hostile-input hardening

**Security**

- Template placeholders are shell-quoted by default. `{1}`, `{}` and `{*}`
  become one shell word each, so a path with a space, a quote or a newline is
  handled correctly and cannot inject a command (#22). `{raw}`, `{raw*}` and
  `{raw1}` keep the old verbatim substitution.
  **Breaking for configs and backends that quoted placeholders themselves:**
  write `mkdir -p {1}`, not `mkdir -p '{1}'` or `"$HOME/x/{1}"`.
- `emit sh` escapes control characters in its comment lines, so a newline in
  an argument can no longer break the script or run an injected command (#23).

**Fixed**

- A command the operating system refuses to start (for example an argument
  past `ARG_MAX`) is a failed statement, not an unhandled thread backtrace (#29).
- Worker-thread failures and a signalling `:when` or `:on-failure` function are
  reported as failed statements instead of crashing shtar with a backtrace (#25).
- `defbackend` refuses an odd key list, unknown keys and keys of the wrong type
  at load, naming the backend and the key (#26).
- A config from a pipe or FIFO (`--config <(…)`, `mkfifo`) is read instead of
  being silently treated as empty (#28).
- Config and record files nested deeper than 500 parentheses are refused as
  config/record errors instead of exhausting the control stack (#30).
- `shtar repl`: end of input inside an open form drops the form and exits
  cleanly instead of printing an SBCL backtrace (#27).
- `edit` module: `drop` removes the thing in the same run when the argument was
  written with `~`, and with `--config -` it says so instead of exiting 4 (#31).
- `json-string` escapes every control character below U+0020 (#32).
- A record that is readable but not the shape shtar writes exits 3 with the
  record path, instead of exit 4 with `malformed property list` (#33).
- An unwritable record directory exits 3 with a message naming the path
  instead of a raw permission error (#34).
- The summary line counts skipped statements, so the totals add up (#35).
- Verbs refuse extra positional words and flags that belong to another verb
  instead of ignoring them (#37).
- `install.sh --prefix` and `--version` with no value say what is missing (#38).
- `sync --prune` reports a backend whose `:list` command failed (exit 1/3/4)
  instead of treating it as an empty list; a manager that is not on the machine
  is still a skip (#39).
- Any argv word containing `run.lisp` is no longer dropped: only the wrapper's
  own leading `--` is stripped (#24).
- `emit sexp`'s manual entry states that a config-defined backend is not
  carried into the output (#36).

- The Linux release binary is built on Debian 12 (glibc 2.36) instead of the
  Ubuntu runner (glibc 2.39), so the tarball starts on Debian 12 and newer;
  the install-script job builds and installs it in clean Debian containers.
- The tarballs bundle the one non-system library SBCL links, `zstd`. On macOS
  the release job patches a copy of the SBCL runtime before it saves the image
  so the core loads `@loader_path/libzstd.1.dylib`; on Linux the library is
  packed beside the core and the wrapper adds `libexec` to
  `LD_LIBRARY_PATH`; `install.sh` copies every file in `libexec/`. A macOS user
  no longer needs Homebrew zstd (previously the core named
  `/opt/homebrew/opt/zstd/lib/libzstd.1.dylib`).
- `install.sh` fails when the installed binary does not run, instead of
  printing `installed  in ...` and exiting 0 (the version substitution failed
  silently under `set -e`).

**Added**

- `test/hostile.sh`: the hostile-input contract gate — every failure stays in
  the documented exit codes with no backtrace.
- `test/quoting.sh`: the hostile-argument property gate for every shipped
  backend and for `emit sh` under `sh`, `dash` and `busybox ash`.
- `test/usage.sh`: the verb and option contract table.
- `test/roundtrip.sh`: `emit sexp` reads back to the same statements.
- `test/fuzz.sh`: fixed-seed config and record fuzz with the same invariants.
- `test/installed.sh`: the installed image and wrapper, not the checkout.
- `test/harness-mutation.sh`: the gates fail when the binary does nothing.
- CI runs the gates on Linux and macOS, in Debian, Ubuntu, Alpine, Fedora,
  Arch and openSUSE Leap containers, builds the production Docker image and
  runs its demo, runs `install.sh` for real, runs the mutation gates, and has
  a nightly extended-fuzz job.
- Real manager lifecycles in CI (`test/real-manager.sh`): apt, apk, dnf,
  pacman and zypper in their distro containers and brew on the macOS runner
  install a real `jq` through the backend with real sudo and remove it when the
  line is deleted — the same promise the fences make with stub managers.
- A Windows runtime smoke (`test/windows-smoke.sh`): version, a backend through
  Git Bash sh, sync/check, the record, orphan removal, emit sh/sexp, init, a
  `run.lisp` config path, and the refused-word contract (it found and fixed the
  drive-letter split in the backend search path).
- A nightly NixOS VM leg (`make vm-test`, `nix/vm-test.nix`): boots a real
  machine with `/dev/kvm`, drives the `service` backend against real systemd,
  runs `make test` there, and installs the release tarball through `install.sh`.
- `test/windows-smoke.sh` runs in the Windows job; the production Dockerfile is
  built and toured in CI; `release.yml`'s Linux artifact is built in Debian 12
  and the macOS artifacts use the live `macos-latest` and `macos-15-intel`
  runners.

### The audit fixes

**Fixed**

- `emit sh` resolves `SHTAR_DIR` and `SHTAR_BACKEND_DIR` to absolute paths before
  baking them into the script, so a relative `--dir` still runs elsewhere (#14).
- A `:lisp` backend whose `:list` signals is reported as a failed backend result
  during `--prune` instead of escaping as an internal exit 4 (#15).
- `check` reports a signaling `:lisp` backend as `[FAIL]` with its condition
  message, and `sync` stops before applying it, rather than calling it missing
  (#16).
- Template-only backends using `{}` or `{*}` accept any number of arguments
  instead of being capped at one (#17).
- `doctor` reports an unreadable record as a problem instead of treating it as
  zero dead sections (#18).
- `doctor` and `repl` apply the same `:after`-target and arity checks as `check`,
  including interactive REPL statements (#19).
- `forget --config` resolves a symlinked config parent directory, matching the
  key recorded when the file existed (#20).
- Config evaluation keeps stdout clean for `emit sh` and keeps user warnings on
  stderr instead of muffling them with compiler diagnostics (#21).

### The thirteen open issues

**Fixed**

- Compiler warnings from a config form no longer leak onto the answer or an
  emitted script: evaluation muffles them at the boundary (#1, #12).
- An error signalled inside a `:lisp` backend is a failed statement naming its
  site and message, exit 1, with nothing claimed in the record (#11).
- `:after` must be a list of backend names, and a name no backend answers to is
  refused instead of silently dropped (#13).
- A template-only backend refuses an argument past its arity as a config error;
  a `:run`/`:lisp` backend warns when it cannot know (#5).
- The record's sections whose config file is gone are counted by `doctor` and
  dropped only by `shtar forget --gone` or `shtar forget --config PATH` (#4).
- `sync --prune` asks every loaded listable backend, even one the file never
  mentions, and a `:parallel` backend with undeclared items gets one `[skip]`
  line instead of being skipped silently (#8, #7).
- `emit sh` bakes the backend environment into its header, so a `:run` backend
  in the emitted script works outside shtar under `sh -eu` (#9).
- An unknown word on a machine with no config names both facts and exits 2 (#2).
- `dnf`, `zypper` and `apk` backends ship alongside the managers module (#3).
- The manual's `:lisp` example uses only the config vocabulary (#10), and its
  verb block lists `shtar version` and `shtar forget` (#6).

**Added**

- `shtar forget --gone` and `shtar forget --config PATH` for record sections
  whose config file is gone.
- `dnf`, `zypper` and `apk` backends, with stub-manager coverage in the fences.

### The 0.3.0 cut

The version you can install.

**Added**

- `install.sh`: a prebuilt image from the release, no SBCL and no build step.
  Releases carry `bin/shtar`, `libexec/shtar-core` and `share/shtar` as a
  tarball per platform, with checksums.
- A container image on GHCR: `docker run --rm ghcr.io/sykhayyat/shtar` tours
  `check`, `sync`, `check` and `emit sh` against `demo/config.lisp`, with nothing
  installed. `make demo` runs the same tour from a checkout, in a throwaway
  `$HOME`.
- `LICENSE` (MIT), `doc/comparison.org` with chezmoi, home-manager, Ansible and
  NixOS, and `doc/launch.org`.

**Fixed**

- A statement's reported `file:line` was the blank line or comment before the
  form; sites now name the form itself.

## 0.2.0 — 2026-12-10

The version that makes the tool explain itself.

**Added**

- `shtar commands [PATTERN]` and `shtar describe NAME`: every verb, every backend,
  and every function the config defines, generated from one table. `--all` adds
  the functions shtar provides to a config.
- `shtar doctor`: shell, backends, config and record, with exit 1 when something a
  config needs is missing. A backend whose program is not on `PATH` is a note, not
  a failure, because configs travel.
- `shtar init [DIR]`: a config that already works — one file, a backend defined in
  it, and no dependency on this repository. It will not overwrite an existing one.
- `shtar repl`: the config language live in the terminal, with `:help`, `:check`,
  `:sync`, `:emit`, `:statements`, `:quit`. A broken form is a message, not an exit.
- `shtar completion bash|zsh`, generated from the same tables the parser uses.
- Every result line, and every line `emit sh` writes, names the `file:line` of the
  form that produced it.
- Backends and `lib/` installed under `PREFIX/share/shtar` are found automatically;
  `$SHTAR_SHIPPED` names that directory for a checkout. Your own `backends/` still
  shadows a shipped one.
- `lib/managers.lisp`: `(pkg "ripgrep")` picks the manager this machine actually
  has (apt, dnf, pacman, zypper, apk, brew), `:via` pins one line, and the package
  name can differ per manager.
- `make doc` writes `doc/reference.org` from the verb table and the docstrings;
  `make doc-check` fails when it is stale.
- `make install`, and a contract test that keeps the version, the verbs, the
  options, the backends, the modules, the example and the manual agreeing.

**Changed**

- Usage is composed from the verb table, so a verb cannot be missing from `--help`.
- A backend directory may be empty: the config itself can define backends with
  `defbackend`, and "no backends at all" is only an error once the config is read.
- `print-version` reads one constant, checked against `shtar.asd`.

**Fixed**

- `--help` exited 4 because the verb took no argument and dispatch passed it one.

## 0.1.0 — 2026-12-10

First version: statements, backends, `check`, `sync`, `emit`, `adopt`, `prune`,
the record and its generations, policies (`:when`, `:retry`, `:on-failure`,
`:timeout`), hooks, `:after` layering, parallel backends, and three modules.
