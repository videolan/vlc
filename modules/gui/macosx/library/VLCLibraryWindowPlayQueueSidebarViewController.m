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

#import "extensions/NSColor+VLCAdditions.h"
#import "extensions/NSFont+VLCAdditions.h"
#import "extensions/NSImage+VLCAdditions.h"
#import "extensions/NSString+Helpers.h"
#import "extensions/NSView+VLCAdditions.h"

#import "library/VLCLibraryWindow.h"

#import "main/VLCMain.h"

#import "playqueue/VLCPlayQueueController.h"
#import "playqueue/VLCPlayQueueDataSource.h"
#import "playqueue/VLCPlayQueueSortingMenuController.h"

#import "views/VLCDragDropView.h"
#import "views/VLCUIUnits.h"
#import "views/VLCVisualEffectView.h"

#import "windows/VLCOpenWindowController.h"

@interface VLCLibraryWindowPlayQueueSidebarViewController ()

@property (readonly) VLCPlayQueueController *playQueueController;
@property (strong) IBOutlet VLCPlayQueueDataSource *dataSource;
@property (weak) IBOutlet NSTextField *titleLabel;
@property (weak) IBOutlet NSLayoutConstraint *headerTopConstraint;
@property (weak) IBOutlet NSScrollView *scrollView;
@property (weak) IBOutlet VLCDragDropView *dragDropView;
@property (weak) IBOutlet NSButton *openMediaButton;
@property (weak) IBOutlet VLCVisualEffectView *footerView;
@property (weak) IBOutlet NSBox *footerSeparator;
@property (weak) IBOutlet NSLayoutConstraint *footerLeadingConstraint;
@property (weak) IBOutlet NSLayoutConstraint *footerBottomConstraint;
@property (strong) IBOutlet NSStackView *buttonStack;
@property (weak) IBOutlet NSButton *repeatButton;
@property (weak) IBOutlet NSButton *shuffleButton;
@property (weak) IBOutlet NSButton *sortButton;
@property (weak) IBOutlet NSButton *clearButton;

@end

@implementation VLCLibraryWindowPlayQueueSidebarViewController
{
    __weak VLCLibraryWindow *_libraryWindow;
    VLCPlayQueueSortingMenuController *_sortingMenuController;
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

    _playQueueController = VLCMain.sharedInstance.playQueueController;
    [self.dataSource connectToPlayQueueController:_playQueueController];
    self.dragDropView.dropTarget = _libraryWindow;

    self.titleLabel.stringValue = _NS("Play Queue");
    self.titleLabel.font = NSFont.VLCLibrarySubsectionHeaderFont;
    self.openMediaButton.title = _NS("Open media...");
    [self updateHeaderInset];
    [self setupFooter];
    [self setupScrollViewGradientMask];

    self.shuffleButton.toolTip = _NS("Shuffle");
    self.repeatButton.toolTip = _NS("Repeat");
    self.sortButton.toolTip = _NS("Sort Play Queue");
    self.clearButton.toolTip = _NS("Clear Play Queue");

    [self updatePlaybackModeButtons:nil];
    NSNotificationCenter * const center = NSNotificationCenter.defaultCenter;
    for (NSNotificationName name in @[VLCPlaybackOrderChanged, VLCPlaybackRepeatChanged]) {
        [center addObserver:self
                   selector:@selector(updatePlaybackModeButtons:)
                       name:name
                     object:_playQueueController];
    }
}

- (void)setMainVideoModeEnabled:(BOOL)mainVideoModeEnabled
{
    _mainVideoModeEnabled = mainVideoModeEnabled;
    [self updateHeaderInset];
}

- (void)updateHeaderInset
{
    const CGFloat inset = self.mainVideoModeEnabled ? 0 : VLCUIUnits.libraryWindowContentSafeTopInset;
    self.headerTopConstraint.constant = inset + VLCUIUnits.smallSpacing;
}

