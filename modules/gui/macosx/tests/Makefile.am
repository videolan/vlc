if ENABLE_MACOSX_UI

if ENABLE_MACOSX_XCTESTS

macosx_gui_xctest_frameworks_dir = $(shell $(XCRUN) --sdk macosx --show-sdk-platform-path)/Developer/Library/Frameworks
macosx_gui_xctest_bundles = VLCMacOSXTests.xctest

check_PROGRAMS += VLCMacOSXTests VLCLibraryFixtureSQL
TESTS += $(macosx_gui_xctest_bundles)

VLCMacOSXTests_SOURCES = \
	gui/macosx/tests/VLCAppKitMockingTestCase.m \
	gui/macosx/tests/VLCLibraryArtworkViewTest.m \
	gui/macosx/tests/VLCLibraryArtistTracksDataSourceTest.m \
	gui/macosx/tests/VLCLibraryNavigationStackTest.m \
	gui/macosx/tests/VLCLibraryContainerCollectionViewDelegateTest.m \
	gui/macosx/tests/VLCLibrarySearchContainerNavigationTest.m \
	gui/macosx/tests/VLCLibraryImageCacheTest.m \
	gui/macosx/tests/VLCCarouselViewTest.m \
	gui/macosx/tests/VLCHexNumberFormatterTest.m \
	gui/macosx/tests/NSStringHelpersTest.m \
	gui/macosx/tests/VLCLibraryDataTypesTest.m \
	gui/macosx/tests/VLCLibraryDataTypesTestSupport.m \
	gui/macosx/tests/VLCInputItemTest.m \
	gui/macosx/tests/VLCInputItemTestSupport.m \
	gui/macosx/tests/VLCInputNodeTest.m \
	gui/macosx/tests/VLCMediaSourceTableViewSortingTest.m \
	gui/macosx/tests/VLCLibraryModelTest.m \
	gui/macosx/tests/VLCLibraryModelIntegrationTest.m \
	gui/macosx/tests/VLCLibraryModelConcurrencyTest.m \
	gui/macosx/tests/VLCLibraryModelTestSupport.m \
	gui/macosx/tests/VLCLibraryDataTypesIntegrationTest.m \
	gui/macosx/tests/VLCLibraryDataTypesIntegrationTestSupport.m \
	gui/macosx/tests/VLCLibraryHomeBrowseCardTest.m \
	gui/macosx/tests/VLCLibraryHomeBrowseCarouselTest.m \
	gui/macosx/tests/VLCLibraryHomeMediaDataSourceTest.m \
	gui/macosx/tests/VLCLibraryHomeViewStackViewControllerTest.m \
	gui/macosx/tests/VLCLibraryHomeVideoCarouselLayoutTest.m \
	gui/macosx/tests/VLCLibraryHomeVideoCarouselTest.m \
	gui/macosx/tests/VLCLibraryHomeVideoDataSourceTest.m \
	gui/macosx/tests/VLCLibraryHomeTestSupport.m \
	gui/macosx/tests/VLCLibraryHistorySectionTest.m \
	gui/macosx/tests/VLCLibraryHistoryDataSourceTest.m \
	gui/macosx/tests/VLCLibraryHistoryItemViewTest.m \
	gui/macosx/tests/VLCLogMessageTest.m \
	gui/macosx/tests/VLCLyricEntryTest.m \
	gui/macosx/tests/VLCMacOSXTestDefaults.m \
	gui/macosx/tests/VLCPositionFormatterTest.m \
	gui/macosx/tests/VLCPlayerControllerTimersTest.m \
	gui/macosx/playqueue/VLCPlayerControllerTimers.m \
	gui/macosx/tests/VLCTimeFormatterTest.m \
	gui/macosx/tests/VLCLibraryHomeViewSectionHeaderViewTest.m \
	gui/macosx/tests/VLCVideoFullscreenStartupTest.m \
	gui/macosx/tests/VLCVisualEffectViewTest.m \
	gui/macosx/extensions/NSAnimationContext+VLCAdditions.m \
	gui/macosx/extensions/NSColor+VLCAdditions.m \
	gui/macosx/extensions/NSTextField+VLCAdditions.m \
	gui/macosx/extensions/VLCHexNumberFormatter.m \
	gui/macosx/extensions/VLCPositionFormatter.m \
	gui/macosx/extensions/NSString+Helpers.m \
	gui/macosx/extensions/NSAppearance+VLCAdditions.m \
	gui/macosx/extensions/NSFont+VLCAdditions.m \
	gui/macosx/extensions/NSView+VLCAdditions.m \
	gui/macosx/library/home-library/VLCLibraryHomeViewSectionHeaderView.m \
	gui/macosx/library/history-library/VLCLibraryHistorySection.m \
	gui/macosx/library/history-library/VLCLibraryHistoryDataSource.m \
	gui/macosx/library/VLCLibraryWindowPersistentPreferences.m \
	gui/macosx/extensions/NSPasteboardItem+VLCAdditions.m \
	gui/macosx/library/VLCLibraryCarouselView.m \
	gui/macosx/library/VLCLibraryCollectionView.m \
	gui/macosx/library/VLCLibraryCollectionViewDelegate.m \
	gui/macosx/library/VLCLibraryCollectionViewFlowLayout.m \
	gui/macosx/library/VLCLibraryContainerCollectionViewDelegate.m \
	gui/macosx/library/VLCLibraryContainerArtworkView.m \
	gui/macosx/library/VLCLibraryArtistTracksDataSource.m \
	gui/macosx/library/VLCLibraryNavigationEntry.m \
	gui/macosx/library/VLCLibraryNavigationStack.m \
	gui/macosx/library/VLCLibraryPage.m \
	gui/macosx/library/VLCLibraryImageCache.m \
	gui/macosx/library/VLCThumbnailRequest.m \
	gui/macosx/extensions/NSArray+VLCAdditions.m \
	gui/macosx/library/VLCLibraryDataTypes.m \
	gui/macosx/library/VLCInputItem.m \
	gui/macosx/library/VLCInputNode.m \
	gui/macosx/library/home-library/VLCLibraryHomeBrowseCarouselView.m \
	gui/macosx/library/home-library/VLCLibraryHomeBrowseCollectionViewItem.m \
	gui/macosx/library/home-library/VLCLibraryHomeViewBaseCarouselContainerView.m \
	gui/macosx/library/home-library/VLCLibraryHomeViewMediaContainerViewDataSource.m \
	gui/macosx/library/VLCLibraryMediaGroupDescriptor.m \
	gui/macosx/library/home-library/VLCLibraryHomeViewRecentlyAddedCarouselContainerView.m \
	gui/macosx/library/home-library/VLCLibraryHomeViewStackViewController.m \
	gui/macosx/library/home-library/VLCLibraryHomeViewBrowseCarouselContainerView.m \
	gui/macosx/library/home-library/VLCLibraryHomeViewBrowseCarouselItemCell.m \
	gui/macosx/library/home-library/VLCLibraryHomeViewBrowseCarouselItemView.m \
	gui/macosx/library/home-library/VLCLibraryHomeViewVideoCarouselContainerView.m \
	gui/macosx/library/media-source/VLCMediaSourceTableViewSorting.m \
	gui/macosx/library/VLCLibraryMarkUnplayedButton.m \
	gui/macosx/library/search-library/VLCLibrarySearchProvider.m \
	gui/macosx/library/VLCLibraryModel.m \
	gui/macosx/library/VLCLibraryModelChangeDelegate.m \
	gui/macosx/library/VLCLibraryTableCellView.m \
	gui/macosx/library/VLCMediaLibraryFolderObserver.m \
	gui/macosx/windows/logging/VLCLogMessage.m \
	gui/macosx/library/VLCLyricEntry.m \
	gui/macosx/views/VLCCarouselView.m \
	gui/macosx/views/VLCImageView.m \
	gui/macosx/views/VLCSpacingConstraint.m \
	gui/macosx/views/VLCStackView.m \
	gui/macosx/views/VLCSubScrollView.m \
	gui/macosx/views/VLCTimeFormatter.m \
	gui/macosx/views/VLCTrackingView.m \
	gui/macosx/views/VLCUIUnits.m \
	gui/macosx/views/VLCVisualEffectView.m

