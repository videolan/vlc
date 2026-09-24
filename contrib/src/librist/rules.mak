# librist

LIBRIST_VERSION := v0.2.20
LIBRIST_URL := $(VIDEOLAN_GIT)/rist/librist/-/archive/$(LIBRIST_VERSION)/librist-$(LIBRIST_VERSION).tar.gz

ifdef BUILD_NETWORK
PKGS += librist
endif

DEPS_librist =
ifdef HAVE_WIN32
DEPS_librist += winpthreads $(DEPS_winpthreads)
endif

ifeq ($(call need_pkg,"librist >= 0.2"),)
PKGS_FOUND += librist
endif

LIBRIST_CONF = -Dbuilt_tools=false -Dtest=false
ifdef HAVE_WIN32
LIBRIST_CONF += -Dhave_mingw_pthreads=true
endif

# Prefer nettle+gmp+gnutls over the bundled mbedtls when the license
# allows it. gnutls (nettle/gmp) can't be used with the LGPLv2 license.
ifdef GPL
LIBRIST_USE_GNUTLS = 1
else
ifdef GNUV3
LIBRIST_USE_GNUTLS = 1
endif
endif

ifeq ($(LIBRIST_USE_GNUTLS),1)
DEPS_librist += gnutls $(DEPS_gnutls)
LIBRIST_CONF += -Duse_nettle=true -Duse_mbedtls=false
endif

ifdef HAVE_WIN32
ifndef HAVE_WINSTORE
# librist doesn't support XP but we can compile the module to run on Vista+
LIBRIST_CONF += -Dc_args="$(CFLAGS) -D_WIN32_WINNT=0x0600"
endif
endif

$(TARBALLS)/librist-$(LIBRIST_VERSION).tar.gz:
	$(call download_pkg,$(LIBRIST_URL),librist)

.sum-librist: librist-$(LIBRIST_VERSION).tar.gz

librist: librist-$(LIBRIST_VERSION).tar.gz .sum-librist
	$(UNPACK)
	$(APPLY) $(SRC)/librist/0001-crypto-use-bcrypt-on-Windows-to-generate-random-numb.patch
	$(MOVE)

.librist: librist crossfile.meson
	$(MESONCLEAN)
	$(MESON) $(LIBRIST_CONF)
	+$(MESONBUILD)
	touch $@
