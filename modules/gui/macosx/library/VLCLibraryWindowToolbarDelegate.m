/*****************************************************************************
 * VLCLibraryWindowToolbarDelegate.m: MacOS X interface module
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

#import "VLCLibraryWindowToolbarDelegate.h"

#import "extensions/NSAnimationContext+VLCAdditions.h"
#import "extensions/NSString+Helpers.h"

#import "library/VLCLibraryController.h"
#import "library/VLCLibraryPage.h"
#import "library/VLCLibraryWindow.h"
#import "library/VLCLibraryWindowSidebarRootViewController.h"
#import "library/VLCLibraryWindowSplitViewController.h"

#import "main/VLCMain.h"

#import "menus/VLCMainMenu.h"
#import "menus/renderers/VLCRendererMenuController.h"

#import "views/VLCUIUnits.h"

NSString * const VLCLibraryWindowTrackingSeparatorToolbarItemIdentifier = 
    @"VLCLibraryWindowTrackingSeparatorToolbarItemIdentifier";

static NSString * const VLCLibraryWindowClearHistoryToolbarItemIdentifier =
    @"VLCLibraryWindowClearHistoryToolbarItemIdentifier";

static NSString * const VLCLibraryWindowSectionTitleToolbarItemIdentifier =
    @"VLCLibraryWindowSectionTitleToolbarItemIdentifier";

static CGFloat ViewTopInWindow(NSView *view)
{
    const NSRect bounds = view.bounds;
    const CGFloat top = view.isFlipped ? NSMinY(bounds) : NSMaxY(bounds);
    return [view convertPoint:NSMakePoint(NSMinX(bounds), top) toView:nil].y;
}

static BOOL IsContentScrolled(NSView *view)
{
    if (view.hidden) {
        return NO;
    }

    if ([view isKindOfClass:NSScrollView.class]) {
        NSScrollView * const scrollView = (NSScrollView *)view;
        NSView * const documentView = scrollView.documentView;
        if (documentView == nil || documentView.hidden) {
            return NO;
        }

        NSClipView * const clipView = scrollView.contentView;
        const CGFloat documentTop = ViewTopInWindow(documentView);
        const CGFloat restingTop = ViewTopInWindow(clipView) - clipView.contentInsets.top;
        return documentTop > restingTop;
    }

    for (NSView * const subview in view.subviews) {
        if (IsContentScrolled(subview)) {
            return YES;
        }
    }
    return NO;
}

@implementation VLCLibraryWindowToolbarDelegate
{
    NSToolbarItem *_clearHistoryToolbarItem;
    NSToolbarItem *_sectionTitleToolbarItem;
    VLCLibraryPage *_sectionPage;
    NSString *_sectionTitle;
    NSUInteger _sectionTitleAnimationGeneration;
    BOOL _sectionTitleVisible;
}

#pragma mark - XIB handling

- (void)awakeFromNib
{
    self.toolbar.allowsUserCustomization = NO;
    
    if (@available(macOS 11.0, *)) {
        const NSInteger navSidebarToggleToolbarItemIndex = 
            [self.toolbar.items indexOfObject:self.toggleNavSidebarToolbarItem];

        NSAssert(navSidebarToggleToolbarItemIndex != NSNotFound,
                 @"Could not find navigation sidebar toggle toolbar item!");

        const NSInteger trackingSeparatorItemIndex = navSidebarToggleToolbarItemIndex + 1;
        [self.toolbar 
            insertItemWithItemIdentifier:VLCLibraryWindowTrackingSeparatorToolbarItemIdentifier
                                 atIndex:trackingSeparatorItemIndex];
        _trackingSeparatorToolbarItem =
            [self.toolbar.items objectAtIndex:trackingSeparatorItemIndex];
    }

    NSNotificationCenter * const notificationCenter = NSNotificationCenter.defaultCenter;
    [notificationCenter addObserver:self
                           selector:@selector(renderersChanged:)
                               name:VLCRendererAddedNotification
                             object:nil];
    [notificationCenter addObserver:self
                           selector:@selector(renderersChanged:)
                               name:VLCRendererRemovedNotification
                             object:nil];
    [notificationCenter addObserver:self
                           selector:@selector(scrollBoundsChanged:)
                               name:NSViewBoundsDidChangeNotification
                             object:nil];

    self.libraryViewModeToolbarItem.toolTip = _NS("Grid View or List View");
    self.sortOrderToolbarItem.toolTip = _NS("Select Sorting Mode");
    self.togglePlayQueueToolbarItem.toolTip = _NS("Toggle Play Queue");

    self.vlcIconToolbarItem.minSize = NSMakeSize(18, 18);
    self.vlcIconToolbarItem.maxSize = NSMakeSize(18, 18);

    NSImageView * const vlcIconImageView = [[NSImageView alloc] initWithFrame:NSZeroRect];
    vlcIconImageView.image = NSApp.applicationIconImage;
    self.vlcIconToolbarItem.view = vlcIconImageView;;

    // Hide renderers toolbar item at first. Start discoveries and wait for notifications about
    // renderers being added or removed to keep hidden or show depending on outcome
    [self hideToolbarItem:self.renderersToolbarItem];
    [VLCMain.sharedInstance.mainMenu.rendererMenuController startRendererDiscoveries];

    [self updatePlayqueueToggleState];
}

#pragma mark - toolbar delegate methods

- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar
     itemForItemIdentifier:(NSToolbarItemIdentifier)itemIdentifier
 willBeInsertedIntoToolbar:(BOOL)flag
{
    if ([itemIdentifier isEqualToString:VLCLibraryWindowClearHistoryToolbarItemIdentifier]) {
        return [self clearHistoryToolbarItem];
    }
    if ([itemIdentifier isEqualToString:VLCLibraryWindowSectionTitleToolbarItemIdentifier]) {
        return _sectionTitleToolbarItem;
    }
    if ([itemIdentifier isEqualToString:VLCLibraryWindowTrackingSeparatorToolbarItemIdentifier]) {
        if (@available(macOS 11.0, *)) {
            return [NSTrackingSeparatorToolbarItem
                    trackingSeparatorToolbarItemWithIdentifier:itemIdentifier
                                                     splitView:self.libraryWindow.mainSplitView
                                                  dividerIndex:VLCLibraryWindowNavigationSidebarSplitViewDividerIndex];
        }
    }

    return nil;
}

#pragma mark - section title

- (void)updateSectionTitle:(NSString *)title page:(VLCLibraryPage *)page
{
    if (page.view != _sectionPage.view) {
        [self hideSectionTitleImmediately];
    }
    _sectionTitle = [title copy];
    _sectionPage = page;
    [self updateSectionTitleVisibility];

    if (page != nil) {
        // Some sections select their visible scroll view after installing the page.
        dispatch_async(dispatch_get_main_queue(), ^{
            [self updateSectionTitleVisibility];
        });
    }
}

- (void)scrollBoundsChanged:(NSNotification *)notification
{
    NSView * const view = notification.object;
    NSView * const contentView = _sectionPage.view;
    if (contentView != nil &&
        [view isKindOfClass:NSClipView.class] &&
        [view isDescendantOf:contentView]) {
        [self updateSectionTitleVisibility];
    }
}

- (void)hideSectionTitleImmediately
{
    _sectionTitleVisible = NO;
    ++_sectionTitleAnimationGeneration;
    if (_sectionTitleToolbarItem != nil) {
        [self hideToolbarItem:_sectionTitleToolbarItem];
    }
}

- (void)setSectionTitleVisible:(BOOL)visible
{
    if (_sectionTitleVisible == visible) {
        return;
    }

    _sectionTitleVisible = visible;
    const NSUInteger generation = ++_sectionTitleAnimationGeneration;
    NSToolbarItem * const item = _sectionTitleToolbarItem;
    [NSAnimationContext runAnimationRespectingPreferencesWithDuration:VLCUIUnits.controlsFadeAnimationDuration
                                                              changes:^(NSAnimationContext * const __unused context) {
        item.view.animator.alphaValue = visible ? 1. : 0.;
    }
                                                    completionHandler:^{
        if (!visible && generation == self->_sectionTitleAnimationGeneration) {
            [self hideToolbarItem:item];
        }
    }];
}

- (void)updateSectionTitleVisibility
{
    NSView * const contentView = _sectionPage.view;
    VLCLibraryWindow * const window = self.libraryWindow;
    if (contentView == nil ||
        contentView.window != window ||
        _sectionTitle.length == 0) {
        [self hideSectionTitleImmediately];
        return;
    }
    if (_sectionPage.showsPageTitle && !IsContentScrolled(contentView)) {
        [self setSectionTitleVisible:NO];
        return;
    }

    if (![_sectionTitleToolbarItem.label isEqualToString:_sectionTitle]) {
        // AppKit caches the custom view's width when it inserts a toolbar item.
        [self hideSectionTitleImmediately];
        _sectionTitleToolbarItem =
            [[NSToolbarItem alloc] initWithItemIdentifier:VLCLibraryWindowSectionTitleToolbarItemIdentifier];
        _sectionTitleToolbarItem.visibilityPriority = NSToolbarItemVisibilityPriorityLow;
        _sectionTitleToolbarItem.label = _sectionTitle;

        NSTextField * const label = [NSTextField labelWithString:_sectionTitle];
        label.font = [NSFont systemFontOfSize:NSFont.systemFontSize weight:NSFontWeightSemibold];
        label.lineBreakMode = NSLineBreakByTruncatingTail;
        label.maximumNumberOfLines = 1;
        label.translatesAutoresizingMaskIntoConstraints = NO;
        NSSize size = label.intrinsicContentSize;
        size.width = MIN(size.width, VLCUIUnits.libraryToolbarSectionTitleMaximumWidth);

        const CGFloat leadingSpacing = VLCUIUnits.largeSpacing;
        NSView * const titleView = [[NSView alloc] initWithFrame:NSMakeRect(0., 0., size.width + leadingSpacing, size.height)];
        titleView.translatesAutoresizingMaskIntoConstraints = NO;
        titleView.wantsLayer = YES;
        [titleView addSubview:label];
        [NSLayoutConstraint activateConstraints:@[
            [label.leadingAnchor constraintEqualToAnchor:titleView.leadingAnchor constant:leadingSpacing],
            [label.trailingAnchor constraintEqualToAnchor:titleView.trailingAnchor],
            [label.topAnchor constraintEqualToAnchor:titleView.topAnchor],
            [label.bottomAnchor constraintEqualToAnchor:titleView.bottomAnchor],
            [label.widthAnchor constraintEqualToConstant:size.width],
        ]];
        _sectionTitleToolbarItem.view = titleView;
        if (@available(macOS 10.15, *)) {
            _sectionTitleToolbarItem.bordered = NO;
        }
        _sectionTitleToolbarItem.toolTip = _sectionTitle;
    }

    if (![self.toolbar.items containsObject:_sectionTitleToolbarItem]) {
        const NSUInteger index = [self.toolbar.items indexOfObjectPassingTest:^BOOL(NSToolbarItem * const item,
                                                                                    NSUInteger __unused index,
                                                                                    BOOL * __unused stop) {
            return [item.itemIdentifier isEqualToString:NSToolbarFlexibleSpaceItemIdentifier];
        }];
        if (index == NSNotFound) {
            return;
        }
        _sectionTitleToolbarItem.view.alphaValue = 0.;
        [self.toolbar insertItemWithItemIdentifier:VLCLibraryWindowSectionTitleToolbarItemIdentifier
                                           atIndex:index];
    }
    [self setSectionTitleVisible:YES];
}

#pragma mark - clear history toolbar item handling

- (NSToolbarItem *)clearHistoryToolbarItem
{
    if (_clearHistoryToolbarItem == nil) {
        _clearHistoryToolbarItem =
            [[NSToolbarItem alloc] initWithItemIdentifier:VLCLibraryWindowClearHistoryToolbarItemIdentifier];
        NSString * const label = _NS("Clear History");
        _clearHistoryToolbarItem.label = label;
        _clearHistoryToolbarItem.paletteLabel = label;
        NSImage *image = nil;
        if (@available(macOS 11.0, *)) {
            image = [NSImage imageWithSystemSymbolName:@"trash" accessibilityDescription:label];
        }
        if (image == nil) {
            image = [[NSImage imageNamed:NSImageNameTouchBarDeleteTemplate] copy];
            image.accessibilityDescription = label;
        }
        _clearHistoryToolbarItem.image = image;
        if (@available(macOS 10.15, *)) {
            _clearHistoryToolbarItem.bordered = YES;
        }
        _clearHistoryToolbarItem.target = self;
        _clearHistoryToolbarItem.action = @selector(clearHistory:);
        _clearHistoryToolbarItem.toolTip = _NS("Clear playback history");
    }
    return _clearHistoryToolbarItem;
}

- (void)clearHistory:(id)sender
{
    VLCLibraryWindow * const window = self.libraryWindow;
    if (window.librarySegmentType != VLCLibraryHistorySegmentType || window.attachedSheet != nil) {
        return;
    }

    NSAlert * const alert = NSAlert.new;
    alert.messageText = _NS("Clear playback history?");
    alert.informativeText = _NS("This will clear all playback history and reset saved playback positions.");
    alert.alertStyle = NSAlertStyleWarning;
    [alert addButtonWithTitle:_NS("Cancel")];
    NSButton * const clearButton = [alert addButtonWithTitle:_NS("Clear")];
    if (@available(macOS 11.0, *)) {
        clearButton.hasDestructiveAction = YES;
    }
    [alert beginSheetModalForWindow:window completionHandler:^(NSModalResponse response) {
        if (response != NSAlertSecondButtonReturn) {
            return;
        }
        if ([VLCMain.sharedInstance.libraryController clearHistory] != VLC_SUCCESS) {
            NSAlert * const errorAlert = NSAlert.new;
            errorAlert.messageText = _NS("Could not clear playback history");
            errorAlert.alertStyle = NSAlertStyleWarning;
            [errorAlert addButtonWithTitle:_NS("OK")];
            [errorAlert beginSheetModalForWindow:window completionHandler:nil];
        }
    }];
}

#pragma mark - renderers toolbar item handling

- (IBAction)rendererControlAction:(id)sender
{
    [NSMenu popUpContextMenu:VLCMain.sharedInstance.mainMenu.rendererMenu
                   withEvent:NSApp.currentEvent
                     forView:sender];
}

- (void)renderersChanged:(NSNotification *)notification
{
    const NSUInteger rendererCount =
        VLCMain.sharedInstance.mainMenu.rendererMenuController.rendererItems.count;
    const BOOL rendererToolbarItemVisible =
        [self.toolbar.items containsObject:self.renderersToolbarItem];

    if (rendererCount > 0 && !rendererToolbarItemVisible) {
        [self insertToolbarItem:self.renderersToolbarItem
                      inFrontOf:@[self.sortOrderToolbarItem,
                                  self.libraryViewModeToolbarItem,
                                  self.forwardsToolbarItem,
                                  self.backwardsToolbarItem,
                                  self.trackingSeparatorToolbarItem,
                                  self.toggleNavSidebarToolbarItem,
                                  self.vlcIconToolbarItem]];
    } else if (rendererCount == 0 && rendererToolbarItemVisible) {
        [self hideToolbarItem:self.renderersToolbarItem];
    }
}

#pragma mark - play queue toggle toolbar item handling

- (void)updatePlayqueueToggleState
{
    NSView * const multifunctionSidebar =
        self.libraryWindow.splitViewController.multifunctionSidebarViewController.view;
    NSSplitView * const sv = self.libraryWindow.mainSplitView;
    self.libraryWindow.playQueueToggle.state =
        ![sv.arrangedSubviews containsObject:multifunctionSidebar] ||
        [sv isSubviewCollapsed:multifunctionSidebar]
            ? NSControlStateValueOff
            : NSControlStateValueOn;
}

#pragma mark - item visibility handling

- (void)hideToolbarItem:(NSToolbarItem *)toolbarItem
{
    const NSInteger toolbarItemIndex = [self.toolbar.items indexOfObject:toolbarItem];
    if (toolbarItemIndex != NSNotFound) {
        [self.toolbar removeItemAtIndex:toolbarItemIndex];
    }
}

/*
 * Try to insert the toolbar item ahead of a group of possible toolbar items.
 * "items" should contain items sorted from the trailing edge of the toolbar to leading edge.
 * "toolbarItem" will be inserted as close to the trailing edge as possible.
 *
 * If you have: | item1 | item2 | item3 | item4 |
 * and the "items" parameter is an array containing @[item6, item5, item2, item1]
 * then the "toolbarItem" provided to this function will place toolbarItem thus:
 * | item1 | item2 | toolbarItem | item3 | item4 |
*/

