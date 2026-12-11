EMACS ?= emacs
ROOT := $(CURDIR)
BATCH := $(EMACS) -Q --batch --init-directory=$(ROOT)
SUITES := $(sort $(wildcard test/*-tests.el))

.PHONY: all lint test smoke

all: lint test

lint:
	$(BATCH) -l test/test-helper.el -l test/lint.el

# One Emacs per suite: `my-mode-line' changes global state when loaded.
test:
	@set -e; for suite in $(SUITES); do \
	  echo "== $$suite"; \
	  $(BATCH) -l test/test-helper.el -l $$suite -f ert-run-tests-batch-and-exit; \
	done

# SKIP_TIMING=1 only checks that init.el loads without errors.
smoke:
	EMACS=$(EMACS) SKIP_TIMING=$(SKIP_TIMING) test/smoke.sh
