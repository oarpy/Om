# OM — developer tasks. Run `make help` for the list.

.PHONY: help run list lint test check

help:
	@echo "make run    - start OM from the source tree"
	@echo "make list   - list discovered modules"
	@echo "make lint   - bash -n + shellcheck"
	@echo "make test   - run the bats suites"
	@echo "make check  - lint + test"

run:
	@./om

list:
	@./om list

lint:
	@scripts/lint.sh

test:
	@scripts/test.sh

check: lint test