- (void)insertToolbarItem:(NSToolbarItem *)toolbarItem inFrontOf:(NSArray<NSToolbarItem *> *)items
{
    NSParameterAssert(toolbarItem != nil);
    NSParameterAssert(items != nil);
    NSParameterAssert(toolbarItem.itemIdentifier.length > 0);

    // Match identifiers because AppKit can copy standard items from their nib templates.
    NSArray<NSToolbarItem *> * const toolbarItems = self.toolbar.items;
    NSMapTable<NSToolbarItemIdentifier, NSNumber *> * const itemIndexMap = [NSMapTable strongToStrongObjectsMapTable];
    for (NSUInteger i = 0; i < toolbarItems.count; i++) {
        [itemIndexMap setObject:@(i) forKey:toolbarItems[i].itemIdentifier];
    }

    NSNumber * const toolbarItemIndexNumber = [itemIndexMap objectForKey:toolbarItem.itemIdentifier];
    if (toolbarItemIndexNumber != nil) {
        return;
    }

    for (NSToolbarItem * const item in items) {
        NSNumber * const itemIndexNumber = [itemIndexMap objectForKey:item.itemIdentifier];
        if (itemIndexNumber != nil) {
            const NSInteger itemIndex = itemIndexNumber.integerValue;
            [self.toolbar insertItemWithItemIdentifier:toolbarItem.itemIdentifier
                                               atIndex:itemIndex + 1];
            return;
        }
    }

    [self.toolbar insertItemWithItemIdentifier:toolbarItem.itemIdentifier atIndex:0];
}

