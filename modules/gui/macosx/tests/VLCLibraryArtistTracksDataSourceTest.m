/*****************************************************************************
 * VLCLibraryArtistTracksDataSourceTest.m: Artist track list data source tests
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

#import "VLCAppKitMockingTestCase.h"

#import "library/VLCLibraryArtistTracksDataSource.h"
#import "library/VLCLibraryRepresentedItem.h"

@interface VLCArtistTracksTestAlbum : VLCMediaLibraryAlbum
@property (nonatomic, copy) NSArray<VLCMediaLibraryMediaItem *> *testMediaItems;
@end

static VLCArtistTracksTestAlbum *ArtistTracksTestAlbum(int64_t libraryID, const char *title)
{
    struct vlc_ml_album_t album = {
        .i_id = libraryID,
        .psz_title = (char *)title,
    };
    return [[VLCArtistTracksTestAlbum alloc] initWithAlbum:&album];
}

@implementation VLCArtistTracksTestAlbum

- (NSArray<VLCMediaLibraryMediaItem *> *)mediaItems
{
    return self.testMediaItems ?: @[];
}

@end

@interface VLCArtistTracksTestMediaItem : VLCMediaLibraryMediaItem
@property (nonatomic) int64_t testLibraryID;
@end

@implementation VLCArtistTracksTestMediaItem

- (int64_t)libraryID
{
    return self.testLibraryID;
}

@end

@interface VLCLibraryArtistTracksDataSourceTest : VLCAppKitMockingTestCase
@end

@implementation VLCLibraryArtistTracksDataSourceTest

- (void)testMixedRowsPreserveAlbumAndTrackContext
{
    VLCLibraryArtistTracksDataSource * const source = [[VLCLibraryArtistTracksDataSource alloc] init];
    NSTableView * const table = [[NSTableView alloc] init];
    VLCArtistTracksTestAlbum * const firstAlbum = ArtistTracksTestAlbum(1, "First Album");
    VLCArtistTracksTestAlbum * const secondAlbum = ArtistTracksTestAlbum(2, "Second Album");
    VLCArtistTracksTestAlbum * const emptyAlbum = ArtistTracksTestAlbum(3, "Empty Album");
    VLCArtistTracksTestMediaItem * const firstMedia = [[VLCArtistTracksTestMediaItem alloc] init];
    VLCArtistTracksTestMediaItem * const secondMedia = [[VLCArtistTracksTestMediaItem alloc] init];
    VLCArtistTracksTestMediaItem * const lastMedia = [[VLCArtistTracksTestMediaItem alloc] init];
    firstAlbum.testMediaItems = @[firstMedia, secondMedia];
    secondAlbum.testMediaItems = @[lastMedia];
    source.rows = [VLCLibraryArtistTracksDataSource rowsForAlbums:@[firstAlbum, emptyAlbum, secondAlbum]];

    XCTAssertEqual([source numberOfRowsInTableView:table], 5);
    XCTAssertEqual(source.currentParentType, VLCMediaLibraryParentGroupTypeAlbum);
    XCTAssertTrue([source isHeaderRow:0]);
    XCTAssertTrue([source isHeaderRow:3]);
    XCTAssertEqualObjects([source titleForRow:0], @"First Album");
    XCTAssertEqualObjects([source titleForRow:3], @"Second Album");
    VLCLibraryRepresentedItem * const header = [source representedItemForHeaderRow:3];
    XCTAssertEqual(header.item, secondAlbum);
    XCTAssertEqual(header.parentType, VLCMediaLibraryParentGroupTypeUnknown);
    XCTAssertNil([source representedItemAtRow:3 forTableView:table]);
    XCTAssertNil([source libraryItemAtRow:3 forTableView:table]);

    XCTAssertFalse([source isHeaderRow:1]);
    XCTAssertFalse([source isHeaderRow:2]);
    XCTAssertFalse([source isHeaderRow:4]);
    XCTAssertEqualObjects([source titleForRow:4], @"");
    XCTAssertNil([source representedItemForHeaderRow:4]);
    XCTAssertEqual([source libraryItemAtRow:1 forTableView:table], firstMedia);
    XCTAssertEqual([source libraryItemAtRow:2 forTableView:table], secondMedia);
    XCTAssertEqual([source libraryItemAtRow:4 forTableView:table], lastMedia);
    VLCLibraryRepresentedItem * const secondTrack = [source representedItemAtRow:2 forTableView:table];
    XCTAssertEqual(secondTrack.parentItem, firstAlbum);
    XCTAssertEqual(secondTrack.parentType, VLCMediaLibraryParentGroupTypeAlbum);
    XCTAssertEqual(secondTrack.positionInParent, 1);
    VLCLibraryRepresentedItem * const lastTrack = [source representedItemAtRow:4 forTableView:table];
    XCTAssertEqual(lastTrack.parentItem, secondAlbum);
    XCTAssertEqual(lastTrack.positionInParent, 0);
}

- (void)testEmptyAlbumsGenerateNoRows
{
    VLCArtistTracksTestAlbum * const emptyAlbum = ArtistTracksTestAlbum(1, "Empty Album");
    XCTAssertEqualObjects([VLCLibraryArtistTracksDataSource rowsForAlbums:@[emptyAlbum]], @[]);
    XCTAssertEqualObjects([VLCLibraryArtistTracksDataSource rowsForAlbums:@[]], @[]);
}

- (void)testRejectsRowsOutsideTheSnapshot
{
    VLCLibraryArtistTracksDataSource * const source = [[VLCLibraryArtistTracksDataSource alloc] init];
    NSTableView * const table = [[NSTableView alloc] init];
    source.rows = @[ArtistTracksTestAlbum(1, "Album")];

    for (NSNumber * const invalidRow in @[@(-1), @(source.rows.count)]) {
        const NSInteger row = invalidRow.integerValue;
        XCTAssertFalse([source isHeaderRow:row]);
        XCTAssertEqualObjects([source titleForRow:row], @"");
        XCTAssertNil([source representedItemForHeaderRow:row]);
        XCTAssertNil([source representedItemAtRow:row forTableView:table]);
        XCTAssertNil([source libraryItemAtRow:row forTableView:table]);
    }
}

- (void)testFindsTrackByIDWithoutMatchingAlbumHeaders
{
    VLCLibraryArtistTracksDataSource * const source = [[VLCLibraryArtistTracksDataSource alloc] init];
    VLCMediaLibraryAlbum * const album = ArtistTracksTestAlbum(1, "Album");
    VLCArtistTracksTestMediaItem * const media = [[VLCArtistTracksTestMediaItem alloc] init];
    media.testLibraryID = album.libraryID;
    VLCLibraryRepresentedItem * const track =
        [[VLCLibraryRepresentedItem alloc] initWithItem:media parentType:VLCMediaLibraryParentGroupTypeAlbum];
    VLCArtistTracksTestMediaItem * const sameTrack = [[VLCArtistTracksTestMediaItem alloc] init];
    sameTrack.testLibraryID = media.libraryID;
    VLCArtistTracksTestMediaItem * const missingTrack = [[VLCArtistTracksTestMediaItem alloc] init];
    missingTrack.testLibraryID = media.libraryID + 1;

    source.rows = @[album, track];
    XCTAssertEqual([source rowForLibraryItem:sameTrack], 1);
    XCTAssertEqual([source rowForLibraryItem:missingTrack], NSNotFound);
    source.rows = @[];
    XCTAssertEqual([source rowForLibraryItem:sameTrack], NSNotFound);
}

@end
