# Changelog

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
