/*****************************************************************************
 * VLCMainVideoViewControlsBar.m: MacOS X interface module
 *****************************************************************************
 * Copyright (C) 2023 VLC authors and VideoLAN
 *
 * Authors: Claudio Cambra <developer@claudiocambra.com>
 *
 * This program is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation; either version 2 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program; if not, write to the Free Software
 * Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston MA 02110-1301, USA.
 *****************************************************************************/

#import "VLCMainVideoViewControlsBar.h"
#import "VLCAudioPopoverController.h"
#import "VLCBookmarksPopoverController.h"
#import "VLCPlaybackRatePopoverController.h"
#import "VLCPlaybackSettingsPopoverController.h"
#import "VLCSubtitlesPopoverController.h"
#import "VLCTitlesAndChaptersPopoverController.h"
#import "VLCVideoPopoverController.h"

#import "extensions/NSAnimationContext+VLCAdditions.h"
#import "extensions/NSString+Helpers.h"

#import "library/VLCLibraryController.h"
#import "library/VLCLibraryDataTypes.h"

#import "main/VLCMain.h"

#import "playqueue/VLCPlayQueueController.h"
#import "playqueue/VLCPlayerController.h"

#import "views/VLCUIUnits.h"
#import "views/VLCVolumeSlider.h"

#import "windows/video/VLCMainVideoViewController.h"
#import "windows/video/VLCVideoOutputProvider.h"
#import "windows/video/VLCVideoWindowCommon.h"

static const NSTimeInterval VLCOverflowResizeFrameInterval = 1.0 / 60.0;

static NSView *VLCPlaybackOverflowGrid(NSArray<NSButton *> *buttons)
{
    const NSUInteger columnCount = 3;
    NSMutableArray<NSArray<NSView *> *> * const rows = [NSMutableArray array];
    for (NSUInteger index = 0; index < buttons.count; index += columnCount) {
        const NSUInteger count = MIN(columnCount, buttons.count - index);
        [rows addObject:[buttons subarrayWithRange:NSMakeRange(index, count)]];
    }

    CGFloat tileWidth = VLCUIUnits.largePlaybackControlButtonSize;
    for (NSButton * const button in buttons) {
        tileWidth = MAX(tileWidth, ceil(button.fittingSize.width) + VLCUIUnits.smallSpacing);
    }

    NSGridView * const grid = [NSGridView gridViewWithViews:rows];
    grid.translatesAutoresizingMaskIntoConstraints = NO;
    grid.xPlacement = NSGridCellPlacementFill;
    grid.yPlacement = NSGridCellPlacementFill;
    grid.columnSpacing = VLCUIUnits.smallSpacing;
    grid.rowSpacing = VLCUIUnits.smallSpacing;
    for (NSInteger column = 0; column < grid.numberOfColumns; ++column) {
        [grid columnAtIndex:column].width = tileWidth;
    }
    for (NSInteger row = 0; row < grid.numberOfRows; ++row) {
        [grid rowAtIndex:row].height = VLCUIUnits.mediumPlaybackControlButtonSize;
    }

    NSView * const content = [[NSView alloc] initWithFrame:NSZeroRect];
    [content addSubview:grid];
    const CGFloat inset = VLCUIUnits.mediumSpacing;
    [NSLayoutConstraint activateConstraints:@[
        [grid.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:inset],
        [grid.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-inset],
        [grid.topAnchor constraintEqualToAnchor:content.topAnchor constant:inset],
        [grid.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-inset]
    ]];
    return content;
}

static NSStackView *VLCPlaybackOverflowPage(NSString *title, NSButton *backButton)
{
    NSTextField * const label = [NSTextField labelWithString:title];
    label.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize weight:NSFontWeightSemibold];
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    label.toolTip = title;

    NSStackView * const header = [NSStackView stackViewWithViews:backButton ? @[backButton, label] : @[label]];
    header.alignment = NSLayoutAttributeCenterY;
    header.spacing = VLCUIUnits.smallSpacing;
    const CGFloat horizontalInset = VLCUIUnits.mediumSpacing;
    const CGFloat verticalInset = VLCUIUnits.smallSpacing;
    header.edgeInsets = NSEdgeInsetsMake(verticalInset, horizontalInset, verticalInset, horizontalInset);

    NSBox * const separator = [[NSBox alloc] initWithFrame:NSZeroRect];
    separator.boxType = NSBoxSeparator;
    NSStackView * const page = [NSStackView stackViewWithViews:@[header, separator]];
    page.orientation = NSUserInterfaceLayoutOrientationVertical;
    page.alignment = NSLayoutAttributeLeading;
    page.spacing = 0;
    [NSLayoutConstraint activateConstraints:@[
        [header.heightAnchor constraintGreaterThanOrEqualToConstant:VLCUIUnits.smallPlaybackControlButtonSize],
        [header.widthAnchor constraintEqualToAnchor:page.widthAnchor],
        [separator.widthAnchor constraintEqualToAnchor:page.widthAnchor]
    ]];
    return page;
}