#pragma mark - convenience methods for hiding/showing and positioning certain toolbar items

- (void)setBackwardsToolbarItemVisible:(BOOL)backwardsVisible forwardsVisible:(BOOL)forwardsVisible
{
    if (!forwardsVisible) {
        [self hideToolbarItem:self.forwardsToolbarItem];
    }
    if (!backwardsVisible) {
        [self hideToolbarItem:self.backwardsToolbarItem];
        return;
    }

    [self insertToolbarItem:self.backwardsToolbarItem
                  inFrontOf:@[self.trackingSeparatorToolbarItem,
                              self.toggleNavSidebarToolbarItem,
                              self.vlcIconToolbarItem]];

    if (!forwardsVisible) {
        return;
    }
    [self insertToolbarItem:self.forwardsToolbarItem
                  inFrontOf:@[self.backwardsToolbarItem,
                              self.trackingSeparatorToolbarItem,
                              self.toggleNavSidebarToolbarItem,
                              self.vlcIconToolbarItem]];
}

- (void)setSortOrderToolbarItemVisible:(BOOL)visible
{
    if (!visible) {
        [self hideToolbarItem:self.sortOrderToolbarItem];
        return;
    }

    [self insertToolbarItem:self.sortOrderToolbarItem
                  inFrontOf:@[self.libraryViewModeToolbarItem,
                              self.forwardsToolbarItem,
                              self.backwardsToolbarItem,
                              self.trackingSeparatorToolbarItem,
                              self.toggleNavSidebarToolbarItem,
                              self.vlcIconToolbarItem]];
}

