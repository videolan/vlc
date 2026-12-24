# fast_float

FAST_FLOAT_VERSION := 8.2.2
FAST_FLOAT_URL := $(GITHUB)/fastfloat/fast_float/archive/refs/tags/v$(FAST_FLOAT_VERSION).tar.gz

$(TARBALLS)/fast_float-$(FAST_FLOAT_VERSION).tar.gz:
	$(call download_pkg,$(FAST_FLOAT_URL),fast_float)

.sum-fast_float: fast_float-$(FAST_FLOAT_VERSION).tar.gz

fast_float: fast_float-$(FAST_FLOAT_VERSION).tar.gz .sum-fast_float
	$(UNPACK)
	$(MOVE)

# Headers only
.fast_float: fast_float
	mkdir -p "$(PREFIX)/include"
	cp -R $</include/fast_float "$(PREFIX)/include/"
	touch $@