@interface VLCMainVideoViewControlsBar () <NSPopoverDelegate>
{
    VLCPlayQueueController *_playQueueController;
    VLCPlayerController *_playerController;
    NSPopover *_playbackSettingsPopover;
    NSPopover *_overflowPopover;
    NSTimer *_overflowResizeTimer;
    __weak NSPopover *_anchoredPopover;
    __weak NSButton *_popoverAnchor;
    __weak NSSlider *_overflowVolumeSlider;
}

@property (readonly) NSImageSymbolConfiguration *mainButtonsSymbolConfig API_AVAILABLE(macos(26.0));

@end

@implementation VLCMainVideoViewControlsBar

- (void)awakeFromNib
{
    [super awakeFromNib];

    self.bookmarksButton.toolTip = _NS("Bookmarks");
    self.bookmarksButton.accessibilityLabel = self.bookmarksButton.toolTip;

    self.subtitlesButton.toolTip = _NS("Subtitles");
    self.subtitlesButton.accessibilityLabel = self.subtitlesButton.toolTip;

    self.audioButton.toolTip = _NS("Audio");
    self.audioButton.accessibilityLabel = self.audioButton.toolTip;

    self.titlesAndChaptersButton.image = self.titlesAndChaptersButton.image ?: [NSImage imageNamed:NSImageNameListViewTemplate];

    self.videoButton.toolTip = _NS("Video");
    self.videoButton.accessibilityLabel = self.videoButton.toolTip;

    self.lyricsButton.toolTip = _NS("Lyrics");
    self.lyricsButton.accessibilityLabel = self.lyricsButton.toolTip;

    self.playbackRateButton.toolTip = _NS("Playback Speed");
    self.playbackRateButton.accessibilityLabel = self.playbackRateButton.toolTip;

    self.floatOnTopButton.toolTip = _NS("Float on Top");
    self.floatOnTopButton.accessibilityLabel = self.floatOnTopButton.toolTip;

    self.pipButton.toolTip = _NS("Picture in Picture");
    self.pipButton.accessibilityLabel = self.pipButton.toolTip;

    self.overflowButton.toolTip = _NS("More Controls");
    self.overflowButton.accessibilityLabel = self.overflowButton.toolTip;
    self.overflowButton.image = self.overflowButton.image ?: [NSImage imageNamed:NSImageNameActionTemplate];

    if (@available(macOS 26.0, *)) {
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 260000
        if (self.overflowButton == nil) {
            _mainButtonsSymbolConfig = [NSImageSymbolConfiguration configurationWithPaletteColors:@[NSColor.whiteColor]];

            NSPointerArray * const buttons = NSPointerArray.weakObjectsPointerArray;
            [buttons addPointer:(__bridge void *)self.playButton];
            [buttons addPointer:(__bridge void *)self.backwardButton];
            [buttons addPointer:(__bridge void *)self.forwardButton];
            [buttons addPointer:(__bridge void *)self.jumpBackwardButton];
            [buttons addPointer:(__bridge void *)self.jumpForwardButton];
            [buttons addPointer:(__bridge void *)self.bookmarksButton];
            [buttons addPointer:(__bridge void *)self.subtitlesButton];
            [buttons addPointer:(__bridge void *)self.audioButton];
            [buttons addPointer:(__bridge void *)self.titlesAndChaptersButton];
            [buttons addPointer:(__bridge void *)self.videoButton];
            [buttons addPointer:(__bridge void *)self.lyricsButton];
            [buttons addPointer:(__bridge void *)self.fullscreenButton];
            [buttons addPointer:(__bridge void *)self.floatOnTopButton];
            [buttons addPointer:(__bridge void *)self.playbackRateButton];
            [buttons addPointer:(__bridge void *)self.pipButton];
            [buttons addPointer:(__bridge void *)self.muteVolumeButton];
            [buttons compact];

            for (NSButton * const button in buttons) {
                button.bordered = YES;
                button.borderShape = NSControlBorderShapeCapsule;
                button.bezelStyle = NSBezelStyleGlass;
                button.layer = [CALayer layer];
                button.image = [button.image imageWithSymbolConfiguration:_mainButtonsSymbolConfig];
                button.alternateImage = [button.alternateImage imageWithSymbolConfiguration:_mainButtonsSymbolConfig];
            }
        }
#endif
    }

    _playQueueController = VLCMain.sharedInstance.playQueueController;
    _playerController = _playQueueController.playerController;

    VLCLibraryController * const libraryController = VLCMain.sharedInstance.libraryController;
    self.bookmarksButton.enabled = libraryController.shouldUseMediaLibrary && libraryController.libraryModel != nil;

    NSNotificationCenter * const notificationCenter = NSNotificationCenter.defaultCenter;
    [notificationCenter addObserver:self
                           selector:@selector(floatOnTopChanged:)
                               name:VLCWindowFloatOnTopChangedNotificationName
                             object:nil];
    [notificationCenter addObserver:self
                           selector:@selector(playbackRateChanged:)
                               name:VLCPlayerRateChanged
                             object:nil];
    [notificationCenter addObserver:self
                           selector:@selector(playbackRateChanged:)
                               name:VLCPlayerCapabilitiesChanged
                             object:nil];
    [notificationCenter addObserver:self
                           selector:@selector(updateAvailableButtons:)
                               name:VLCPlayerCurrentMediaItemChanged
                             object:nil];
    [notificationCenter addObserver:self
                           selector:@selector(updateAudioOnlyButtons:)
                               name:VLCPlayerShowLyricsChanged
                             object:nil];
    [notificationCenter addObserver:self
                           selector:@selector(updateAudioOnlyButtons:)
                               name:VLCPlayerLyricsAvailableChanged
                             object:nil];
    [notificationCenter addObserver:self
                           selector:@selector(updateAudioOnlyButtons:)
                               name:VLCPlayerTrackListChanged
                             object:_playerController];
    [notificationCenter addObserver:self
                           selector:@selector(updateTitlesAndChaptersButton:)
                               name:VLCPlayerTitleListChanged
                             object:_playerController];
    [notificationCenter addObserver:self
                           selector:@selector(updateTitlesAndChaptersButton:)
                               name:VLCPlayerTitleSelectionChanged
                             object:_playerController];
    [notificationCenter addObserver:self
                           selector:@selector(fullscreenChanged:)
                               name:VLCPlayerFullscreenChanged
                             object:nil];

    [self update];
}