- (void)setLibrarySearchToolbarItemVisible:(BOOL)visible
{
    if (!visible) {
        [self hideToolbarItem:self.librarySearchToolbarItem];
        [self.libraryWindow clearFilterString];
        return;
    }

    // Display as far to the right as possible, but not in front of the multifunc bar toggle button
    NSMutableArray<NSToolbarItem *> * const currentToolbarItems = self.toolbar.items.mutableCopy;
    if (currentToolbarItems.lastObject == self.togglePlayQueueToolbarItem) {
        [currentToolbarItems removeLastObject];
    }

    NSArray * const reversedCurrentToolbarItems =
        currentToolbarItems.reverseObjectEnumerator.allObjects;
    [self insertToolbarItem:self.librarySearchToolbarItem
                  inFrontOf:reversedCurrentToolbarItems];
}

- (void)setViewModeToolbarItemVisible:(BOOL)visible
{
    if (!visible) {
        [self hideToolbarItem:self.libraryViewModeToolbarItem];
        return;
    }

    [self insertToolbarItem:self.libraryViewModeToolbarItem
                  inFrontOf:@[self.forwardsToolbarItem,
                              self.backwardsToolbarItem,
                              self.trackingSeparatorToolbarItem,
                              self.toggleNavSidebarToolbarItem,
                              self.vlcIconToolbarItem]];
}

