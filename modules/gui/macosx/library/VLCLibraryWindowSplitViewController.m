/*****************************************************************************
 * VLCLibraryWindowSplitViewManager.h: MacOS X interface module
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

#import "VLCLibraryWindowSplitViewController.h"

#import "library/VLCLibraryWindow.h"
#import "library/VLCLibraryWindowNavigationSidebarViewController.h"
#import "library/VLCLibraryWindowPlayQueueSidebarViewController.h"

#import "main/CompatibilityFixes.h"

#import "views/VLCBottomBarView.h"
#import "views/VLCUIUnits.h"

#import "windows/controlsbar/VLCMainWindowControlsBar.h"

#import "windows/video/VLCMainVideoViewController.h"

static const CGFloat VLCSidebarPreferredThicknessFraction = 0.2;

@interface VLCLibraryPresentationView : NSView
@property (nonatomic) BOOL underlapsNavigationSidebar;
@property (readonly, strong) NSView *contentView;
- (instancetype)initWithContentView:(NSView *)contentView;
@end

@implementation VLCLibraryPresentationView

- (instancetype)initWithContentView:(NSView *)contentView
{
    self = [super initWithFrame:contentView.frame];
    if (self) {
        _contentView = contentView;
        self.autoresizesSubviews = NO;
        contentView.translatesAutoresizingMaskIntoConstraints = YES;
        contentView.autoresizingMask = NSViewNotSizable;
        contentView.clipsToBounds = YES;
        [self addSubview:contentView];
    }
    return self;
}

- (void)setUnderlapsNavigationSidebar:(BOOL)underlaps
{
    if (_underlapsNavigationSidebar == underlaps) {
        return;
    }
    _underlapsNavigationSidebar = underlaps;
    self.needsLayout = YES;
}

- (void)layout
{
    [super layout];
    NSRect frame = self.bounds;
    if (@available(macOS 26.0, *)) {
        if (!self.underlapsNavigationSidebar) {
            const NSRect safeArea = self.safeAreaRect;
            frame.origin.x = NSMinX(safeArea);
            frame.size.width = NSWidth(safeArea);
        }
    }
    // Keep legacy split and scroll view sizing independent of the window's
    // constraint graph while switching between full-width and inset content.
    if (!NSEqualRects(self.contentView.frame, frame)) {
        self.contentView.frame = frame;
    }
}

@end

@interface VLCLibraryWindowSplitViewController ()

@property (weak) IBOutlet VLCLibraryWindow *libraryWindow;

@end

@implementation VLCLibraryWindowSplitViewController
{
    NSSplitViewItem *_navSidebarItem;
    NSSplitViewItem *_playQueueSidebarItem;
    VLCLibraryWindowPlayQueueSidebarViewController *_playQueueSidebarViewController;
    VLCLibraryPresentationView *_libraryPresentationView;
    BOOL _priorNavSidebarCollapsedState;
}

- (void)viewDidLoad
{
    [super viewDidLoad];

    self.splitView.wantsLayer = YES;
    _navSidebarViewController =
        [[VLCLibraryWindowNavigationSidebarViewController alloc] initWithLibraryWindow:self.libraryWindow];
    _navSidebarItem = [NSSplitViewItem sidebarWithViewController:_navSidebarViewController];
    _navSidebarItem.preferredThicknessFraction = VLCSidebarPreferredThicknessFraction;
    _navSidebarItem.minimumThickness = VLCUIUnits.libraryWindowNavSidebarMinWidth;
    _navSidebarItem.maximumThickness = VLCUIUnits.libraryWindowNavSidebarMaxWidth;
    if (@available(macOS 11.0, *)) {
        _navSidebarItem.allowsFullHeightLayout = YES;
    }

    NSViewController * const libraryController = [[NSViewController alloc] init];
    NSView * const targetView = self.libraryWindow.libraryTargetView;
    if (@available(macOS 26.0, *)) {
        _libraryPresentationView = [[VLCLibraryPresentationView alloc] initWithContentView:targetView];
        _libraryPresentationView.underlapsNavigationSidebar = self.libraryContentUnderlapsNavigationSidebar;
        libraryController.view = _libraryPresentationView;
    } else {
        libraryController.view = targetView;
    }
    NSSplitViewItem * const libraryItem = [NSSplitViewItem splitViewItemWithViewController:libraryController];
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 260000
    if (@available(macOS 26.0, *)) {
        // AppKit retains the expanded frame after this flag is turned off.
        // Configure it once and let the presentation view control underlap.
        libraryItem.automaticallyAdjustsSafeAreaInsets = YES;
    }
#endif

    _playQueueSidebarViewController =
        [[VLCLibraryWindowPlayQueueSidebarViewController alloc] initWithLibraryWindow:self.libraryWindow];
    _playQueueSidebarItem = [NSSplitViewItem splitViewItemWithViewController:_playQueueSidebarViewController];
    _playQueueSidebarItem.preferredThicknessFraction = VLCSidebarPreferredThicknessFraction;
    _playQueueSidebarItem.minimumThickness = VLCUIUnits.libraryWindowPlayQueueSidebarMinWidth;
    _playQueueSidebarItem.maximumThickness = VLCUIUnits.libraryWindowPlayQueueSidebarMaxWidth;
    _playQueueSidebarItem.canCollapse = YES;
    _playQueueSidebarItem.collapseBehavior = NSSplitViewItemCollapseBehaviorPreferResizingSiblingsWithFixedSplitView;

    self.splitViewItems = @[_navSidebarItem, libraryItem, _playQueueSidebarItem];
    [self constrainBottomBarToView:libraryController.view];
    [NSNotificationCenter.defaultCenter addObserver:self
                                           selector:@selector(splitViewLayoutChanged:)
                                               name:NSSplitViewDidResizeSubviewsNotification
                                             object:self.splitView];
    [self updatePlayQueueButtons];
}

- (void)constrainBottomBarToView:(NSView *)view
{
    VLCBottomBarView * const bottomBarView = self.libraryWindow.controlsBar.bottomBarView;
    bottomBarView.translatesAutoresizingMaskIntoConstraints = NO;
    NSLayoutXAxisAnchor *leadingAnchor = view.leadingAnchor;
    NSLayoutXAxisAnchor *trailingAnchor = view.trailingAnchor;
    if (@available(macOS 26.0, *)) {
        leadingAnchor = view.safeAreaLayoutGuide.leadingAnchor;
        trailingAnchor = view.safeAreaLayoutGuide.trailingAnchor;
    }
    [NSLayoutConstraint activateConstraints:@[
        [bottomBarView.leadingAnchor constraintEqualToAnchor:leadingAnchor
                                                    constant:VLCUIUnits.largeSpacing * 2],
        [bottomBarView.trailingAnchor constraintEqualToAnchor:trailingAnchor
                                                     constant:-(VLCUIUnits.largeSpacing * 2)],
    ]];
}

- (void)setLibraryContentUnderlapsNavigationSidebar:(BOOL)underlaps
{
    _libraryContentUnderlapsNavigationSidebar = underlaps;
    _libraryPresentationView.underlapsNavigationSidebar = underlaps;
}

- (void)splitViewLayoutChanged:(NSNotification *)notification
{
    _libraryPresentationView.needsLayout = YES;
    [self updatePlayQueueButtons];
}

- (void)updatePlayQueueButtons
{
    const NSControlStateValue state = self.playQueueVisible ? NSControlStateValueOn : NSControlStateValueOff;
    self.libraryWindow.playQueueToggle.state = state;
    self.libraryWindow.videoViewController.playQueueButton.state = state;
}

- (IBAction)toggleNavigationSidebar:(id)sender
{
    if (!self.mainVideoModeEnabled) {
        _navSidebarItem.animator.collapsed = !_navSidebarItem.isCollapsed;
    }
}

- (BOOL)playQueueVisible
{
    return !_playQueueSidebarItem.isCollapsed;
}

- (void)setPlayQueueVisible:(BOOL)visible
{
    _playQueueSidebarItem.animator.collapsed = !visible;
}

- (IBAction)togglePlayQueueSidebar:(id)sender
{
    self.playQueueVisible = !self.playQueueVisible;
}

- (void)setMainVideoModeEnabled:(BOOL)mainVideoModeEnabled
{
    if (self.mainVideoModeEnabled == mainVideoModeEnabled) {
        return;
    } else if (mainVideoModeEnabled) {
        _priorNavSidebarCollapsedState = _navSidebarItem.isCollapsed;
        _navSidebarItem.collapsed = YES;
    } else {
        _navSidebarItem.collapsed = _priorNavSidebarCollapsedState;
    }

    _mainVideoModeEnabled = mainVideoModeEnabled;
    _playQueueSidebarViewController.mainVideoModeEnabled = mainVideoModeEnabled;
}

- (BOOL)splitView:(NSSplitView *)splitView canCollapseSubview:(NSView *)subview
{
    return subview != self.navSidebarViewController.view
           || !self.mainVideoModeEnabled
           || [super splitView:splitView canCollapseSubview:subview];
}

@end