- (void)update
{
    [super update];
    [self updateFloatOnTopButton];
    [self updatePlaybackRateButton];
    [self updateTitlesAndChaptersButton:nil];
    [self updateAudioOnlyButtons:nil];
}

- (void)floatOnTopChanged:(NSNotification *)notification
{
    [self updateFloatOnTopButton];
}

- (void)fullscreenChanged:(NSNotification *)notification
{
    [self updateFloatOnTopButton];
}

- (void)updateTitlesAndChaptersButton:(NSNotification *)notification
{
    // A chapter list without a choice of titles is represented as a single title.
    const BOOL hasTitles = _playerController.numberOfTitlesOfCurrentMedia > 1;
    const BOOL hasChapters = _playerController.numberOfChaptersForCurrentTitle > 0;
    NSButton * const button = self.titlesAndChaptersButton;
    button.hidden = !hasTitles && !hasChapters;
    if (hasTitles && hasChapters) {
        button.toolTip = _NS("Titles and Chapters");
    } else {
        button.toolTip = hasTitles ? _NS("Titles") : _NS("Chapters");
    }
    button.accessibilityLabel = button.toolTip;
}

- (void)updateAudioOnlyButtons:(NSNotification *)notification
{
    const BOOL audioOnly = _playerController.currentMediaIsAudioOnly;
    const BOOL lyricsAvailable = audioOnly && _playerController.lyricsAvailable;
    const BOOL showingLyrics = lyricsAvailable && _playerController.showLyrics;
    self.subtitlesButton.hidden = audioOnly;
    self.lyricsButton.hidden = !audioOnly;
    self.lyricsButton.enabled = lyricsAvailable;
    self.lyricsButton.state = showingLyrics ? NSControlStateValueOn : NSControlStateValueOff;

    if (@available(macOS 26.0, *)) {
        self.lyricsButton.bezelColor =
            showingLyrics ? NSColor.controlAccentColor : nil;
    } else if (@available(macOS 10.14, *)) {
        self.lyricsButton.contentTintColor =
            showingLyrics ? NSColor.controlAccentColor : nil;
    }
}

- (vout_thread_t *)windowVoutThread
{
    NSWindow * const window = (self.floatOnTopButton ?: self.overflowButton).window;
    if ([window isKindOfClass:VLCVideoWindowCommon.class]) {
        vout_thread_t * const p_vout =
            ((VLCVideoWindowCommon *)window).videoViewController.voutView.voutThread;
        if (p_vout) return p_vout;
    }
    return _playerController.mainVideoOutputThread;
}

- (void)updateFloatOnTopButton
{
    if (self.floatOnTopButton == nil) {
        return;
    }

    vout_thread_t * const voutThread = [self windowVoutThread];
    if (voutThread == NULL) {
        return;
    }

    const bool floatOnTopEnabled = var_GetBool(voutThread, "video-on-top");
    vout_Release(voutThread);

    const BOOL isFullscreen = _playerController.fullscreen;
    self.floatOnTopButton.enabled = !isFullscreen;

    if (@available(macOS 26.0, *)) {
        self.floatOnTopButton.bezelColor =
            (floatOnTopEnabled && !isFullscreen) ? NSColor.controlAccentColor : nil;
    } else if (@available(macOS 10.14, *)) {
        self.floatOnTopButton.contentTintColor =
            (floatOnTopEnabled && !isFullscreen) ? NSColor.controlAccentColor : nil;
    }
}