noinst_HEADERS += \
	gui/macosx/tests/VLCAppKitMockingTestCase.h \
	gui/macosx/tests/VLCInputItemTestSupport.h \
	gui/macosx/tests/VLCLibraryDataTypesTestSupport.h \
	gui/macosx/tests/VLCLibraryModelTestSupport.h \
	gui/macosx/tests/VLCLibraryDataTypesIntegrationTestSupport.h \
	gui/macosx/tests/VLCMacOSXTestDefaults.h

VLCMacOSXTests_CPPFLAGS = \
	$(AM_CPPFLAGS) \
	-DVLC_MACOSX_TEST_SOURCE_DIR=\"$(abs_top_srcdir)\" \
	-F"$(macosx_gui_xctest_frameworks_dir)" \
	-I$(srcdir)/gui/macosx \
	-I$(top_srcdir)

VLCMacOSXTests_OBJCFLAGS = \
	$(AM_OBJCFLAGS) \
	-fblocks \
	-fobjc-arc \
	-fobjc-exceptions \
	-fmodules

VLCMacOSXTests_LDFLAGS = \
	-bundle \
	-F"$(macosx_gui_xctest_frameworks_dir)" \
	-Wl,-rpath,"$(macosx_gui_xctest_frameworks_dir)" \
	-Wl,-rpath,"$(abs_top_builddir)/src/.libs" \
	-Wl,-rpath,"$(abs_top_builddir)/lib/.libs" \
	-Wl,-framework,XCTest \
	-Wl,-framework,Foundation \
	-Wl,-framework,Cocoa \
	-Wl,-framework,CoreGraphics \
	-Wl,-framework,CoreServices \
	-Wl,-framework,CoreVideo \
	-Wl,-framework,ImageIO \
	-Wl,-framework,IOKit \
	-Wl,-framework,QuartzCore

