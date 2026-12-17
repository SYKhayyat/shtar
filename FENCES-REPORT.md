# shtar -- hardening the test machinery

Deliverables: fences (automated checks over computed populations), one mutant per
fence, and GitHub issues for every defect found. No product bug was fixed.

New files: `test/fences.sh` (13 fences), `test/stub.sh` (the stub machine),
`test/mutants.sh` + `test/mutants.tsv` (the mutants). `test/run.sh` gained a
dispatch: `sh test/run.sh <fence>` runs one fence and nothing else; with no
argument it runs the end-to-end sections as before. `make test` now includes
`make fences`; `make mutants` is its own target.

## 0. What the code says, before anything was written

Read from the tree, not from the prompt.

**Statement kinds the reader accepts.** A config is Common Lisp, evaluated form by
form in the package `shtar-user` (`src/reader/read-file.lisp`). A "statement kind"
is therefore a *verb*: one function per backend name, interned by
`define-verb!` (`src/statement/verb.lisp:20`) at the moment `defbackend` runs
(`src/backend/register.lisp:12`). The reader itself accepts anything; what makes a
kind exist is a `defbackend`. The shipped population, asked of the tool
(`shtar backends`), is 14: `apt brew cargo dir file flatpak github gsettings npm
pacman pipe pipx service symlink`. `backends/pipe.lisp` is the canonical shape —
one `:run` command given the action word (`check`/`apply`/`revert`/`list`); the
other thirteen are the same contract as four templates.

**Verbs (probe/apply).** Two layers, and they are not the same word:
- the *action words* a backend must answer: `:check`, `:apply`, `:revert`,
  `:list` (`src/backend/struct.lisp:1-14`), turned into commands by
  `command-for` (`src/run/command.lisp:3`) — template or dispatcher;
- the *CLI verbs*, thirteen of them in one table (`src/cli/verbs.lisp:16`):
  `check sync emit adopt backends commands describe doctor init repl completion
  help version`. `check` probes (`src/run/probe.lisp:3` → `:satisfied` /
  `:missing` / `:unknown`), `sync` applies (`src/engine/sync.lisp:3` →
  `enact` in `src/run/enact.lisp:12`), and everything else reads.

**Backends.** One file per kind in `backends/`, loaded by `load-backends` over a
colon-separated search path where later directories win
(`src/backend/load.lisp:25`). Four keys are mandatory in practice and one is a
promise: `:check`, `:apply`, `:revert` (so `absent` works), `:list` (so `--prune`
and `adopt` work). Three of the fourteen have no `:list` (cargo, github? — cargo
and the three path kinds), which is why `prune` and `adopt` have a documented
edge.

**The compile-to-shell-script path.** `shtar emit sh` →
`src/render/builtins.lisp:9` → for each statement `guarded`
(`src/render/guarded.lisp:3`) writes the check as a guard around the action, plus
one block per orphan the record remembers. So the script is not a translation of
the file: it is a translation of *the run*, including what sync would take out.
The one thing it cannot carry is a `:lisp` backend, and it says so in a comment
rather than lying (`write-no-command`, `src/render/guarded.lisp:28`).

**What "the file says what shall be, the backends say how" is in the code.** The
file half is `src/reader/` + `src/statement/` + `src/config/`: evaluation that
only *records* (`record`, `src/statement/statement.lisp:16`). The backend half is
`src/backend/` + `src/run/` + `src/process/`: four action words, one shell command
each, one process per action, killed as a group on interrupt.

## 1. The fences

Every fence asks one question of a *computed* population. The populations:

| population | computed from | size |
|---|---|---|
| statement kinds | `shtar backends` on this tree, compared both ways with the table in `test/fences.sh` | 14 |
| manager names | `lib/managers.lisp` evaluated, not read | 6 |
| configs shipped | `find . -name config.lisp -not -path './test/*'` | 2 (`demo/`, `example/`) |
| verbs | `shtar commands` for the tool's list, the `* Verbs` block of README.org for the manual's | 13 / 12 |
| modules | `lib/*.lisp` (already fenced by `test/contract-test.lisp`; unchanged) | 5 |