- (void)playbackRateChanged:(NSNotification *)notification
{
    [self updatePlaybackRateButton];
}

- (void)updatePlaybackRateButton
{
    self.playbackRateButton.title = [VLCPlaybackRatePopoverController displayStringForRate:_playerController.playbackRate];
    self.playbackRateButton.enabled = _playerController.rateChangable;

#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 260000
    // Let AppKit choose the title color for the modern glass button.
    if (self.overflowButton != nil) {
        return;
    }
#endif

    if (@available(macOS 26.0, *)) {
        NSMutableAttributedString * const colorTitle = [[NSMutableAttributedString alloc] initWithAttributedString:self.playbackRateButton.attributedTitle];
        const NSRange titleRange = NSMakeRange(0, colorTitle.length);
        [colorTitle addAttribute:NSForegroundColorAttributeName value:NSColor.whiteColor range:titleRange];
        self.playbackRateButton.attributedTitle = colorTitle;
    }
}

- (IBAction)openPlaybackRate:(id)sender
{
    if ([self showOverflowSettingsForSender:sender
                            controllerClass:VLCPlaybackRatePopoverController.class
                                      title:_NS("Playback Speed")]) {
        return;
    }
    [self togglePlaybackSettingsForButton:self.playbackRateButton controllerClass:VLCPlaybackRatePopoverController.class];
}

- (IBAction)openBookmarks:(id)sender
{
    if ([self showOverflowSettingsForSender:sender
                            controllerClass:VLCBookmarksPopoverController.class
                                      title:_NS("Bookmarks")]) {
        return;
    }
    [self togglePlaybackSettingsForButton:self.bookmarksButton ?: self.overflowButton
                          controllerClass:VLCBookmarksPopoverController.class];
}

- (IBAction)openSubtitlesMenu:(id)sender
{
    if ([self showOverflowSettingsForSender:sender
                            controllerClass:VLCSubtitlesPopoverController.class
                                      title:_NS("Subtitles")]) {
        return;
    }
    [self togglePlaybackSettingsForButton:self.subtitlesButton controllerClass:VLCSubtitlesPopoverController.class];
}

- (IBAction)openAudioMenu:(id)sender
{
    if ([self showOverflowSettingsForSender:sender
                            controllerClass:VLCAudioPopoverController.class
                                      title:_NS("Audio")]) {
        return;
    }
    [self togglePlaybackSettingsForButton:self.audioButton controllerClass:VLCAudioPopoverController.class];
}

- (IBAction)openTitlesAndChapters:(id)sender
{
    if ([self showOverflowSettingsForSender:sender
                            controllerClass:VLCTitlesAndChaptersPopoverController.class
                                      title:self.titlesAndChaptersButton.toolTip]) {
        return;
    }
    [self togglePlaybackSettingsForButton:self.titlesAndChaptersButton
                          controllerClass:VLCTitlesAndChaptersPopoverController.class];
}

- (void)togglePlaybackSettingsForButton:(NSButton *)button controllerClass:(Class)controllerClass
{
    if (button.window == nil) {
        return;
    }

    [_overflowPopover close];
    const BOOL sameSettings = [_playbackSettingsPopover.contentViewController isKindOfClass:controllerClass];
    if (_playbackSettingsPopover.shown) {
        if (!sameSettings) {
            _playbackSettingsPopover.animates = NO;
        }
        [_playbackSettingsPopover close];
        if (sameSettings) {
            return;
        }
    }

    if (!sameSettings) {
        _playbackSettingsPopover = [[NSPopover alloc] init];
        _playbackSettingsPopover.behavior = NSPopoverBehaviorTransient;
        _playbackSettingsPopover.contentViewController =
            [[controllerClass alloc] initWithPlayerController:_playerController];
    }
    _playbackSettingsPopover.animates = !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
    VLCPlaybackSettingsPopoverController * const controller =
        (VLCPlaybackSettingsPopoverController *)_playbackSettingsPopover.contentViewController;
    [self trackPopover:_playbackSettingsPopover anchoredToButton:button];
    [controller showPopover:_playbackSettingsPopover relativeToView:button];
}

- (void)trackPopover:(NSPopover *)popover anchoredToButton:(NSButton *)button
{
    if (self.overflowButton == nil) {
        return;
    }

    [_popoverAnchor highlight:NO];
    _anchoredPopover = popover;
    _popoverAnchor = button;
    popover.delegate = self;
}

- (void)popoverDidShow:(NSNotification *)notification
{
    // A popover can open before AppKit finishes clearing the button's press highlight.
    dispatch_async(dispatch_get_main_queue(), ^{
        if (notification.object == self->_anchoredPopover) {
            [self->_popoverAnchor highlight:YES];
        }
    });
}

- (void)popoverWillClose:(NSNotification *)notification
{
    if (notification.object == _overflowPopover) {
        [_overflowResizeTimer invalidate];
        _overflowResizeTimer = nil;
    }
    if (notification.object == _anchoredPopover) {
        [_popoverAnchor highlight:NO];
        _anchoredPopover = nil;
        _popoverAnchor = nil;
    }
}

