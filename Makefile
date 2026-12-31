PREFIX ?= /usr/local
TCLSH ?= tclsh9.1
DESTDIR ?=
PACKAGE_DIR = $(DESTDIR)$(PREFIX)/lib/ttrek-web-adapters0.3.3

.PHONY: all install test
all:
	@echo "Tcl package. Run make install."

install:
	install -d "$(PACKAGE_DIR)/library"
	cp -R i18n releases "$(PACKAGE_DIR)/"
	install -m 644 pkgIndex.tcl LICENSE "$(PACKAGE_DIR)/"
	install -m 644 library/*.tcl "$(PACKAGE_DIR)/library/"

test:
	TCLLIBPATH="$(CURDIR) $$TCLLIBPATH" $(TCLSH) tests/adapters.test