VLCMacOSXTests_LDADD = \
	$(top_builddir)/lib/libvlc.la \
	$(top_builddir)/src/libvlccore.la

VLCLibraryFixtureSQL_SOURCES = gui/macosx/tests/VLCLibraryFixtureSQL.m
VLCLibraryFixtureSQL_OBJCFLAGS = $(AM_OBJCFLAGS) -fobjc-arc -fobjc-exceptions -fmodules
VLCLibraryFixtureSQL_LDFLAGS = -Wl,-framework,Foundation
VLCLibraryFixtureSQL_LDADD = -lsqlite3

VLCMacOSXTests_LINK = $(LIBTOOL) $(AM_V_lt) --tag=CC \
	$(AM_LIBTOOLFLAGS) $(LIBTOOLFLAGS) --mode=link $(OBJCLD) \
	$(VLCMacOSXTests_OBJCFLAGS) $(OBJCFLAGS) \
	$(VLCMacOSXTests_LDFLAGS) $(LDFLAGS) -o $@

macosx_gui_xctest_resources = \
	gui/macosx/UI/VLCLibraryVideoTableCellView.nib \
	$(srcdir)/gui/macosx/Resources/librarywindow/libraryPlay.png

VLCMacOSXTests.xctest: VLCMacOSXTests$(EXEEXT) VLCLibraryFixtureSQL$(EXEEXT) $(srcdir)/gui/macosx/tests/VLCMacOSXTests-Info.plist $(macosx_gui_xctest_resources)
	$(AM_V_GEN)rm -rf $@
	$(AM_V_at)$(MKDIR_P) $@/Contents/MacOS
	$(AM_V_at)$(MKDIR_P) $@/Contents/Resources
	$(AM_V_at)$(LIBTOOL) $(AM_LIBTOOLFLAGS) $(LIBTOOLFLAGS) --mode=install \
		$(INSTALL_PROGRAM) VLCMacOSXTests$(EXEEXT) \
		$(abs_builddir)/$@/Contents/MacOS/VLCMacOSXTests
	$(AM_V_at)$(LIBTOOL) $(AM_LIBTOOLFLAGS) $(LIBTOOLFLAGS) --mode=install \
		$(INSTALL_PROGRAM) VLCLibraryFixtureSQL$(EXEEXT) \
		$(abs_builddir)/$@/Contents/MacOS/VLCLibraryFixtureSQL
	$(AM_V_at)$(INSTALL_DATA) $(srcdir)/gui/macosx/tests/VLCMacOSXTests-Info.plist $@/Contents/Info.plist
	$(AM_V_at)$(INSTALL_DATA) $(macosx_gui_xctest_resources) $@/Contents/Resources/