- (BOOL)playbackSettingsShown
{
    return _playbackSettingsPopover.shown || _overflowPopover.shown;
}

- (IBAction)openVideoMenu:(id)sender
{
    if ([self showOverflowSettingsForSender:sender
                            controllerClass:VLCVideoPopoverController.class
                                      title:_NS("Video")]) {
        return;
    }
    [self togglePlaybackSettingsForButton:self.videoButton ?: self.overflowButton
                          controllerClass:VLCVideoPopoverController.class];
}

- (BOOL)showOverflowSettingsForSender:(id)sender
                      controllerClass:(Class)controllerClass
                                title:(NSString *)title
{
    NSButton * const anchor = self.overflowButton;
    if (!_overflowPopover.shown
        || anchor.window == nil
        || ![sender isKindOfClass:NSView.class]
        || ![sender isDescendantOf:_overflowPopover.contentViewController.view]) {
        return NO;
    }

    NSImage *image = nil;
    if (@available(macOS 11.0, *)) {
        image = [NSImage imageWithSystemSymbolName:@"chevron.backward" accessibilityDescription:nil];
    }
    if (image == nil) {
        const BOOL rightToLeft = anchor.userInterfaceLayoutDirection == NSUserInterfaceLayoutDirectionRightToLeft;
        image = [NSImage imageNamed:rightToLeft ? NSImageNameGoRightTemplate : NSImageNameGoLeftTemplate];
    }

    NSButton * const backButton = [NSButton buttonWithImage:image target:self action:@selector(backToOverflowControls:)];
    backButton.bezelStyle = NSBezelStyleRoundRect;
    backButton.bordered = YES;
    backButton.controlSize = NSControlSizeSmall;
    backButton.showsBorderOnlyWhileMouseInside = YES;
    backButton.toolTip = _NS("Back");
    backButton.accessibilityLabel = backButton.toolTip;

    VLCPlaybackSettingsPopoverController * const controller = [[controllerClass alloc] initWithPlayerController:_playerController];
    controller.title = title;
    NSView * const settings = controller.view;
    NSStackView * const page = VLCPlaybackOverflowPage(title, backButton);
    // Detach the old root from the responder chain before embedding it in the page.
    controller.view = page;
    [page addArrangedSubview:settings];
    [settings.widthAnchor constraintEqualToAnchor:page.widthAnchor].active = YES;
    [controller prepareForPopover:_overflowPopover relativeToView:anchor];
    [self setOverflowContentViewController:controller];
    return YES;
}

- (void)backToOverflowControls:(id)sender
{
    if (_overflowPopover.shown) {
        [self showOverflowControls];
    }
}

- (NSButton *)overflowButtonWithTitle:(NSString *)title
                               symbol:(NSString *)symbol
                        fallbackImage:(NSImageName)fallbackImage
                           buttonType:(NSButtonType)buttonType
                               action:(SEL)action
{
    NSButton * const button = [NSButton buttonWithTitle:title target:self action:action];
    [button setButtonType:buttonType];
    button.bezelStyle = NSBezelStyleRegularSquare;
    button.controlSize = NSControlSizeSmall;
    button.bordered = YES;
    button.showsBorderOnlyWhileMouseInside = YES;
    button.imagePosition = NSImageAbove;
    button.imageHugsTitle = YES;
    button.alignment = NSTextAlignmentCenter;
    button.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize weight:NSFontWeightMedium];
    button.toolTip = title;
    if (@available(macOS 11.0, *)) {
        NSImage * const image = symbol.length > 0 ? [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil] : nil;
        NSImageSymbolConfiguration * const size = [NSImageSymbolConfiguration configurationWithPointSize:VLCUIUnits.smallIconSize
                                                                                                  weight:NSFontWeightRegular];
        button.image = [image imageWithSymbolConfiguration:size];
    }
    button.image = button.image ?: [NSImage imageNamed:fallbackImage];
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 260000
    if (@available(macOS 26.0, *)) {
        button.borderShape = NSControlBorderShapeRoundedRectangle;
    }
#endif
    return button;
}

- (IBAction)showOverflowPopover:(id)sender
{
    NSButton * const button = self.overflowButton;
    if (button.window == nil) {
        return;
    }
    if (_overflowPopover.shown) {
        [_overflowPopover close];
        return;
    }

    [_playbackSettingsPopover close];
    _overflowPopover = [[NSPopover alloc] init];
    _overflowPopover.behavior = NSPopoverBehaviorTransient;
    _overflowPopover.animates = !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
    [self showOverflowControls];
    const NSRectEdge edge = button.isFlipped ? NSMinYEdge : NSMaxYEdge;
    [self trackPopover:_overflowPopover anchoredToButton:button];
    [_overflowPopover showRelativeToRect:button.bounds
                                  ofView:button
                           preferredEdge:edge];
}

