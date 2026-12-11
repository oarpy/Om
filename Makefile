# OM — developer tasks. Run `make help` for the list.

.PHONY: help run list lint test check check-packages

help:
	@echo "make run    - start OM from the source tree"
	@echo "make list   - list discovered modules"
	@echo "make lint   - bash -n + shellcheck"
	@echo "make test   - run the bats suites"
	@echo "make check  - lint + test"
	@echo "make check-packages - verify OMI and OMS packages exist in the Arch repos (needs pacman;"
	@echo "                      scripts/check-packages.sh --online also asks archlinux.org)"

run:
	@./om

list:
	@./om list

lint:
	@scripts/lint.sh

test:
	@scripts/test.sh

check: lint test

check-packages:
	@scripts/check-packages.sh
