/*****************************************************************************
 * VLCLibraryArtistTracksDataSource.m: MacOS X interface module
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

#import "VLCLibraryArtistTracksDataSource.h"

#import "library/VLCLibraryDataTypes.h"
#import "library/VLCLibraryRepresentedItem.h"

@implementation VLCLibraryArtistTracksDataSource

+ (NSArray *)rowsForAlbums:(NSArray<VLCMediaLibraryAlbum *> *)albums
{
    NSMutableArray * const rows = NSMutableArray.array;
    for (VLCMediaLibraryAlbum * const album in albums) {
        NSArray<VLCMediaLibraryMediaItem *> * const tracks = album.mediaItems;
        if (tracks.count == 0) {
            continue;
        }
        [rows addObject:album];
        [tracks enumerateObjectsUsingBlock:^(VLCMediaLibraryMediaItem *track, NSUInteger position, BOOL * __unused stop) {
            VLCLibraryRepresentedItem * const representedTrack =
                [[VLCLibraryRepresentedItem alloc] initWithItem:track
                                                     parentType:VLCMediaLibraryParentGroupTypeAlbum
                                                     parentItem:album
                                               positionInParent:position];
            [rows addObject:representedTrack];
        }];
    }
    return rows;
}

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView
{
    return self.rows.count;
}

- (VLCMediaLibraryAlbum *)albumForHeaderRow:(NSInteger)row
{
    if (row < 0 || (NSUInteger)row >= self.rows.count) {
        return nil;
    }
    id const item = self.rows[(NSUInteger)row];
    return [item isKindOfClass:VLCMediaLibraryAlbum.class] ? item : nil;
}

- (BOOL)isHeaderRow:(NSInteger)row
{
    return [self albumForHeaderRow:row] != nil;
}

- (NSString *)titleForRow:(NSInteger)row
{
    return [self albumForHeaderRow:row].displayString ?: @"";
}

- (VLCLibraryRepresentedItem *)representedItemForHeaderRow:(NSInteger)row
{
    VLCMediaLibraryAlbum * const album = [self albumForHeaderRow:row];
    if (album == nil) {
        return nil;
    }
    return [[VLCLibraryRepresentedItem alloc] initWithItem:album
                                                parentType:VLCMediaLibraryParentGroupTypeUnknown];
}

- (VLCMediaLibraryParentGroupType)currentParentType
{
    return VLCMediaLibraryParentGroupTypeAlbum;
}

- (VLCLibraryRepresentedItem *)representedItemAtRow:(NSInteger)row
                                       forTableView:(NSTableView *)tableView
{
    if (row < 0 || (NSUInteger)row >= self.rows.count || [self isHeaderRow:row]) {
        return nil;
    }
    return self.rows[(NSUInteger)row];
}

- (id<VLCMediaLibraryItemProtocol>)libraryItemAtRow:(NSInteger)row
                                       forTableView:(NSTableView *)tableView
{
    return [self representedItemAtRow:row forTableView:tableView].item;
}

- (NSInteger)rowForLibraryItem:(id<VLCMediaLibraryItemProtocol>)libraryItem
{
    return [self.rows indexOfObjectPassingTest:^BOOL(id row, NSUInteger __unused index, BOOL * __unused stop) {
        return [row isKindOfClass:VLCLibraryRepresentedItem.class] &&
               ((VLCLibraryRepresentedItem *)row).item.libraryID == libraryItem.libraryID;
    }];
}

@end