- (void)addOverflowButtonForControl:(NSButton *)control
                              title:(NSString *)title
                          toButtons:(NSMutableArray<NSButton *> *)buttons
{
    if (control == nil) {
        return;
    }

    const BOOL isJump = control == self.jumpBackwardButton || control == self.jumpForwardButton;
    const BOOL isSpeed = control == self.playbackRateButton;
    const BOOL standalone = isSpeed || control == self.titlesAndChaptersButton;
    const BOOL hiddenHost = standalone && control.isHiddenOrHasHiddenAncestor;
    const BOOL hiddenForSpace = control.hidden ? isJump : control.window == nil || hiddenHost;
    if (!hiddenForSpace) {
        return;
    }

    const BOOL isMute = control == self.muteVolumeButton;
    const NSButtonType type = control == self.lyricsButton ? NSButtonTypePushOnPushOff : NSButtonTypeMomentaryPushIn;
    const SEL action = isMute ? @selector(toggleOverflowMute:) : control.action;
    NSButton * const button = [self overflowButtonWithTitle:title
                                                    symbol:isSpeed ? @"speedometer" : @""
                                             fallbackImage:NSImageNameActionTemplate
                                                buttonType:type
                                                    action:action];
    button.target = isMute ? self : control.target;
    button.image = control.image ?: button.image;
    button.enabled = control.enabled;
    button.state = control.state;
    [buttons addObject:button];
}

- (void)toggleOverflowMute:(id)sender
{
    [self volumeAction:self.muteVolumeButton];
}

- (void)updateVolumeSlider:(NSNotification *)notification
{
    [super updateVolumeSlider:notification];
    _overflowVolumeSlider.floatValue = self.volumeSlider.floatValue;
    _overflowVolumeSlider.enabled = self.volumeSlider.enabled;
}

- (void)setOverflowVolume:(NSSlider *)sender
{
    _playerController.volume = sender.floatValue;
}

- (void)showOverflowControls
{
    NSMutableArray<NSButton *> * const buttons = [NSMutableArray array];

    const BOOL audioOnly = _playerController.currentMediaIsAudioOnly;
    if (!audioOnly) {
        NSButton * const video = [self overflowButtonWithTitle:_NS("Video")
                                                        symbol:@"video"
                                                 fallbackImage:NSImageNameSlideshowTemplate
                                                    buttonType:NSButtonTypeMomentaryPushIn
                                                        action:@selector(openVideoMenu:)];
        [buttons addObject:video];
    }

    VLCLibraryController * const libraryController = VLCMain.sharedInstance.libraryController;
    NSButton * const bookmarks = [self overflowButtonWithTitle:_NS("Bookmarks")
                                                        symbol:@"bookmark"
                                                 fallbackImage:NSImageNameBookmarksTemplate
                                                    buttonType:NSButtonTypeMomentaryPushIn
                                                        action:@selector(openBookmarks:)];
    bookmarks.enabled = libraryController.shouldUseMediaLibrary && libraryController.libraryModel != nil;
    [buttons addObject:bookmarks];

    NSButton * const floatOnTop = [self overflowButtonWithTitle:_NS("Float on Top")
                                                         symbol:@"pin"
                                                  fallbackImage:NSImageNameActionTemplate
                                                     buttonType:NSButtonTypePushOnPushOff
                                                         action:@selector(toggleFloatOnTop:)];
    vout_thread_t * const voutThread = [self windowVoutThread];
    floatOnTop.enabled = voutThread != NULL && !_playerController.fullscreen;
    if (voutThread != NULL) {
        floatOnTop.state = var_GetBool(voutThread, "video-on-top") ? NSControlStateValueOn : NSControlStateValueOff;
        vout_Release(voutThread);
    }
    [buttons addObject:floatOnTop];

    [self addOverflowButtonForControl:self.playbackRateButton title:_NS("Playback Speed") toButtons:buttons];
    [self addOverflowButtonForControl:self.audioButton title:_NS("Audio") toButtons:buttons];
    [self addOverflowButtonForControl:self.subtitlesButton title:_NS("Subtitles") toButtons:buttons];
    [self addOverflowButtonForControl:self.titlesAndChaptersButton
                                title:self.titlesAndChaptersButton.toolTip
                            toButtons:buttons];
    [self addOverflowButtonForControl:self.lyricsButton title:_NS("Lyrics") toButtons:buttons];
    [self addOverflowButtonForControl:self.muteVolumeButton title:_NS("Mute") toButtons:buttons];
    [self addOverflowButtonForControl:self.backwardButton title:_NS("Previous") toButtons:buttons];
    [self addOverflowButtonForControl:self.jumpBackwardButton title:_NS("Jump Backward") toButtons:buttons];
    [self addOverflowButtonForControl:self.jumpForwardButton title:_NS("Jump Forward") toButtons:buttons];
    [self addOverflowButtonForControl:self.forwardButton title:_NS("Next") toButtons:buttons];
    [self addOverflowButtonForControl:self.pipButton title:_NS("Picture in Picture") toButtons:buttons];
    [self addOverflowButtonForControl:self.fullscreenButton title:_NS("Fullscreen") toButtons:buttons];

    NSString * const title = _NS("More Controls");
    NSStackView * const controls = VLCPlaybackOverflowPage(title, nil);
    NSView * const grid = VLCPlaybackOverflowGrid(buttons);
    [controls addArrangedSubview:grid];
    [grid.widthAnchor constraintEqualToAnchor:controls.widthAnchor].active = YES;
    if (self.volumeSlider != nil && self.volumeSlider.window == nil) {
        VLCVolumeSlider * const volumeSlider = self.volumeSlider;
        NSSlider * const slider = [NSSlider sliderWithValue:volumeSlider.doubleValue
                                                   minValue:volumeSlider.minValue
                                                   maxValue:volumeSlider.maxValue
                                                     target:self
                                                     action:@selector(setOverflowVolume:)];
        slider.continuous = YES;
        slider.enabled = volumeSlider.enabled;
        NSString * const volumeTitle = _NS("Volume");
        slider.accessibilityLabel = volumeTitle;
        NSTextField * const label = [NSTextField labelWithString:volumeTitle];
        NSStackView * const volume = [NSStackView stackViewWithViews:@[label, slider]];
        volume.distribution = NSStackViewDistributionFill;
        volume.alignment = NSLayoutAttributeCenterY;
        volume.spacing = VLCUIUnits.smallSpacing;
        const CGFloat inset = VLCUIUnits.mediumSpacing;
        volume.edgeInsets = NSEdgeInsetsMake(0, inset, inset, inset);
        [controls addArrangedSubview:volume];
        [volume.widthAnchor constraintEqualToAnchor:controls.widthAnchor].active = YES;
        _overflowVolumeSlider = slider;
    }
    NSViewController * const contentController = [[NSViewController alloc] init];
    contentController.title = title;
    contentController.view = controls;
    [self setOverflowContentViewController:contentController];
}