The machine each fence runs on is a throwaway `$HOME` and a `PATH` whose managers
are `test/stub.sh` — so the **shipped templates** run for real (apt, brew, pacman,
npm, pipx, flatpak, cargo, gsettings, service, github) and install nothing. State
is a file per installed thing under `$HOME/.stub/`, and every invocation is one
line in `$HOME/.stub/log`: work is counted, never timed.

| fence | the promise it holds |
|---|---|
| `table` | the kinds the table names are exactly the kinds the tree ships, and each one can be probed, applied and reverted (sugar keys or `:run`) |
| `kinds-probe` | every kind, on a clean machine, probes to *missing* and exits 1 — and a group of two is answered for both |
| `kinds-apply` | every kind syncs to *changed*, and the check that follows says *ok* |
| `kinds-idempotent` | **the central claim**: a second sync changes nothing — no `[chg ]`, no `[rm  ]`, no `[FAIL]`, the same machine (checksums of every file, every symlink target, every directory), and a byte-identical record |
| `kinds-script` | **the compiled script is a second client**: shtar converges a machine, the script `emit sh` wrote converges the same machine from scratch, and the two end states are compared |
| `kinds-failure` | every kind, made to fail: reported `[FAIL]`, exit 1, nothing reported changed, nothing claimed in the record, and the statement still missing afterwards |
| `kinds-removal` | deleting the line removes exactly that thing: the run reports `[rm  ]`, declared again it is missing, the machine holds nothing shtar made — and the *script set* (install script then removal script) does the same |
| `prune` | `--prune` keeps what the file names and (see #8) prunes what it does not; a kind that cannot list makes `adopt` refuse and name itself |
| `drift` | every `:lock` kind (computed from `backends/*.lisp`): a version that moves under shtar is reported `[drift]` with both versions, not `[ ok ]`, and the next sync takes the new version |
| `chunking` | every `:check-many` kind: the template's chunk size is the one this fence documents (a second table, so a size change is a deliberate edit in two places and cannot come from the file a mutant edits), a group of one-chunk-plus-seven is asked in exactly `ceil(n/chunk)` calls, every item reaches a call and no other item does |
| `keys` | a backend's keys are declared twice — as slots in `src/backend/struct.lisp` and as rows in the manual's table — and the two must name the same set in both directions |
| `arity` | every kind, one run per argument: change an argument and what the run makes must change with it; one argument *more* than the shape is a gap row (#5) |
| `hooks` | every event the engine fires (`run-hooks`/`ask-hooks`, computed from `src/engine/`): each fires in the situation it describes, on a shipped kind |
| `lisp` | a backend that is a Lisp function instead of a command: probes, applies, converges, `:list` feeds prune, removal runs `:revert`, a refusal carries its reason, it answers on a machine with nothing on `PATH`, `emit sh` names what it cannot carry — and the manual's own `:lisp` example is extracted from README.org and run as written |
| `policies` | every key a backend can set, driven or accounted for: `:when` skips quietly, `:retry 3` = four attempts, `:on-failure :stop` leaves the rest alone with a reason, `:timeout 1` abandons a hanging check, `:after` orders two backends that otherwise begin together (both directions), `:list-complete` answers a whole group in one call, `:parallel` lets a backend's statements begin together (both directions), and a name where `:after` wants a list is a gap row (#13). `:lisp` is the `lisp` fence's; the rest is here |
| `record` | the record keeps one section per config (a sync of one never loses another's); a section for a deleted config is a gap row (#4) |
| `install` | `scripts/package.sh` builds a tarball from this tree, `install.sh` unpacks it into a prefix through its own `SHTAR_URL` file hook with no network, takes it when `SHA256SUMS` matches and refuses it when it does not (installing nothing), and the installed tool finds all its backends and checks a config |
| `untouched` | the promise that makes the tool safe: for every kind, a resource planted without being claimed must be exactly where it was after a sync of a *different* resource of the same kind, and the run must not even mention it (14 kinds × 6 checks) |
| `configs` | the whole of `demo/` and `example/`, not one favourite file: each converges, a second sync changes nothing, and `emit sexp` reads back in already satisfied |
| `demo` | the shipped tour (`demo/run.sh`) runs end to end in a throwaway HOME and leaves a converged machine |
| `grammar` | every manager the modules module offers either becomes a statement naming its backend or fails naming the manager — no silence |
| `errors` | a statement that references something absent fails with a message naming it, at `file:line`, and never with a Lisp condition trace |
| `verbs` | the manual's verb block and the tool's verb table name the same words (both directions); every verb has a page; every verb runs without breaking (no exit 3/4, no backtrace) |

Each fence builds its own saved image from the sources in the tree (`build-image`,
~5 s) and runs alone: `sh test/run.sh kinds-idempotent`. Nothing depends on an
earlier command having built a directory, and no fence reads `./shtar-core` — a
cached image is an instrument that lies as soon as someone mutates `src/`, which is
what `test/mutants.sh` does.

Totals, all green: **947 checks** in `test/fences.sh` across 23 fences, with 30
`gap` rows -- one per filed defect that is watched but not fixed (#3, #4, #5 ×14,
#6, #8 ×6, #9, #10, #11, #12, #13); **89** template unit checks (was 23), the
**272** end-to-end checks, **98** contract checks (was 70), 101 files under the
shape rule, the reference current, and `src/` at 3280 of its 3400 lines. `make mutants` reports **27 killed, 0 survived**.

## 1a. The four seed test files, fed from the population

The prompt's step 2 says the existing test files are the seed, not the population.
Each now reads its subject out of the tree:

| file | was | now |
|---|---|---|
| `test/template-test.lisp` | 23 hand-written examples of `expand`/`sh-quote` | **89 checks**: the 23 stay, and every template string in `backends/*.lisp` (66 of them, found by scanning the files) is expanded with exactly the arguments its own placeholders ask for, and with one fewer on purpose -- a `{3}` where its siblings say `{1}` is red before any config runs against it |
| `test/contract-test.lisp` | 70 promises, with one example config and the backend list | **98 checks**: statements are now *generated* for every backend the tree ships (arity taken from that backend's own templates), written to a file, read back by the real reader, and required to record exactly one statement of that kind with that many arguments |
| `test/reference-test.lisp` | whole-file comparison of `doc/reference.org` against the generated text | unchanged -- it was already a population (the whole reference against the whole file) |
| `test/shape-test.lisp` | every file under `src/`, every definition in it | unchanged -- the population was already computed by `directory "**/*.lisp"` |

## 2. Mutants: one per fence, each naming its red line

`make mutants` copies the tree to a temp directory (the real one is never edited),
applies one literal edit, runs the one fence that must notice, and requires the
exact line. A mutation that no longer applies is reported as BROKEN, not skipped.

| fence | mutant | red line it produced |
|---|---|---|
| table | `backends/dir.lisp`: `(defbackend dir` → `dirx` | the table and the tree name the same kinds |
| kinds-probe | `src/run/probe.lisp`: satisfied regardless of the answer | `: check on a clean machine exits 1` |
| kinds-apply | `src/run/command.lisp`: `:apply` template dropped | `: the check that follows exits 0` |
| kinds-idempotent | `src/run/probe.lisp`: probe always `:missing` | `: and changes nothing` |
| kinds-script | `src/render/guarded.lisp`: the script writes the *check* command | `: the script leaves the machine where shtar left it` |
| kinds-failure | `src/run/enact.lisp`: `(if done` → `(if (or done t)` | `: a failing apply exits 1` |
| kinds-removal | `src/engine/recorder.lisp`: `:changed` never recorded | `: and removes what it installed` |
| prune | `src/engine/prune.lisp`: declared items become candidates too | `: and keeps what the file names` |
| drift | `src/engine/locks.lisp`: drift is never noticed | `: and the run calls it drift` |
| chunking | `backends/apt.lisp`: the batch is handed `{1}` instead of `{}` | `apt: every item reached a call, and no other item did` |
| chunking | `backends/apt.lisp`: the chunk size drops from 200 to 20 | `apt: the template's chunk size is the one this fence documents` |
| keys | `README.org`: a key's row is renamed | `:list-complete: the tool takes it and the manual names it` |
| hooks | `src/engine/apply.lisp`: the `:statement-ok` notice is not fired | `:statement-ok: fires on a shipped kind` |
| arity | `src/text/expand.lisp`: every placeholder resolves to argument 1 | `file: argument 2 is used` |
| lisp | `src/run/perform.lisp`: a Lisp backend's answer is always true | `:lisp: a clean machine reports it missing` |
| policies | `src/engine/apply.lisp`: `:retry` is ignored | `:retry: :retry 3 means four attempts` |
| policies | `src/backend/layers.lisp`: `:after` resolves to nothing | `:after (yes): the log says who began first` |
| policies | `src/engine/phases.lisp`: `:parallel` is ignored | `:parallel: both statements start before either ends` |
| install | `install.sh`: a wrong checksum is accepted | `and refuses a tarball that does not match` |
| record | `src/record/entries.lisp`: saving one config drops the others | `the record holds one section per config` |
| install | `install.sh`: the share tree is not copied | `and the installed tool finds all` |
| untouched | `src/engine/sync.lisp`: a sync prunes when it was not asked to | `: the planted resource is exactly where it was` |
| configs | `src/render/builtins.lisp`: `emit sexp` loses `(absent ...)` | `: and they read back in, already satisfied` |
| demo | `src/cli/paths.lisp`: a checkout stops finding its own `backends/` | the shipped tour runs end to end |
| grammar | `lib/managers.lisp`: no check that the manager is a backend | `: (pkg ...) has no dnf backend, and says so` |
| errors | `src/reader/form.lisp`: the error loses its hint | is reported, and the message names it |
| verbs | `src/cli/verbs.lisp`: `doctor` removed from the table | the manual's 'doctor' is a verb the tool has |

27 mutants, 27 killed. Every one is an edit the compiler survives (a mutant that
fails to build would be reported BROKEN, and none did).

## 3. Defects filed

| # | what | where |
|---|---|---|
| 1 | an undefined verb prints eight lines of SBCL compiler warning before the answer | `src/reader/form.lisp:52` |
| 2 | `shtar <unknown word>` with no config reports the missing config, not the word | `src/cli/user-commands.lisp:4` |
| 3 | three of the six managers (`dnf`, `zypper`, `apk`) have no backend | `lib/managers.lisp:12-14` |
| 4 | the record never forgets a config whose file is gone (78 sections here, 32 dead) | `src/record/entries.lisp:16` |
| 5 | a backend argument no placeholder uses is silently ignored | `src/text/expand.lisp` |
| 6 | README's verb block omits `shtar version` | `README.org:367` |
| 7 | `sync --prune` silently skips a `:parallel` backend | `src/engine/prune.lisp:24` |
| 8 | `sync --prune` removes nothing when the config names no statement of that backend | `src/engine/prune.lisp:19` |

## 4. The grid -- statement kinds x what is promised

`ok` = fenced and the mutant died. `gap` = fenced, and the fence prints the gap
with the issue that would close it (a `gap` row is not a pass: it is counted
nowhere and it names a defect).

| kind | probes | applies | idempotent | failure reported | in the compiled script | removed when the line goes | pruned | drift | chunked | argument used | surplus |
|------|--------|---------|------------|------------------|------------------------|-----------------------------|--------|-------|---------|---------------|---------|
| apt | ok | ok | ok | ok | ok | ok | ok / gap #8 | **drift** | **chunked** | ok | gap #5 |
| brew | ok | ok | ok | ok | ok | ok | ok / gap #8 | **drift** | **chunked** | ok | gap #5 |
| cargo | ok | ok | ok | ok | ok | ok | n/a (no `:list`) | n/a | n/a | ok | gap #5 |
| dir | ok | ok | ok | ok | ok | ok | n/a | n/a | n/a | ok | gap #5 |
| file | ok | ok | ok | ok | ok | ok | n/a | n/a | n/a | ok | gap #5 |
| flatpak | ok | ok | ok | ok | ok | ok | ok / gap #8 | n/a | n/a | ok | gap #5 |
| github | ok | ok | ok | ok | ok | ok | n/a | n/a | n/a | ok | gap #5 |
| gsettings | ok | ok | ok | ok | ok | ok | n/a | n/a | n/a | ok | gap #5 |
| npm | ok | ok | ok | ok | ok | ok | ok / gap #8 | **drift** | n/a | ok | gap #5 |
| pacman | ok | ok | ok | ok | ok | ok | ok / gap #8 | **drift** | **chunked** | ok | gap #5 |
| pipe | ok | ok | ok | ok | **gap #9** | ok | ok / gap #8 | n/a | n/a | ok | gap #5 |
| pipx | ok | ok | ok | ok | ok | ok | ok / gap #8 | n/a | n/a | ok | gap #5 |
| service | ok | ok | ok | ok | ok | ok | n/a | n/a | n/a | ok | gap #5 |
| symlink | ok | ok | ok | ok | ok | ok | n/a | n/a | n/a | ok | gap #5 |

Everything else:

| population | promise | verdict |
|---|---|---|
| the shipped configs (`demo/`, `example/`) | converge, idempotent, `emit sexp` round-trips | ok |
| the managers module | every manager name is a backend or a loud error | ok / gap #3 (3 of 6) |
| error messages | name the absent thing, at `file:line`, no trace | ok / gap #1 |
| verbs | manual and table agree, every verb runs | ok / gap #6 (`version`) |
| the tour | `demo/run.sh` converges a machine | ok |

## 5. What is not watched -- and why each one is not

The first draft of this section listed nine gaps; every one of them has since been
watched by a fence, except the ones below. Two of those were closed by the thing
this repository makes easy: a **backend written by the fence itself**. No shipped
backend sets `:when`, `:retry`, `:on-failure`, `:timeout`, `:after`, `:parallel` or
`:list-complete`, so the population for those keys is "a backend a config
declares" -- `defbackend` in the config, driven against the stub machine. `:lisp`
is the same idea and got its own fence.

| gap | why, or what it would take |
|---|---|
| #4, #5, #8, #9, #10, #11, #12, #13 | watched *now*, as `gap` rows that name the issue instead of passing: the suite stays green while each defect stays visible and counted. Promoting a row to `bad` is the last step of its fix |
| Windows (`#+win32` in `src/process/`) | not reachable from here and not from CI: `.github/workflows/ci.yml:21-37` builds the image on windows-latest and prints `--version`, never `make test`. `nix shell nixpkgs#wine` would test wine's `sh`, not Windows' |
| the Dockerfile | watchable on this machine without docker -- `nix shell nixpkgs#podman -c podman --version` answers 5.8.8 and `podman info` answers `crun` -- but no `make test` target pulls a base image, and none should begin doing so silently |
| the one wall-clock bound in the suite | the `:after` and `:parallel` lanes give up after 200 polls of 0.1 s (ten seconds) when their partner never starts. The bound is structural -- a lane that only gives up when its partner starts would wait for ever in the serial case, because the partner cannot start until the lane is done -- and every assertion reads the log's content, never the time. The first version used three seconds, which a loaded machine could reach; ten is slack, and the serial cases pay for it |
| the emitted script under `set -o pipefail` | `sh -eu` is portable and is what the fence runs; `-o pipefail` is not POSIX, so a third flag would have to be bash-only and labelled as such |
| `:after` naming a backend that does not exist | a typo is dropped by `(member dependency names)` and the order silently changes. Filed as part of #13; a fence there needs the fix first, since today the run says nothing to observe |
