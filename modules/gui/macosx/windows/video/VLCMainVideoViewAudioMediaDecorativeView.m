/*****************************************************************************
 * VLCMainVideoViewAudioMediaDecorativeView.m: MacOS X interface module
 *****************************************************************************
 * Copyright (C) 2023 VLC authors and VideoLAN
 *
 * Authors: Claudio Cambra <developer@claudiocambra.com>
 *          Serhii Bykov <esphynox@gmail.com>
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

#import "VLCMainVideoViewAudioMediaDecorativeView.h"

#import "extensions/NSColor+VLCAdditions.h"
#import "extensions/NSFont+VLCAdditions.h"
#import "extensions/NSView+VLCAdditions.h"

#import "main/VLCMain.h"

#import "library/VLCLibraryDataTypes.h"
#import "library/VLCLibraryImageCache.h"
#import "library/VLCInputItem.h"
#import "library/VLCLyricEntry.h"

#import "playqueue/VLCPlayQueueController.h"
#import "playqueue/VLCPlayerController.h"

@interface VLCMainVideoViewAudioMediaDecorativeView () <NSTableViewDataSource, NSTableViewDelegate>

@property (readwrite) NSArray<VLCLyricEntry *> *lyricsEntries;
@property (readwrite) NSInteger currentLyricIndex;

@end

@implementation VLCMainVideoViewAudioMediaDecorativeView

- (void)awakeFromNib
{
    _lyricsEntries = @[];
    _currentLyricIndex = -1;

    self.lyricsTableView.dataSource = self;
    self.lyricsTableView.delegate = self;
    self.lyricsTableView.headerView = nil;
    self.lyricsTableView.backgroundColor = [NSColor clearColor];
    self.lyricsTableView.selectionHighlightStyle = NSTableViewSelectionHighlightStyleNone;

    NSNotificationCenter * const notificationCenter = NSNotificationCenter.defaultCenter;
    [notificationCenter addObserver:self
                           selector:@selector(playerMetadataChanged:)
                               name:VLCPlayerMetadataChangedForCurrentMedia
                             object:nil];
    [notificationCenter addObserver:self
                           selector:@selector(playerMetadataChanged:)
                               name:VLCPlayerCurrentMediaItemChanged
                             object:nil];
    [notificationCenter addObserver:self
                           selector:@selector(playerTimeChanged:)
                               name:VLCPlayerTimeAndPositionChanged
                             object:nil];
    [notificationCenter addObserver:self
                           selector:@selector(playerLyricsPreferenceChanged:)
                               name:VLCPlayerShowLyricsChanged
                             object:nil];

    [self updateCoverArt];
    [self updateLyricsData];
}

- (void)playerMetadataChanged:(NSNotification *)notification
{
    [self updateCoverArt];
    [self updateLyricsData];
}

- (void)playerLyricsPreferenceChanged:(NSNotification *)notification
{
    [self updateLyricsData];
}

- (void)playerTimeChanged:(NSNotification *)notification
{
    [self updateCurrentLyric];
}

- (void)updateCoverArt
{
    VLCPlayerController * const controller =
        VLCMain.sharedInstance.playQueueController.playerController;
    VLCInputItem * const currentInputItem = controller.currentMedia;
    if (!currentInputItem) {
        return;
    }

    VLCMediaLibraryMediaItem * const mediaItem = controller.currentMediaLibraryItem;
    __weak typeof(self) weakSelf = self;
    void (^completionHandler)(NSImage * const) = ^(NSImage * const thumbnail) {
        if (currentInputItem != controller.currentMedia) {
            return;
        }
        [weakSelf setCoverArt:thumbnail];
    };

    if (mediaItem.smallArtworkGenerated && mediaItem.smallArtworkMRL.length > 0) {
        [VLCLibraryImageCache thumbnailForLibraryItem:mediaItem
                                       withCompletion:completionHandler];
    } else {
        [VLCLibraryImageCache thumbnailForInputItem:currentInputItem
                                     withCompletion:completionHandler];
    }
}

- (void)setCoverArt:(NSImage *)coverArtImage
{
    _backgroundCoverArtView.image = coverArtImage;
    _foregroundCoverArtView.image = coverArtImage;
}

- (void)updateLyricsData
{
    VLCPlayerController * const playerController =
        VLCMain.sharedInstance.playQueueController.playerController;

    const BOOL showLyrics = playerController.showLyrics && playerController.lyricsAvailable;
    NSArray<VLCLyricEntry *> * const entries =
        showLyrics ? playerController.currentMedia.synchronizedLyrics : nil;
    self.lyricsEntries = entries ?: @[];
    self.currentLyricIndex = -1;
    [self.lyricsTableView reloadData];

    const BOOL hasLyrics = self.lyricsEntries.count > 0;
    self.lyricsScrollView.hidden = !hasLyrics;
    self.foregroundCoverArtView.hidden = hasLyrics;

    [self updateCurrentLyric];
}

- (void)updateCurrentLyric
{
    if (self.lyricsEntries.count == 0) {
        return;
    }

    VLCPlayerController * const playerController =
        VLCMain.sharedInstance.playQueueController.playerController;
    const NSInteger index = [VLCLyricEntry indexForTime:playerController.time
                                              inEntries:self.lyricsEntries
                                           currentIndex:self.currentLyricIndex];
    if (index != self.currentLyricIndex) {
        [self updateToLyricIndex:index];
    }
}

- (void)updateToLyricIndex:(NSInteger)newIndex
{
    const NSInteger lyricCount = (NSInteger)self.lyricsEntries.count;
    NSMutableIndexSet * const indicesToUpdate = [NSMutableIndexSet indexSet];
    if (self.currentLyricIndex != -1 && self.currentLyricIndex < lyricCount) {
        [indicesToUpdate addIndex:self.currentLyricIndex];
    }

    self.currentLyricIndex = newIndex;

    if (self.currentLyricIndex != -1 && self.currentLyricIndex < lyricCount) {
        [indicesToUpdate addIndex:self.currentLyricIndex];
    };

    if (indicesToUpdate.count > 0) {
        [self.lyricsTableView noteHeightOfRowsWithIndexesChanged:indicesToUpdate];
        [self.lyricsTableView reloadDataForRowIndexes:indicesToUpdate
                                         columnIndexes:[NSIndexSet indexSetWithIndex:0]];
    }

    if (self.currentLyricIndex != -1) {
        [self.lyricsTableView scrollRowToVisible:self.currentLyricIndex];
    }
}

#pragma mark - Table View Data Source

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView
{
    return (NSInteger)self.lyricsEntries.count;
}

#pragma mark - Table View Delegate

- (NSView *)tableView:(NSTableView *)tableView
   viewForTableColumn:(NSTableColumn *)tableColumn 
                  row:(NSInteger)row
{
    NSTableCellView * const cellView =
        [tableView makeViewWithIdentifier:@"LyricCellIdentifier" owner:self];
    if (row < 0 || row >= (NSInteger)self.lyricsEntries.count) {
        return cellView;
    }

    NSString * const text = self.lyricsEntries[row].text;
    cellView.textField.stringValue = text;

    if (row == self.currentLyricIndex) {
        cellView.textField.font = [NSFont boldSystemFontOfSize:22.0];
        cellView.textField.textColor = [NSColor labelColor];
    } else {
        cellView.textField.font = [NSFont systemFontOfSize:16.0];
        cellView.textField.textColor = [NSColor secondaryLabelColor];
    }

    return cellView;
}

- (CGFloat)tableView:(NSTableView *)tableView heightOfRow:(NSInteger)row
{
    return (row == self.currentLyricIndex) ? 60.0 : 40.0;
}

- (IBAction)tableViewAction:(id)sender
{
    const NSInteger clickedRow = self.lyricsTableView.clickedRow;
    if (clickedRow < 0 || clickedRow >= (NSInteger)self.lyricsEntries.count) {
        return;
    }

    VLCPlayerController * const playerController =
        VLCMain.sharedInstance.playQueueController.playerController;
    [playerController setTimePrecise:self.lyricsEntries[clickedRow].time];
}

@end