- (void)setOverflowContentViewController:(NSViewController *)controller
{
    [_overflowResizeTimer invalidate];
    _overflowResizeTimer = nil;

    NSPopover * const popover = _overflowPopover;
    NSView * const page = controller.view;
    const NSSize targetSize = page.fittingSize;
    const NSSize startSize = popover.contentSize;
    const BOOL animates = popover.animates;
    const BOOL fadesIn = popover.shown && animates && !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
    const BOOL resizes = fadesIn && !NSEqualSizes(startSize, targetSize);
    page.frame = (NSRect){NSZeroPoint, targetSize};
    if (fadesIn) {
        page.wantsLayer = YES;
        page.alphaValue = 0.0;
    }
    if (!resizes) {
        popover.animates = NO;
        popover.contentViewController = controller;
        popover.contentSize = targetSize;
        popover.animates = animates;
        if (fadesIn) {
            [self fadeInOverflowPage:page];
        }
        return;
    }

    // Resize the empty popover so neither page is laid out at an intermediate size.
    NSViewController * const emptyController = [[NSViewController alloc] init];
    emptyController.view = [[NSView alloc] initWithFrame:(NSRect){NSZeroPoint, startSize}];
    popover.animates = NO;
    popover.contentViewController = emptyController;
    popover.contentSize = startSize;
    popover.animates = animates;

    const NSTimeInterval duration = VLCUIUnits.controlsFadeAnimationDuration / 2;
    const NSTimeInterval startTime = NSProcessInfo.processInfo.systemUptime;
    __weak VLCMainVideoViewControlsBar * const weakSelf = self;
    void (^const resize)(NSTimer *) = ^(NSTimer *timer) {
        VLCMainVideoViewControlsBar * const controlsBar = weakSelf;
        if (controlsBar == nil || !popover.shown || popover.contentViewController != emptyController) {
            [timer invalidate];
            return;
        }
        const NSTimeInterval elapsed = NSProcessInfo.processInfo.systemUptime - startTime;
        const CGFloat progress = MIN(elapsed / duration, 1.0);
        const BOOL finished = progress >= 1.0;
        // Ease in and out while tracking elapsed time independently of timer delivery.
        const CGFloat fraction = progress * progress * (3.0 - 2.0 * progress);
        const CGFloat width = startSize.width + fraction * (targetSize.width - startSize.width);
        const CGFloat height = startSize.height + fraction * (targetSize.height - startSize.height);
        const BOOL animatesDuringResize = popover.animates;
        popover.animates = NO;
        if (finished) {
            popover.contentViewController = controller;
        }
        popover.contentSize = finished ? targetSize : NSMakeSize(width, height);
        popover.animates = animatesDuringResize;
        if (finished) {
            [timer invalidate];
            controlsBar->_overflowResizeTimer = nil;
            [controlsBar fadeInOverflowPage:page];
        }
    };
    _overflowResizeTimer = [NSTimer timerWithTimeInterval:VLCOverflowResizeFrameInterval repeats:YES block:resize];
    [NSRunLoop.mainRunLoop addTimer:_overflowResizeTimer forMode:NSRunLoopCommonModes];
}

