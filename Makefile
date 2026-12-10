SBCL ?= sbcl
SBFLAGS = --noinform --non-interactive --disable-debugger

.PHONY: all test unit e2e shape budget image clean

all: test

test: unit e2e shape budget

# One concept per file, and a definition short enough to read at a glance.
shape:
	$(SBCL) $(SBFLAGS) --load test/shape-test.lisp

# The core stays small: a feature that does not fit is a module in lib/.
budget:
	@n=$$(find src -name '*.lisp' -exec cat {} + | wc -l); echo "src/: $$n lines (budget 2600)"; [ $$n -le 2600 ]

unit:
	$(SBCL) $(SBFLAGS) --load test/template-test.lisp

e2e:
	sh test/run.sh

# A saved image starts without compiling anything: same program, no ASDF.
# SBCL parses a few words of its own before MAIN runs (--help, --version,
# --core), so the image is invoked with --end-runtime-options:
#     ./shtar-core --end-runtime-options check
image:
	$(SBCL) $(SBFLAGS) --load run-image.lisp
	@echo "built ./shtar-core -- run it as: ./shtar-core --end-runtime-options VERB"

clean:
	rm -f shtar-core