EXTRA_DIST += gui/macosx/tests/VLCMacOSXTests-Info.plist

mostlyclean-local: mostlyclean-local-macosx-xctest
mostlyclean-local-macosx-xctest:
	rm -rf $(macosx_gui_xctest_bundles)

macosx_gui_xctest_shard_1 = \
	VLCLibraryModelConcurrencyTest

macosx_gui_xctest_shard_2 = \
	VLCLibraryModelOverlapTest \
	VLCLibraryHomeBrowseCardTest \
	VLCLibraryModelSelectionTest \
	VLCLibraryModelHistoryIntegrationTest

macosx_gui_xctest_shard_3 = \
	VLCLibraryModelEventsTest \
	VLCLibraryModelIntegrationTest \
	VLCLibraryArtworkViewTest \
	VLCLibraryArtistTracksDataSourceTest \
	VLCLibraryNavigationStackTest \
	VLCLibraryContainerCollectionViewDelegateTest \
	VLCLibrarySearchContainerNavigationTest \
	VLCLibraryImageCacheTest \
	VLCLibraryModelShowsTest \
	VLCLibraryModelTitlesIntegrationTest \
	VLCLibraryHomeMediaDataSourceTest \
	VLCLibraryModelMediaCachesTest \
	VLCLibraryHomeVideoCarouselTest \
	VLCLibraryHomeVideoDataSourceTest \
	VLCLibraryHomeViewStackViewControllerTest \
	VLCLibraryModelTest \
	VLCLibraryModelTitlesTest \
	VLCLibraryHomeBrowseCarouselTest \
	VLCLibraryDataTypesIntegrationTest \
	VLCLibraryHomeVideoCarouselLayoutTest \
	VLCLibraryHistoryItemViewTest \
	VLCLibraryHeroViewTest \
	VLCLibraryHomeViewSectionHeaderViewTest \
	VLCCarouselViewTest \
	NSStringHelpersTest \
	VLCLibraryDataTypesTest \
	VLCVideoFullscreenStartupTest \
	VLCVisualEffectViewTest \
	VLCLibraryHistorySectionTest \
	VLCLibraryHistoryDataSourceTest \
	VLCInputItemTest \
	VLCMediaSourceTableViewSortingTest \
	VLCTimeFormatterTest \
	VLCLogMessageTest \
	VLCPositionFormatterTest \
	VLCPlayerControllerTimersTest \
	VLCLyricEntryTest \
	VLCInputNodeTest \
	VLCHexNumberFormatterTest

macosx_gui_xctest_shards = 1 2 3
macosx_gui_xctest_sharded_suites = \
	$(foreach shard,$(macosx_gui_xctest_shards),$(macosx_gui_xctest_shard_$(shard)))
macosx_gui_xctest_test_sources = \
	$(filter gui/macosx/tests/%.m,$(VLCMacOSXTests_SOURCES))

check-macosx-prepare: VLCMacOSXTests.xctest
	$(MAKE) -C $(top_builddir)/bin ../modules/plugins.dat

check-macosx-suites:
	$(AM_V_at)cd $(srcdir) && \
	for suite in `sed -n 's/^@implementation \([A-Za-z0-9_]*Test\)[[:space:]]*$$/\1/p' $(macosx_gui_xctest_test_sources)`; do \
		case " $(macosx_gui_xctest_sharded_suites) " in \
			*" $$suite "*) ;; \
			*) echo "$$suite is not listed in any check-macosx shard" >&2; exit 1 ;; \
		esac; \
	done

check-macosx-shard-%: check-macosx-prepare check-macosx-suites
	"$(XCTEST)" -XCTest "`echo $(macosx_gui_xctest_shard_$*) | tr ' ' ','`" \
		"$(abs_builddir)/VLCMacOSXTests.xctest"

check-macosx: $(macosx_gui_xctest_shards:%=check-macosx-shard-%)

else

check-macosx:
	@echo "XCTest-based macOS GUI tests require a native macOS build; skipping."

endif

.PHONY: check-macosx check-macosx-prepare check-macosx-suites \
	mostlyclean-local-macosx-xctest

endif
