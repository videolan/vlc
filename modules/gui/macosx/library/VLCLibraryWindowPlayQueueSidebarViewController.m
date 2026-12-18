/*****************************************************************************
 * VLCLibraryWindowPlayQueueSidebarViewController.m: MacOS X interface module
 *****************************************************************************
 * Copyright (C) 2024 VLC authors and VideoLAN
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

#import "VLCLibraryWindowPlayQueueSidebarViewController.h"

#import <QuartzCore/QuartzCore.h>

#import "extensions/NSAppearance+VLCAdditions.h"
#import "extensions/NSColor+VLCAdditions.h"
#import "extensions/NSFont+VLCAdditions.h"
#import "extensions/NSImage+VLCAdditions.h"
#import "extensions/NSString+Helpers.h"
#import "extensions/NSTextField+VLCAdditions.h"
#import "extensions/NSView+VLCAdditions.h"
#import "extensions/NSWindow+VLCAdditions.h"

#import "library/VLCLibraryWindow.h"

#import "main/VLCMain.h"

#import "playqueue/VLCPlayQueueController.h"
#import "playqueue/VLCPlayQueueDataSource.h"
#import "playqueue/VLCPlayQueueSortingMenuController.h"

#import "views/VLCDragDropView.h"
#import "views/VLCRoundedCornerTextField.h"
#import "views/VLCUIUnits.h"

#import "windows/VLCOpenWindowController.h"

@implementation VLCLibraryWindowPlayQueueSidebarViewController
{
    __weak VLCLibraryWindow *_libraryWindow;
    NSLayoutConstraint *_headerTopConstraint;
    CAGradientLayer *_scrollViewGradientMask;
}

- (instancetype)initWithLibraryWindow:(VLCLibraryWindow *)libraryWindow
{
    self = [super initWithNibName:@"VLCLibraryWindowPlayQueueView" bundle:nil];
    if (self) {
        _libraryWindow = libraryWindow;
    }
    return self;
}

- (void)viewDidLoad
{
    [super viewDidLoad];

    self.dragDropView.dropTarget = _libraryWindow;
    [self updateSeparatorColors:self.view.effectiveAppearance];
    if (@available(macOS 10.14, *)) {
        [NSApp addObserver:self
                forKeyPath:@"effectiveAppearance"
                   options:NSKeyValueObservingOptionNew
                   context:nil];
    }

    _playQueueController = VLCMain.sharedInstance.playQueueController;
    _dataSource = [[VLCPlayQueueDataSource alloc] init];
    self.dataSource.playQueueController = self.playQueueController;
    self.dataSource.tableView = self.tableView;
    self.dataSource.dragDropView = self.dragDropView;
    [self setupHeader];
    [self.dataSource prepareForUse];
    self.playQueueController.playQueueDataSource = self.dataSource;
    [self.dataSource playQueueUpdated];

    self.tableView.dataSource = self.dataSource;
    self.tableView.delegate = self.dataSource;
    self.tableView.rowHeight = VLCUIUnits.mediumTableViewRowHeight;
    [self.tableView reloadData];

    self.openMediaButton.title = _NS("Open media...");

    // Allow the drop zone image to shrink when the sidebar is contracted
    for (NSView * const subview in self.dragDropView.subviews) {
        if ([subview isKindOfClass:[VLCDropDisabledImageView class]]) {
            for (NSLayoutConstraint * const constraint in subview.constraints) {
                if (constraint.firstAttribute == NSLayoutAttributeWidth ||
                    constraint.firstAttribute == NSLayoutAttributeHeight) {
                    constraint.priority = NSLayoutPriorityDefaultLow;
                }
            }
            [subview.widthAnchor constraintEqualToAnchor:subview.heightAnchor].active = YES;
            [subview setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow
                                             forOrientation:NSLayoutConstraintOrientationHorizontal];
            [subview setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow
                                             forOrientation:NSLayoutConstraintOrientationVertical];
            break;
        }
    }
    [self.dragDropView.bottomAnchor
        constraintGreaterThanOrEqualToAnchor:self.openMediaButton.bottomAnchor
                                    constant:VLCUIUnits.smallSpacing].active = YES;

    self.shuffleButton.toolTip = _NS("Shuffle");
    self.repeatButton.toolTip = _NS("Repeat");
    self.sortButton.toolTip = _NS("Sort Play Queue");
    self.clearButton.toolTip = _NS("Clear Play Queue");

    [self repeatStateUpdated:nil];
    [self shuffleStateUpdated:nil];

    NSNotificationCenter * const notificationCenter = NSNotificationCenter.defaultCenter;
    [notificationCenter addObserver:self
                           selector:@selector(shuffleStateUpdated:)
                               name:VLCPlaybackOrderChanged
                             object:nil];
    [notificationCenter addObserver:self
                           selector:@selector(repeatStateUpdated:)
                               name:VLCPlaybackRepeatChanged
                             object:nil];

    [self setupBlurredHeaderFooter];
}

- (void)setupScrollViewGradientMask
{
    const CGFloat gradientHeight = VLCUIUnits.mediumSpacing;

    _scrollViewGradientMask = [CAGradientLayer layer];
    _scrollViewGradientMask.colors = @[
        (__bridge id)[NSColor colorWithWhite:1.0 alpha:0.0].CGColor,
        (__bridge id)[NSColor colorWithWhite:1.0 alpha:1.0].CGColor
    ];
    _scrollViewGradientMask.startPoint = CGPointMake(0.5, 0.0);
    _scrollViewGradientMask.endPoint = CGPointMake(0.5, 1.0);
    _scrollViewGradientMask.locations = @[@0.0, @(gradientHeight / self.scrollView.bounds.size.height)];

    self.scrollView.wantsLayer = YES;
    self.scrollView.layer.mask = _scrollViewGradientMask;
    _scrollViewGradientMask.frame = self.scrollView.bounds;

    [NSNotificationCenter.defaultCenter addObserver:self
                                           selector:@selector(scrollViewFrameDidChange:)
                                               name:NSViewFrameDidChangeNotification
                                             object:self.scrollView];
}

- (void)scrollViewFrameDidChange:(NSNotification *)notification
{
    if (!_scrollViewGradientMask) {
        return;
    }
    _scrollViewGradientMask.frame = self.scrollView.bounds;
}

- (void)setupBlurredHeaderFooter
{
    const CGFloat footerHeight = self.footerContainerView.frame.size.height;
    [self setupScrollViewGradientMask];

#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 260000
    if (@available(macOS 26.0, *)) {
        [self.bottomButtonsSeparator removeFromSuperview];

        NSGlassEffectView * const glassFooterView = [[NSGlassEffectView alloc] init];
        glassFooterView.translatesAutoresizingMaskIntoConstraints = NO;
        glassFooterView.contentView = self.buttonStack;
        glassFooterView.cornerRadius = CGFLOAT_MAX;

        self.footerContainerView.subviews = @[glassFooterView];
        self.footerContainerView.clipsToBounds = NO;
        [glassFooterView applyConstraintsToFillSuperview];

        self.buttonStack.edgeInsets = NSEdgeInsetsMake(
            VLCUIUnits.mediumSpacing,
            VLCUIUnits.largeSpacing,
            VLCUIUnits.mediumSpacing,
            VLCUIUnits.largeSpacing
        );

        self.scrollViewDefaultBottomConstraint.active = NO;
        self.footerContainerViewDefaultBottomConstraint.active = NO;
        self.footerContainerViewLeadingConstraint.constant = VLCUIUnits.largeSpacing;
        self.footerContainerViewTrailingConstraint.constant = VLCUIUnits.largeSpacing;

        NSLayoutConstraint * const footerBottomConstraint =
            [self.buttonStack.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor
                                                          constant:-VLCUIUnits.largeSpacing];

        const CGFloat footerTopLine = footerHeight + -footerBottomConstraint.constant + VLCUIUnits.smallSpacing;

        [NSLayoutConstraint activateConstraints:@[
            [self.scrollView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
            [self.dragDropView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor
                                                           constant:-footerTopLine],
            footerBottomConstraint
        ]];

        self.scrollView.automaticallyAdjustsContentInsets = NO;
        self.scrollView.contentInsets = NSEdgeInsetsMake(0, 0, footerTopLine, 0);
    } else 
#endif
    if (@available(macOS 10.14, *)) {
        NSVisualEffectView * const footerBlurView = [[NSVisualEffectView alloc] initWithFrame:self.footerContainerView.bounds];
        footerBlurView.translatesAutoresizingMaskIntoConstraints = NO;
        footerBlurView.material = NSVisualEffectMaterialHeaderView;
        footerBlurView.blendingMode = NSVisualEffectBlendingModeWithinWindow;

        NSMutableArray<NSLayoutConstraint *> * const constraintsToDeactivate = [NSMutableArray array];
        for (NSLayoutConstraint * const constraint in self.footerContainerView.constraints) {
            if (constraint.firstItem == self.buttonStack || constraint.secondItem == self.buttonStack) {
                [constraintsToDeactivate addObject:constraint];
            }
        }
        [NSLayoutConstraint deactivateConstraints:constraintsToDeactivate];

        [self.footerContainerView addSubview:footerBlurView];
        [footerBlurView applyConstraintsToFillSuperview];
        [footerBlurView addSubview:self.buttonStack];
        [self.buttonStack applyConstraintsToFillSuperview];

        self.buttonStack.edgeInsets = NSEdgeInsetsMake(
            VLCUIUnits.mediumSpacing,
            VLCUIUnits.largeSpacing,
            VLCUIUnits.mediumSpacing,
            VLCUIUnits.largeSpacing
        );

        self.scrollViewDefaultBottomConstraint.active = NO;

        [NSLayoutConstraint activateConstraints:@[
            [self.scrollView.bottomAnchor constraintEqualToAnchor:self.footerContainerView.bottomAnchor]
        ]];

        self.scrollView.automaticallyAdjustsContentInsets = NO;
        self.scrollView.contentInsets = NSEdgeInsetsMake(0, 0, footerHeight, 0);
    }
}

- (void)setupHeader
{
    NSTextField * const label = [NSTextField defaultLabelWithString:_NS("Play Queue")];
    label.font = NSFont.VLCLibrarySubsectionHeaderFont;
    label.textColor = NSColor.headerTextColor;
    [self.view addSubview:label];

    VLCRoundedCornerTextField * const counter = [[VLCRoundedCornerTextField alloc] init];
    counter.useStrongRounding = YES;
    counter.translatesAutoresizingMaskIntoConstraints = NO;
    [counter setContentCompressionResistancePriority:NSLayoutPriorityRequired
                                      forOrientation:NSLayoutConstraintOrientationHorizontal];
    [self.view addSubview:counter];
    self.dataSource.counterTextField = counter;

    _headerTopConstraint = [label.topAnchor constraintEqualToAnchor:self.view.topAnchor
                                                           constant:self.headerTopInset];
    [NSLayoutConstraint activateConstraints:@[
        _headerTopConstraint,
        [label.leadingAnchor constraintEqualToAnchor:self.titleSeparator.leadingAnchor],
        [label.bottomAnchor constraintEqualToAnchor:self.titleSeparator.topAnchor constant:-VLCUIUnits.smallSpacing],
        [counter.centerYAnchor constraintEqualToAnchor:label.centerYAnchor],
        [counter.leadingAnchor constraintGreaterThanOrEqualToAnchor:label.trailingAnchor constant:VLCUIUnits.smallSpacing],
        [counter.trailingAnchor constraintEqualToAnchor:self.titleSeparator.trailingAnchor]
    ]];
}

- (CGFloat)headerTopInset
{
    if (self.mainVideoModeEnabled) {
        return VLCUIUnits.smallSpacing;
    }
    if (@available(macOS 11.0, *)) {
        return VLCUIUnits.smallSpacing + VLCUIUnits.libraryWindowContentSafeTopInset;
    }
    const BOOL fullSize = (_libraryWindow.styleMask & NSWindowStyleMaskFullSizeContentView) != 0;
    return VLCUIUnits.smallSpacing + (fullSize ? _libraryWindow.titlebarHeight : 0);
}

- (void)setMainVideoModeEnabled:(BOOL)mainVideoModeEnabled
{
    _mainVideoModeEnabled = mainVideoModeEnabled;
    _headerTopConstraint.constant = self.headerTopInset;
}

- (void)observeValueForKeyPath:(NSString *)keyPath
                      ofObject:(id)object
                        change:(NSDictionary<NSKeyValueChangeKey, id> *)change
                       context:(void *)context
{
    if (object == NSApp && [keyPath isEqualToString:@"effectiveAppearance"]) {
        [self updateSeparatorColors:change[NSKeyValueChangeNewKey]];
    } else {
        [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
    }
}

- (void)updateSeparatorColors:(NSAppearance *)appearance
{
    NSColor * const color = appearance.shouldShowDarkAppearance
        ? NSColor.VLClibrarySeparatorDarkColor
        : NSColor.VLClibrarySeparatorLightColor;
    self.titleSeparator.borderColor = color;
    self.bottomButtonsSeparator.borderColor = color;
}

#pragma mark - table view interaction

- (IBAction)tableDoubleClickAction:(id)sender
{
    const NSInteger selectedRow = self.tableView.selectedRow;
    if (selectedRow == -1) {
        return;
    }
    [VLCMain.sharedInstance.playQueueController playItemAtIndex:selectedRow];
}

#pragma mark - open media handling

- (IBAction)openMedia:(id)sender
{
    [VLCMain.sharedInstance.open openFileGeneric];
}

#pragma mark - playmode state display and interaction

- (IBAction)shuffleAction:(id)sender
{
    if (_playQueueController.playbackOrder == VLC_PLAYLIST_PLAYBACK_ORDER_NORMAL) {
        _playQueueController.playbackOrder = VLC_PLAYLIST_PLAYBACK_ORDER_RANDOM;
    } else {
        _playQueueController.playbackOrder = VLC_PLAYLIST_PLAYBACK_ORDER_NORMAL;
    }
}

- (void)shuffleStateUpdated:(NSNotification *)aNotification
{
    if (@available(macOS 11.0, *)) {
        self.shuffleButton.image = [NSImage imageWithSystemSymbolName:@"shuffle"
                                             accessibilityDescription:@"Shuffle"];
        self.shuffleButton.contentTintColor =
            self.playQueueController.playbackOrder == VLC_PLAYLIST_PLAYBACK_ORDER_NORMAL ?
                nil : NSColor.VLCAccentColor;
    } else {
        self.shuffleButton.image =
            self.playQueueController.playbackOrder == VLC_PLAYLIST_PLAYBACK_ORDER_NORMAL ?
                NSImage.VLCShuffleOffImage :
                [NSImage.VLCShuffleOnImage imageTintedWithColor:NSColor.VLCAccentColor];
    }
}

- (IBAction)repeatAction:(id)sender
{
    const enum vlc_playlist_playback_repeat repeatState = self.playQueueController.playbackRepeat;
    switch (repeatState) {
        case VLC_PLAYLIST_PLAYBACK_REPEAT_ALL:
            self.playQueueController.playbackRepeat = VLC_PLAYLIST_PLAYBACK_REPEAT_NONE;
            break;
        case VLC_PLAYLIST_PLAYBACK_REPEAT_CURRENT:
            self.playQueueController.playbackRepeat = VLC_PLAYLIST_PLAYBACK_REPEAT_ALL;
            break;
        default:
            self.playQueueController.playbackRepeat = VLC_PLAYLIST_PLAYBACK_REPEAT_CURRENT;
            break;
    }
}

- (void)repeatStateUpdated:(NSNotification *)aNotification
{
    const enum vlc_playlist_playback_repeat repeatState = self.playQueueController.playbackRepeat;

    if (@available(macOS 11.0, *)) {
        switch (repeatState) {
            case VLC_PLAYLIST_PLAYBACK_REPEAT_CURRENT:
                self.repeatButton.image = [NSImage imageWithSystemSymbolName:@"repeat.1"
                                                    accessibilityDescription:@"Repeat current"];
                self.repeatButton.contentTintColor = NSColor.VLCAccentColor;
                break;
            case VLC_PLAYLIST_PLAYBACK_REPEAT_ALL:
                self.repeatButton.image = [NSImage imageWithSystemSymbolName:@"repeat"
                                                    accessibilityDescription:@"Repeat"];
                self.repeatButton.contentTintColor = NSColor.VLCAccentColor;
                break;
            default:
                self.repeatButton.image = [NSImage imageWithSystemSymbolName:@"repeat"
                                                    accessibilityDescription:@"Repeat"];
                self.repeatButton.contentTintColor = nil;
                break;
        }
    } else {
        switch (repeatState) {
            case VLC_PLAYLIST_PLAYBACK_REPEAT_ALL:
                self.repeatButton.image =
                    [NSImage.VLCRepeatAllImage imageTintedWithColor:NSColor.VLCAccentColor];
                break;
            case VLC_PLAYLIST_PLAYBACK_REPEAT_CURRENT:
                self.repeatButton.image =
                    [NSImage.VLCRepeatOneImage imageTintedWithColor:NSColor.VLCAccentColor];
                break;
            default:
                self.repeatButton.image = NSImage.VLCRepeatOffImage;
                break;
        }
    }
}

- (IBAction)sortPlayQueue:(id)sender
{
    if (!self.sortingMenuController) {
        _sortingMenuController = [[VLCPlayQueueSortingMenuController alloc] init];
    }
    [NSMenu popUpContextMenu:self.sortingMenuController.playQueueSortingMenu
                   withEvent:NSApp.currentEvent
                     forView:sender];
}

- (IBAction)clearPlayQueue:(id)sender
{
    [self.playQueueController clearPlayQueue];
}

@end
