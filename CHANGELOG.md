# Changelog

## Unreleased — audit fixes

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

## Unreleased — the thirteen open issues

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

## 0.3.0 — 2026-12-11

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
