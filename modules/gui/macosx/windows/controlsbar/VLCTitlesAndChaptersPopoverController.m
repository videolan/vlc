/*****************************************************************************
 * VLCTitlesAndChaptersPopoverController.m: MacOS X interface module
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

#import "VLCTitlesAndChaptersPopoverController.h"

#import "VLCPlaybackPopoverTableView.h"
#import "extensions/NSString+Helpers.h"
#import "playqueue/VLCPlayerChapter.h"
#import "playqueue/VLCPlayerController.h"
#import "playqueue/VLCPlayerTitle.h"
#import "views/VLCUIUnits.h"

typedef NS_ENUM(NSInteger, VLCPlaybackNavigationSegment) {
    VLCPlaybackNavigationTitles,
    VLCPlaybackNavigationChapters
};

@implementation VLCTitlesAndChaptersPopoverController
{
    NSSegmentedControl *_selector;
    VLCPlaybackPopoverTableView *_table;
    NSLayoutConstraint *_scrollHeight;
    NSArray<VLCPlayerTitle *> *_titles;
    NSArray<VLCPlayerChapter *> *_chapters;
}

- (instancetype)initWithPlayerController:(VLCPlayerController *)playerController
{
    self = [super initWithPlayerController:playerController];
    if (self) {
        NSNotificationCenter * const center = NSNotificationCenter.defaultCenter;
        [center addObserver:self
                   selector:@selector(playbackChanged:)
                       name:VLCPlayerTitleListChanged
                     object:playerController];
        [center addObserver:self
                   selector:@selector(playbackChanged:)
                       name:VLCPlayerTitleSelectionChanged
                     object:playerController];
        [center addObserver:self
                   selector:@selector(chapterSelectionChanged:)
                       name:VLCPlayerChapterSelectionChanged
                     object:playerController];
    }
    return self;
}

- (void)loadView
{
    _selector = [NSSegmentedControl segmentedControlWithLabels:@[_NS("Titles"), _NS("Chapters")]
                                                  trackingMode:NSSegmentSwitchTrackingSelectOne
                                                        target:self
                                                        action:@selector(showSelectedList:)];
    _selector.segmentDistribution = NSSegmentDistributionFillEqually;
    _selector.selectedSegment = VLCPlaybackNavigationChapters;

    _table = [[VLCPlaybackPopoverTableView alloc] initWithNameColumn:@"name" timeColumn:@"duration"];
    _table.tableColumns.lastObject.title = _NS("Duration");
    _table.dataSource = self;
    _table.target = self;
    _table.action = @selector(goToSelection:);
    NSScrollView * const scrollView = [_table wrapInScrollView];
    _scrollHeight = [scrollView.heightAnchor constraintEqualToConstant:_table.rowHeight];

    NSStackView * const stack = [NSStackView stackViewWithViews:@[_selector, scrollView]];
    stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    stack.spacing = VLCUIUnits.mediumSpacing;
    [self installPopoverContent:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.widthAnchor constraintGreaterThanOrEqualToConstant:VLCUIUnits.playbackSettingsPopoverMinimumContentWidth],
        [scrollView.widthAnchor constraintEqualToAnchor:stack.widthAnchor],
        _scrollHeight
    ]];
}

- (void)viewDidLayout
{
    [super viewDidLayout];
    [_table sizeToFit];
}

- (BOOL)showingChapters
{
    return _selector.selectedSegment == VLCPlaybackNavigationChapters;
}

- (void)refresh
{
    _titles = self.playerController.titlesOfCurrentMedia;
    const NSUInteger index = self.playerController.selectedTitleIndex;
    _chapters = index < _titles.count ? _titles[index].chapters : @[];
    const BOOL hasTitles = _titles.count > 1;
    if (!hasTitles && _chapters.count == 0) {
        [self.popover close];
        return;
    }

    _selector.hidden = !hasTitles || _chapters.count == 0;
    if (_selector.hidden) {
        _selector.selectedSegment = hasTitles ? VLCPlaybackNavigationTitles : VLCPlaybackNavigationChapters;
    }
    [self showSelectedList:_selector];
}

- (void)showSelectedList:(NSSegmentedControl *)sender
{
    _table.accessibilityLabel = [sender labelForSegment:sender.selectedSegment];
    // The core already includes the duration in each title's display name.
    _table.tableColumns.lastObject.hidden = !self.showingChapters;
    [_table reloadData];
    _scrollHeight.constant = _table.visibleContentHeight;
    if (self.isPopoverVisible) {
        self.popover.contentSize = self.view.fittingSize;
    }
    [self updateSelection];
}

- (void)chapterSelectionChanged:(NSNotification *)notification
{
    if (self.isPopoverVisible && self.showingChapters) {
        [self updateSelection];
    }
}

- (void)updateSelection
{
    const NSUInteger index = self.showingChapters
        ? self.playerController.selectedChapterIndex
        : self.playerController.selectedTitleIndex;
    if (index >= (NSUInteger)_table.numberOfRows) {
        [_table deselectAll:nil];
        return;
    }
    [_table selectRowIndexes:[NSIndexSet indexSetWithIndex:index] byExtendingSelection:NO];
    [_table scrollRowToVisible:index];
}

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView
{
    return self.showingChapters ? _chapters.count : _titles.count;
}

- (id)tableView:(NSTableView *)tableView objectValueForTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
    if (!self.showingChapters) {
        return _titles[row].name;
    }
    VLCPlayerChapter * const chapter = _chapters[row];
    return column == tableView.tableColumns.firstObject ? chapter.name : chapter.durationString;
}

- (void)goToSelection:(NSTableView *)sender
{
    const NSInteger row = sender.selectedRow;
    if (row < 0 || row >= sender.numberOfRows) {
        return;
    }
    if (self.showingChapters) {
        self.playerController.selectedChapterIndex = row;
        [self.popover close];
    } else {
        const BOOL hasChapters = _titles[row].chapterCount > 0;
        if (hasChapters) {
            _selector.selectedSegment = VLCPlaybackNavigationChapters;
        }
        self.playerController.selectedTitleIndex = row;
        if (!hasChapters) {
            [self.popover close];
        }
    }
}

@end
