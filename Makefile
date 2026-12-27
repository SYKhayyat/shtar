SBCL ?= sbcl
SBFLAGS = --noinform --non-interactive --disable-debugger
PREFIX ?= /usr/local
SHAREDIR = $(DESTDIR)$(PREFIX)/share/shtar

.PHONY: all test unit e2e fences mutants shape contract doc doc-check budget image install demo clean \
        backends hostile quoting usage roundtrip modules fuzz fuzz-long installed harness-mutation vm-test

all: test

# The gates own nothing shared but the saved image, so they run at once.
# scripts/parallel.sh prints each gate's log whole when it finishes and fails
# the run when any gate failed.
TEST_TARGETS = e2e installed fences harness-mutation hostile backends quoting \
               modules usage roundtrip fuzz unit contract doc-check shape budget

test: image
	sh scripts/parallel.sh $(TEST_TARGETS)

# The core stays small: a feature that does not fit is a module in lib/.
# The ceiling is 4500 so the reader, guard and emit hardening can keep their
# readable layout -- blank lines between definitions are not up for cutting.
# It is a ratchet, not a target.
budget:
	@n=$$(find src -name '*.lisp' -exec cat {} + | wc -l); echo "src/: $$n lines (budget 4500)"; [ $$n -le 4500 ]

# One concept per file, and a definition short enough to read at a glance.
shape:
	$(SBCL) $(SBFLAGS) --load test/shape-test.lisp

# The SBCL gates below compile the same system and, in `make test', they run
# at once (scripts/parallel.sh). ASDF locks nothing while it writes a fasl, so
# each gets a throwaway cache of its own: the way test/run.sh already does.
unit:
	@c=$$(mktemp -d); trap 'rm -rf "$$c"' EXIT; \
	XDG_CACHE_HOME=$$c $(SBCL) $(SBFLAGS) --load test/template-test.lisp

e2e:
	sh test/run.sh

# The same question of every kind the tool ships, and the compiled script as a
# second client. `sh test/run.sh <fence>` runs one of them alone.
fences:
	sh test/fences.sh

# One mutant per fence, each naming the red line it must produce. A fence nobody
# has broken on purpose may be measuring nothing; this breaks them all on a copy
# of the tree, so the real one is never edited.
mutants:
	sh test/mutants.sh

backends:
	sh test/backends.sh

# The contract, kept when the input is hostile: every run ends in a documented
# exit code with no interpreter backtrace in the output.
hostile:
	sh test/hostile.sh

# Every shipped path that touches a shell, fed the hostile alphabet, under
# sh, dash and busybox ash.
quoting:
	sh test/quoting.sh

# What each verb takes: the usage/exit-code table.
usage:
	sh test/usage.sh

# emit sexp reads back to the same statements, hostile strings included.
roundtrip:
	sh test/roundtrip.sh

# The shipped modules' own promises: edit, guard and history.
modules:
	sh test/modules.sh

# Fixed-seed garbage through the reader and the record reader.
fuzz:
	sh test/fuzz.sh

# The nightly's longer pass over the same generator.
fuzz-long:
	FUZZ_ITERATIONS=300 sh test/fuzz.sh

# The installed wrapper, image and share tree -- the e2e suite against them.
installed:
	sh test/installed.sh

# The gates can fail: a shtar that does nothing must turn the e2e suite red.
harness-mutation:
	sh test/harness-mutation.sh

# A real booted NixOS machine (nix + /dev/kvm): real systemd for the service
# backend, the whole gate suite, and the release tarball through install.sh.
# Not in `test` because it builds a system closure and boots a VM.
vm-test:
	sh scripts/nixos-vm-test.sh

# The parts of the project that promise each other something: version, verbs,
# options, backends, modules, the example, and the manual naming all of it.
contract:
	@c=$$(mktemp -d); trap 'rm -rf "$$c"' EXIT; \
	XDG_CACHE_HOME=$$c $(SBCL) $(SBFLAGS) --load test/contract-test.lisp

# The manual's verb list is generated from the table; doc-check fails when stale.
doc:
	$(SBCL) $(SBFLAGS) --load doc/build.lisp

doc-check:
	@c=$$(mktemp -d); trap 'rm -rf "$$c"' EXIT; \
	XDG_CACHE_HOME=$$c $(SBCL) $(SBFLAGS) --load test/reference-test.lisp

# A saved image starts without compiling anything: same program, no ASDF.
# SBCL parses a few words of its own before MAIN runs (--help, --version,
# --core), so the image is invoked with --end-runtime-options:
#     ./shtar-core --end-runtime-options check
#
# The image is a file target, so `make test', `make install' and the fence
# suite's own image share one compile instead of paying it three times; any
# newer source rebuilds it.
image: shtar-core
	@echo "built ./shtar-core -- run it as: ./shtar-core --end-runtime-options VERB"

shtar-core: shtar.asd run-image.lisp $(wildcard src/*/*.lisp)
	$(SBCL) $(SBFLAGS) --load run-image.lisp

# The image is what gets installed: 30 ms, not 1.2 s of compiling at startup.
# `shtar' is three lines of sh around it, because SBCL reads --version and
# --help itself before the image's toplevel ever runs.
install: image
	install -d "$(DESTDIR)$(PREFIX)/bin" "$(DESTDIR)$(PREFIX)/libexec" "$(SHAREDIR)/backends" "$(SHAREDIR)/lib"
	install -m 755 shtar-core "$(DESTDIR)$(PREFIX)/libexec/shtar-core"
	printf '%s\n' \
	  '#!/bin/sh' \
	  'here=$$(CDPATH="" cd -- "$$(dirname -- "$$0")" && pwd -P)' \
	  'exec "$$here/../libexec/shtar-core" --end-runtime-options "$$@"' \
	  > "$(DESTDIR)$(PREFIX)/bin/shtar"
	chmod 755 "$(DESTDIR)$(PREFIX)/bin/shtar"
	install -m 644 backends/*.lisp backends/pipe.sh "$(SHAREDIR)/backends/"
	install -m 644 lib/*.lisp "$(SHAREDIR)/lib/"
	@for lib in lib*.dylib; do [ -f "$$lib" ] && install -m 644 "$$lib" "$(DESTDIR)$(PREFIX)/libexec/" || true; done
	@echo "installed $(PREFIX)/bin/shtar -- it reads backends from $(PREFIX)/share/shtar"

# The tour, from a checkout. A throwaway HOME and state directory, so the demo
# touches nothing of yours; demo/config.lisp only ever writes under $HOME.
demo: image
	@HOME=$$(mktemp -d) XDG_STATE_HOME=$$(mktemp -d) SHTAR_SHIPPED=$(CURDIR) \
	  SHTAR_DEMO_DIR=$(CURDIR)/demo SHTAR=$(CURDIR)/shtar-core sh demo/run.sh

clean:
	rm -f shtar-core
	rm -rf dist
