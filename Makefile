SBCL ?= sbcl
SBFLAGS = --noinform --non-interactive --disable-debugger

.PHONY: all test unit e2e image clean

all: test

test: unit e2e

unit:
	$(SBCL) $(SBFLAGS) --load test/template-test.lisp

e2e:
	sh test/run.sh

# A saved image starts without compiling anything: same program, no ASDF.
image:
	$(SBCL) $(SBFLAGS) --load run-image.lisp

clean:
	rm -f shtar-core