- (void)setClearHistoryToolbarItemVisible:(BOOL)visible
{
    NSToolbarItem * const item = [self clearHistoryToolbarItem];
    if (!visible) {
        [self hideToolbarItem:item];
        return;
    }

    [self insertToolbarItem:item
                  inFrontOf:@[self.flexibleSpaceToolbarItem]];
}

- (void)applyVisiblityFlags:(VLCLibraryWindowToolbarDisplayFlags)flags
{
    const BOOL forwardsVisible = (flags & VLCLibraryWindowToolbarDisplayFlagNavigationButtons) != 0;
    const BOOL backwardsVisible = forwardsVisible || (flags & VLCLibraryWindowToolbarDisplayFlagBackButton) != 0;
    [self setBackwardsToolbarItemVisible:backwardsVisible forwardsVisible:forwardsVisible];
    [self setSortOrderToolbarItemVisible:flags & VLCLibraryWindowToolbarDisplayFlagSortOrderButton];
    [self setLibrarySearchToolbarItemVisible:flags & VLCLibraryWindowToolbarDisplayFlagLibrarySearchBar];
    [self setViewModeToolbarItemVisible:flags & VLCLibraryWindowToolbarDisplayFlagToggleViewModeSegmentButton];
    [self setClearHistoryToolbarItemVisible:flags & VLCLibraryWindowToolbarDisplayFlagClearHistoryButton];
}

@end