- (void)setupFooter
{
    const BOOL glass = self.footerView.usesGlassEffect;
    const CGFloat margin = glass ? VLCUIUnits.largeSpacing : 0;
    self.footerLeadingConstraint.constant = margin;
    self.footerBottomConstraint.constant = margin;
    self.footerSeparator.hidden = glass;
    if (glass) {
        self.footerView.cornerRadius = CGFLOAT_MAX;
    } else if (@available(macOS 10.14, *)) {
        self.footerView.material = NSVisualEffectMaterialHeaderView;
    }

    [self.footerView.contentView addSubview:self.buttonStack];
    [self.buttonStack applyConstraintsToFillSuperview];
    const CGFloat vertical = VLCUIUnits.mediumSpacing;
    const CGFloat horizontal = VLCUIUnits.largeSpacing;
    self.buttonStack.edgeInsets = NSEdgeInsetsMake(vertical, horizontal, vertical, horizontal);

    const CGFloat inset = NSHeight(self.footerView.frame) + margin + (glass ? VLCUIUnits.smallSpacing : 0);
    self.scrollView.automaticallyAdjustsContentInsets = NO;
    self.scrollView.contentInsets = NSEdgeInsetsMake(0, 0, inset, 0);
}

- (void)setupScrollViewGradientMask
{
    _scrollViewGradientMask = [CAGradientLayer layer];
    _scrollViewGradientMask.colors = @[
        (__bridge id)NSColor.clearColor.CGColor,
        (__bridge id)NSColor.whiteColor.CGColor
    ];
    self.scrollView.wantsLayer = YES;
    self.scrollView.layer.mask = _scrollViewGradientMask;
}

- (void)viewDidLayout
{
    [super viewDidLayout];
    const NSRect bounds = self.scrollView.bounds;
    if (NSHeight(bounds) > 0) {
        _scrollViewGradientMask.frame = bounds;
        _scrollViewGradientMask.locations = @[@0, @(VLCUIUnits.mediumSpacing / NSHeight(bounds))];
    }
}

- (IBAction)tableDoubleClickAction:(NSTableView *)sender
{
    if (sender.selectedRow >= 0) {
        [_playQueueController playItemAtIndex:sender.selectedRow];
    }
}

- (IBAction)openMedia:(id)sender
{
    [VLCMain.sharedInstance.open openFileGeneric];
}

- (IBAction)shuffleAction:(id)sender
{
    [_playQueueController toggleShuffle];
}

- (IBAction)repeatAction:(id)sender
{
    [_playQueueController cycleRepeatMode];
}

- (void)updatePlaybackModeButtons:(NSNotification *)notification
{
    const BOOL shuffle = _playQueueController.playbackOrder == VLC_PLAYLIST_PLAYBACK_ORDER_RANDOM;
    const enum vlc_playlist_playback_repeat repeat = _playQueueController.playbackRepeat;
    const BOOL repeatOne = repeat == VLC_PLAYLIST_PLAYBACK_REPEAT_CURRENT;
    const BOOL repeating = repeat != VLC_PLAYLIST_PLAYBACK_REPEAT_NONE;
    if (@available(macOS 11.0, *)) {
        self.shuffleButton.image = [NSImage imageWithSystemSymbolName:@"shuffle"
                                             accessibilityDescription:self.shuffleButton.toolTip];
        self.shuffleButton.contentTintColor = shuffle ? NSColor.VLCAccentColor : nil;
        self.repeatButton.image = [NSImage imageWithSystemSymbolName:repeatOne ? @"repeat.1" : @"repeat"
                                            accessibilityDescription:repeatOne ? _NS("Repeat One") : self.repeatButton.toolTip];
        self.repeatButton.contentTintColor = repeating ? NSColor.VLCAccentColor : nil;
    } else {
        self.shuffleButton.image = shuffle
            ? [NSImage.VLCShuffleOnImage imageTintedWithColor:NSColor.VLCAccentColor]
            : NSImage.VLCShuffleOffImage;
        NSImage * const repeatImage = repeatOne ? NSImage.VLCRepeatOneImage : NSImage.VLCRepeatAllImage;
        self.repeatButton.image = repeating
            ? [repeatImage imageTintedWithColor:NSColor.VLCAccentColor]
            : NSImage.VLCRepeatOffImage;
    }
}

- (IBAction)sortPlayQueue:(id)sender
{
    if (!_sortingMenuController) {
        _sortingMenuController = [[VLCPlayQueueSortingMenuController alloc] init];
    }
    [NSMenu popUpContextMenu:_sortingMenuController.playQueueSortingMenu
                   withEvent:NSApp.currentEvent
                     forView:sender];
}

- (IBAction)clearPlayQueue:(id)sender
{
    [_playQueueController clearPlayQueue];
}

@end
