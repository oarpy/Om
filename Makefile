# OM — developer tasks. Run `make help` for the list.

.PHONY: help run list lint test check check-packages shell-check build install uninstall

help:
	@echo "make run    - start OM from the source tree"
	@echo "make list   - list discovered modules"
	@echo "make lint   - bash -n + shellcheck"
	@echo "make test   - run the bats suites"
	@echo "make check  - lint + test"
	@echo "make shell-check - build, vet and test the Oms shell backend; QML and JSON syntax (needs go)"
	@echo "make check-packages - verify OMI and OMS packages exist in the Arch repos (needs pacman;"
	@echo "                      scripts/check-packages.sh --online also asks archlinux.org)"
	@echo "make build  - build an unsigned release into dist/ (scripts/build.sh --key <file> signs it)"
	@echo "make install / make uninstall - install this tree on the system, or remove OM from it"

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

shell-check:
	@scripts/shell-check.sh

build:
	@scripts/build.sh

install:
	@./om install

uninstall:
	@./om uninstall
