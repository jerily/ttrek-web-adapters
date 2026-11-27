PREFIX ?= /usr/local
TCLSH ?= tclsh9.1
DESTDIR ?=
PACKAGE_DIR = $(DESTDIR)$(PREFIX)/lib/ttrek-web-adapters0.1.4

.PHONY: all install test
all:
	@echo "Tcl package. Run make install."

install:
	install -d "$(PACKAGE_DIR)/library" "$(PACKAGE_DIR)/docs"
	install -m 644 pkgIndex.tcl "$(PACKAGE_DIR)/"
	install -m 644 library/*.tcl "$(PACKAGE_DIR)/library/"
	install -m 644 docs/*.md "$(PACKAGE_DIR)/docs/"

test:
	TCLLIBPATH="$(CURDIR) $$TCLLIBPATH" $(TCLSH) tests/adapters.test
