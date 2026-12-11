UTF8PROC_VERSION := 2.12.0
UTF8PROC_URL := $(GITHUB)/JuliaStrings/utf8proc/releases/download/v$(UTF8PROC_VERSION)/utf8proc-$(UTF8PROC_VERSION).tar.gz

ifeq ($(call need_pkg,"libutf8proc >= 2.3.0"),)
PKGS_FOUND += utf8proc
endif

$(TARBALLS)/utf8proc-$(UTF8PROC_VERSION).tar.gz:
	$(call download_pkg,$(UTF8PROC_URL),utf8proc)

.sum-utf8proc: utf8proc-$(UTF8PROC_VERSION).tar.gz

utf8proc: utf8proc-$(UTF8PROC_VERSION).tar.gz .sum-utf8proc
	$(UNPACK)
	$(APPLY) $(SRC)/utf8proc/0001-cmake-fix-pkg-config-definitions.patch
	$(MOVE)

.utf8proc: utf8proc toolchain.cmake
	$(CMAKECLEAN)
	$(HOSTVARS_CMAKE) $(CMAKE)
	+$(CMAKEBUILD)
	$(CMAKEINSTALL)
	touch $@