- (void)fadeInOverflowPage:(NSView *)page
{
    const NSTimeInterval duration = VLCUIUnits.controlsFadeAnimationDuration / 2;
    [page layoutSubtreeIfNeeded];
    [NSAnimationContext runAnimationRespectingPreferencesWithDuration:duration
                                                              changes:^(__unused NSAnimationContext *context) {
        [page.animator setAlphaValue:1.0];
    }
                                                    completionHandler:nil];
}

- (IBAction)toggleFloatOnTop:(id)sender
{
    vout_thread_t * const p_vout = [self windowVoutThread];
    if (!p_vout) {
        return;
    }
    var_ToggleBool(p_vout, "video-on-top");
    vout_Release(p_vout);
}

- (IBAction)toggleLyrics:(id)sender
{
    _playerController.showLyrics = !_playerController.showLyrics;
}

- (void)updateAvailableButtons:(id)sender
{
    [_overflowPopover close];
    const BOOL currentItemIsAudio = _playerController.currentMediaIsAudioOnly;
    self.videoButton.hidden = currentItemIsAudio;

    VLCLibraryController * const libraryController = VLCMain.sharedInstance.libraryController;
    self.bookmarksButton.enabled = libraryController.shouldUseMediaLibrary && libraryController.libraryModel != nil;

    [self updateAudioOnlyButtons:nil];
}

- (void)playerStateUpdated:(NSNotification *)notification
{
    [super playerStateUpdated:notification];
    if (@available(macOS 26.0, *)) {
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 260000
        if (self.overflowButton != nil) {
            const BOOL playing = _playerController.playerState == VLC_PLAYER_STATE_PLAYING;
            NSString * const name = playing ? @"pause.circle.fill" : @"play.circle.fill";
            NSImage * const image = [NSImage imageWithSystemSymbolName:name
                                              accessibilityDescription:self.playButton.toolTip];
            const CGFloat symbolSize = VLCUIUnits.mediumPlaybackControlButtonSize - VLCUIUnits.mediumSpacing;
            NSImageSymbolConfiguration * const size = [NSImageSymbolConfiguration configurationWithPointSize:symbolSize
                                                                                                      weight:NSFontWeightRegular];
            NSImageSymbolConfiguration * const palette = [NSImageSymbolConfiguration configurationWithPaletteColors:@[
                NSColor.blackColor,
                NSColor.whiteColor
            ]];
            NSImageSymbolConfiguration * const configuration = [palette configurationByApplyingConfiguration:size];
            self.playButton.image = [image imageWithSymbolConfiguration:configuration];
            self.playButton.alternateImage = self.playButton.image;
            return;
        }
#endif
        if (self.mainButtonsSymbolConfig == nil) {
            return;
        }
        self.playButton.image = [self.playButton.image imageWithSymbolConfiguration:self.mainButtonsSymbolConfig];
        self.playButton.alternateImage = [self.playButton.alternateImage imageWithSymbolConfiguration:self.mainButtonsSymbolConfig];
    }
}

- (void)updateCurrentItemDisplayControls:(NSNotification *)notification
{
    [super updateCurrentItemDisplayControls:notification];
    if (@available(macOS 26.0, *)) {
        if (self.mainButtonsSymbolConfig == nil)
            return;
        self.forwardButton.image = [self.forwardButton.image imageWithSymbolConfiguration:self.mainButtonsSymbolConfig];
        self.forwardButton.alternateImage = [self.forwardButton.alternateImage imageWithSymbolConfiguration:self.mainButtonsSymbolConfig];
        self.backwardButton.image = [self.backwardButton.image imageWithSymbolConfiguration:self.mainButtonsSymbolConfig];
        self.backwardButton.alternateImage = [self.backwardButton.alternateImage imageWithSymbolConfiguration:self.mainButtonsSymbolConfig];
        self.jumpForwardButton.image = [self.jumpForwardButton.image imageWithSymbolConfiguration:self.mainButtonsSymbolConfig];
        self.jumpForwardButton.alternateImage = [self.jumpForwardButton.alternateImage imageWithSymbolConfiguration:self.mainButtonsSymbolConfig];
        self.jumpBackwardButton.image = [self.jumpBackwardButton.image imageWithSymbolConfiguration:self.mainButtonsSymbolConfig];
        self.jumpBackwardButton.alternateImage = [self.jumpBackwardButton.alternateImage imageWithSymbolConfiguration:self.mainButtonsSymbolConfig];
    }
}

- (void)updateMuteVolumeButtonImage
{
    [super updateMuteVolumeButtonImage];
    if (@available(macOS 26.0, *)) {
        if (self.mainButtonsSymbolConfig == nil)
            return;
        self.muteVolumeButton.image = [self.muteVolumeButton.image imageWithSymbolConfiguration:self.mainButtonsSymbolConfig];
    }
}

@end
