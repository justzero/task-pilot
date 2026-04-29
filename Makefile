# task-pilot Makefile
#
# Project ethos: zero external runtime deps (pure Markdown + YAML protocol).
# This Makefile only orchestrates pre-existing shell scripts; it does not add
# build steps or compiled artifacts.

.PHONY: test test-5c-3 help

help:
	@echo "task-pilot — available targets:"
	@echo "  make test       Run all tests under tests/"
	@echo "  make test-5c-3  Run only 5c-3 daemon-aware unit tests"

test:
	@bash tests/run-tests.sh

test-5c-3:
	@bash tests/run-tests.sh tests/skills/task-loop
