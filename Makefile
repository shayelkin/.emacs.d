EMACS ?= emacs
BATCH := $(EMACS) -Q --batch
SUITES := $(sort $(wildcard user-lisp/test/*-tests.el))

.PHONY: all lint test smoke

all: lint test smoke

lint:
	$(BATCH) -l user-lisp/test/test-helper.el -l user-lisp/test/lint.el

# One Emacs per suite: `my-mode-line' changes global state when loaded.
test:
	@failed=; for suite in $(SUITES); do \
	  echo "== $$suite"; \
	  $(BATCH) -l user-lisp/test/test-helper.el -l $$suite -f ert-run-tests-batch-and-exit || failed="$$failed $$suite"; \
	done; \
	test -z "$$failed" || { echo "failed suites:$$failed"; exit 1; }

# SKIP_TIMING=1 only checks that init.el loads without errors.
smoke:
	EMACS=$(EMACS) SKIP_TIMING=$(SKIP_TIMING) test/smoke.sh
