SBCL ?= sbcl
SBFLAGS = --noinform --non-interactive --disable-debugger
PREFIX ?= /usr/local
SHAREDIR = $(DESTDIR)$(PREFIX)/share/shtar

.PHONY: all test unit e2e fences mutants shape contract doc doc-check budget image install demo clean

all: test

test: unit e2e fences shape contract doc-check budget

# The core stays small: a feature that does not fit is a module in lib/.
budget:
	@n=$$(find src -name '*.lisp' -exec cat {} + | wc -l); echo "src/: $$n lines (budget 3400)"; [ $$n -le 3400 ]

# One concept per file, and a definition short enough to read at a glance.
shape:
	$(SBCL) $(SBFLAGS) --load test/shape-test.lisp

unit:
	$(SBCL) $(SBFLAGS) --load test/template-test.lisp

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

# The parts of the project that promise each other something: version, verbs,
# options, backends, modules, the example, and the manual naming all of it.
contract:
	$(SBCL) $(SBFLAGS) --load test/contract-test.lisp

# The manual's verb list is generated from the table; doc-check fails when stale.
doc:
	$(SBCL) $(SBFLAGS) --load doc/build.lisp

doc-check:
	$(SBCL) $(SBFLAGS) --load test/reference-test.lisp

# A saved image starts without compiling anything: same program, no ASDF.
# SBCL parses a few words of its own before MAIN runs (--help, --version,
# --core), so the image is invoked with --end-runtime-options:
#     ./shtar-core --end-runtime-options check
image:
	$(SBCL) $(SBFLAGS) --load run-image.lisp
	@echo "built ./shtar-core -- run it as: ./shtar-core --end-runtime-options VERB"

# The image is what gets installed: 30 ms, not 1.2 s of compiling at startup.
# `shtar' is three lines of sh around it, because SBCL reads --version and
# --help itself before the image's toplevel ever runs.
install: image
	install -d $(DESTDIR)$(PREFIX)/bin $(DESTDIR)$(PREFIX)/libexec $(SHAREDIR)/backends $(SHAREDIR)/lib
	install -m 755 shtar-core $(DESTDIR)$(PREFIX)/libexec/shtar-core
	printf '#!/bin/sh\nexec %s/libexec/shtar-core --end-runtime-options "$$@"\n' '$(PREFIX)' > $(DESTDIR)$(PREFIX)/bin/shtar
	chmod 755 $(DESTDIR)$(PREFIX)/bin/shtar
	install -m 644 backends/*.lisp backends/pipe.sh $(SHAREDIR)/backends/
	install -m 644 lib/*.lisp $(SHAREDIR)/lib/
	@echo "installed $(PREFIX)/bin/shtar -- it reads backends from $(PREFIX)/share/shtar"

# The tour, from a checkout. A throwaway HOME and state directory, so the demo
# touches nothing of yours; demo/config.lisp only ever writes under $HOME.
demo: image
	@HOME=$$(mktemp -d) XDG_STATE_HOME=$$(mktemp -d) SHTAR_SHIPPED=$(CURDIR) \
	  SHTAR_DEMO_DIR=$(CURDIR)/demo SHTAR=$(CURDIR)/shtar-core sh demo/run.sh

clean:
	rm -f shtar-core
	rm -rf dist
