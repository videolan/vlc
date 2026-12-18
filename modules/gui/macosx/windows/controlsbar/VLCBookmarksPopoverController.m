/*****************************************************************************
 * VLCBookmarksPopoverController.m: MacOS X interface module
 *****************************************************************************
 * Copyright (C) 2026 VLC authors and VideoLAN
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

#import "VLCBookmarksPopoverController.h"

#import "VLCBookmarksPopoverTableView.h"
#import "extensions/NSString+Helpers.h"
#import "main/VLCMain.h"
#import "panels/VLCBookmarksWindowController.h"
#import "panels/bookmarks/VLCBookmark.h"
#import "panels/bookmarks/VLCBookmarksTableViewDataSource.h"
#import "playqueue/VLCPlayerController.h"
#import "views/VLCUIUnits.h"

@implementation VLCBookmarksPopoverController
{
    VLCBookmarksTableViewDataSource *_dataSource;
    NSTableView *_table;
    NSScrollView *_scrollView;
    NSLayoutConstraint *_scrollHeight;
    NSTextField *_emptyLabel;
    NSButton *_add;
}

- (instancetype)initWithPlayerController:(VLCPlayerController *)playerController
{
    self = [super initWithPlayerController:playerController];
    if (self) {
        _dataSource = VLCMain.sharedInstance.bookmarks.bookmarksDataSource;
        NSNotificationCenter * const center = NSNotificationCenter.defaultCenter;
        if (_dataSource != nil) {
            [center addObserver:self
                       selector:@selector(playbackChanged:)
                           name:VLCBookmarksDidChangeNotification
                         object:_dataSource];
        }
        [center addObserver:self
                   selector:@selector(playbackChanged:)
                       name:VLCPlayerCapabilitiesChanged
                     object:playerController];
        [center addObserver:self
                   selector:@selector(updateAddButton:)
                       name:VLCPlayerTimeAndPositionChanged
                     object:playerController];
    }
    return self;
}

- (void)loadView
{
    _table = [[VLCBookmarksPopoverTableView alloc] initWithFrame:NSZeroRect];
    _table.headerView = nil;
    _table.backgroundColor = NSColor.clearColor;
    _table.autoresizingMask = NSViewWidthSizable;
    _table.columnAutoresizingStyle = NSTableViewFirstColumnOnlyAutoresizingStyle;
    _table.rowHeight = VLCUIUnits.bookmarksPopoverRowHeight;
    _table.accessibilityLabel = _NS("Bookmarks");
    _table.target = self;
    _table.action = @selector(goToBookmark:);

    NSTableColumn * const nameColumn = [[NSTableColumn alloc] initWithIdentifier:VLCBookmarksTableViewNameTableColumnIdentifier];
    nameColumn.title = _NS("Name");
    nameColumn.editable = NO;
    nameColumn.width = VLCUIUnits.bookmarksPopoverNameColumnWidth;
    nameColumn.resizingMask = NSTableColumnAutoresizingMask;
    NSCell * const nameCell = nameColumn.dataCell;
    nameCell.lineBreakMode = NSLineBreakByTruncatingTail;
    [_table addTableColumn:nameColumn];

    NSTableColumn * const timeColumn = [[NSTableColumn alloc] initWithIdentifier:VLCBookmarksTableViewTimeTableColumnIdentifier];
    timeColumn.title = _NS("Time");
    timeColumn.editable = NO;
    timeColumn.width = VLCUIUnits.bookmarksPopoverTimeColumnWidth;
    timeColumn.resizingMask = NSTableColumnNoResizing;
    NSCell * const timeCell = timeColumn.dataCell;
    timeCell.alignment = NSTextAlignmentRight;
    [_table addTableColumn:timeColumn];
    _table.dataSource = _dataSource;

    _scrollView = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    _scrollView.drawsBackground = NO;
    _scrollView.hasVerticalScroller = YES;
    _scrollView.autohidesScrollers = YES;
    _scrollView.documentView = _table;
    _scrollHeight = [_scrollView.heightAnchor constraintEqualToConstant:_table.rowHeight];

    _emptyLabel = [NSTextField labelWithString:@""];
    _emptyLabel.textColor = NSColor.secondaryLabelColor;

    _add = [NSButton buttonWithTitle:_NS("Add Bookmark") target:self action:@selector(addBookmark:)];
    NSButton * const manage = [NSButton buttonWithTitle:_NS("Manage Bookmarks…") target:self action:@selector(manageBookmarks:)];
    manage.enabled = _dataSource != nil;
    NSView * const spacer = [[NSView alloc] initWithFrame:NSZeroRect];
    NSStackView * const footer = [NSStackView stackViewWithViews:@[
        _add,
        spacer,
        manage,
    ]];
    footer.distribution = NSStackViewDistributionFill;
    footer.spacing = VLCUIUnits.mediumSpacing;

    NSBox * const separator = [[NSBox alloc] initWithFrame:NSZeroRect];
    separator.boxType = NSBoxSeparator;
    NSStackView * const stack = [NSStackView stackViewWithViews:@[
        _scrollView,
        _emptyLabel,
        separator,
        footer,
    ]];
    stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    stack.alignment = NSLayoutAttributeLeading;
    stack.spacing = VLCUIUnits.mediumSpacing;

    self.view = [[NSView alloc] initWithFrame:NSZeroRect];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:stack];

    const CGFloat inset = VLCUIUnits.largeSpacing;
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:inset],
        [stack.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-inset],
        [stack.topAnchor constraintEqualToAnchor:self.view.topAnchor constant:inset],
        [stack.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor constant:-inset],
        [stack.widthAnchor constraintGreaterThanOrEqualToConstant:VLCUIUnits.playbackSettingsPopoverMinimumContentWidth],
        [_scrollView.widthAnchor constraintEqualToAnchor:stack.widthAnchor],
        [separator.widthAnchor constraintEqualToAnchor:stack.widthAnchor],
        [footer.widthAnchor constraintEqualToAnchor:stack.widthAnchor],
        _scrollHeight,
    ]];
}

- (void)viewDidLayout
{
    [super viewDidLayout];
    [_table sizeToFit];
}

- (void)updateAddButton:(NSNotification *)notification
{
    if (notification != nil && !self.isPopoverVisible) {
        return;
    }
    const BOOL enabled = _dataSource.canAddBookmark && self.playerController.seekable;
    if (_add.enabled != enabled) {
        _add.enabled = enabled;
    }
}

- (void)refresh
{
    const BOOL hasMedia = _dataSource.libraryItemId > 0;
    const NSUInteger count = _dataSource.bookmarks.count;
    [self updateAddButton:nil];
    _table.enabled = hasMedia && self.playerController.seekable;
    [_table deselectAll:nil];
    [_table reloadData];

    _emptyLabel.stringValue = hasMedia ? _NS("No bookmarks yet") : _NS("Bookmarks are unavailable for this media");
    _emptyLabel.hidden = count > 0;
    _scrollView.hidden = count == 0;
    const CGFloat rowSpacing = _table.rowHeight + _table.intercellSpacing.height;
    const NSUInteger maximumVisibleRows = 12;
    const NSUInteger hiddenRows = count - MIN(count, maximumVisibleRows);
    // The table's fitting height includes AppKit's padding around the rows.
    _scrollHeight.constant = _table.fittingSize.height - hiddenRows * rowSpacing;
    if (self.isPopoverVisible) {
        self.popover.contentSize = self.view.fittingSize;
    }
}

- (void)goToBookmark:(NSTableView *)sender
{
    VLCBookmark * const bookmark = [_dataSource bookmarkForRow:sender.selectedRow];
    if (!self.playerController.seekable ||
        bookmark == nil ||
        bookmark.mediaLibraryItemId != _dataSource.libraryItemId ||
        bookmark.bookmarkTime < 0 ||
        bookmark.bookmarkTime > MS_FROM_VLC_TICK(INT64_MAX)) {
        return;
    }

    [self.playerController setTimeFast:VLC_TICK_FROM_MS(bookmark.bookmarkTime)];
    [self.popover close];
}

- (void)addBookmark:(NSButton *)sender
{
    if (self.playerController.seekable) {
        [_dataSource addBookmark];
    }
}

- (void)manageBookmarks:(NSButton *)sender
{
    [self.popover close];
    [VLCMain.sharedInstance.bookmarks showWindow:sender];
}

@end
