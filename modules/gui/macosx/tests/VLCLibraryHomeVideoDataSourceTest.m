/*****************************************************************************
 * VLCLibraryHomeVideoDataSourceTest.m: Home video source tests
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
#import "library/VLCLibraryModel.h"

#import "library/VLCLibraryCollectionViewItem.h"
#import "library/VLCLibraryCollectionViewMediaItemSupplementaryDetailView.h"
#import "library/VLCLibraryMediaGroupDescriptor.h"
#import "library/VLCLibraryRepresentedItem.h"
#import "library/home-library/VLCLibraryHomeViewMediaContainerViewDataSource.h"
#import "main/VLCMain.h"

// Model snapshots are controlled values; no backing media library is needed.
@interface VLCHomeVideoSourceTestMediaItem : NSObject
@property int64_t libraryID;
@end

@implementation VLCHomeVideoSourceTestMediaItem
@end

static VLCMediaLibraryMediaItem *VLCHomeVideoSourceMediaItem(int64_t libraryID)
{
    VLCHomeVideoSourceTestMediaItem * const item = [[VLCHomeVideoSourceTestMediaItem alloc] init];
    item.libraryID = libraryID;
    return (id)item;
}

@interface VLCHomeVideoSourceTestCard : NSCollectionViewItem<VLCLibraryRepresentedItemCollectionViewItem>
@property (strong, nonatomic) VLCLibraryRepresentedItem *representedItem;
@end

@implementation VLCHomeVideoSourceTestCard
@end

@interface VLCHomeVideoSourceTestDetail : NSView
@property (strong) VLCLibraryRepresentedItem *representedItem;
@property (weak) NSCollectionViewItem *selectedItem;
@property NSCollectionViewScrollDirection layoutScrollDirection;
@end

@implementation VLCHomeVideoSourceTestDetail
@end

@interface VLCHomeVideoSourceTestCollection : NSCollectionView
@property (copy) NSSet<NSIndexPath *> *reloadedIndexPaths;
@property (copy) NSSet<NSIndexPath *> *deletedIndexPaths;
@end

@implementation VLCHomeVideoSourceTestCollection

- (void)reloadData {}

- (void)reloadItemsAtIndexPaths:(NSSet<NSIndexPath *> *)indexPaths
{
    self.reloadedIndexPaths = indexPaths;
}

- (void)deleteItemsAtIndexPaths:(NSSet<NSIndexPath *> *)indexPaths
{
    self.deletedIndexPaths = indexPaths;
}

- (NSCollectionViewItem *)makeItemWithIdentifier:(NSUserInterfaceItemIdentifier)identifier
                                    forIndexPath:(NSIndexPath *)indexPath
{
    return [[VLCHomeVideoSourceTestCard alloc] init];
}

- (NSView *)makeSupplementaryViewOfKind:(NSCollectionViewSupplementaryElementKind)kind
                         withIdentifier:(NSUserInterfaceItemIdentifier)identifier
                           forIndexPath:(NSIndexPath *)indexPath
{
    return [[VLCHomeVideoSourceTestDetail alloc] init];
}

- (NSCollectionViewItem *)itemAtIndexPath:(NSIndexPath *)indexPath
{
    return nil;
}

@end

@interface VLCHomeVideoSourceTestModel : NSObject
@property (copy) NSArray<VLCMediaLibraryMediaItem *> *recentItems;
@property (copy) NSArray<VLCMediaLibraryMediaItem *> *videoItems;
@property (strong) dispatch_semaphore_t readGate;
@property (copy) dispatch_block_t readCaptured;
@end

@implementation VLCHomeVideoSourceTestModel

- (NSArray<VLCMediaLibraryMediaItem *> *)listOfRecentMedia
{
    NSArray *items;
    dispatch_semaphore_t gate;
    dispatch_block_t captured;
    @synchronized (self) {
        items = self.recentItems.copy;
        gate = self.readGate;
        captured = self.readCaptured;
        self.readGate = nil;
        self.readCaptured = nil;
    }
    if (gate != nil) {
        dispatch_async(dispatch_get_main_queue(), captured);
        dispatch_semaphore_wait(gate, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC));
    }
    return items;
}

- (NSArray<VLCMediaLibraryMediaItem *> *)listOfVideoMedia
{
    return self.videoItems;
}

@end

@interface VLCLibraryHomeVideoDataSourceTest : VLCAppKitMockingTestCase
{
    VLCHomeVideoSourceTestModel *_model;
    VLCHomeVideoSourceTestCollection *_collection;
    VLCLibraryHomeViewMediaContainerViewDataSource *_dataSource;
    VLCLibraryMediaCollectionViewGroupDescriptor *_groupDescriptor;
}
@end

@implementation VLCLibraryHomeVideoDataSourceTest

- (void)setUp
{
    [super setUp];
    _model = [[VLCHomeVideoSourceTestModel alloc] init];
    _model.recentItems = @[
        VLCHomeVideoSourceMediaItem(10),
        VLCHomeVideoSourceMediaItem(20),
        VLCHomeVideoSourceMediaItem(30),
    ];
    _model.videoItems = @[
        VLCHomeVideoSourceMediaItem(40),
        VLCHomeVideoSourceMediaItem(50),
        VLCHomeVideoSourceMediaItem(60),
    ];
    __weak typeof(self) weakSelf = self;
    [self replaceClassMethod:@selector(sharedInstance)
                     onClass:VLCMain.class
                   withBlock:^id(id __unused receiver) {
        return weakSelf;
    }];
    _collection = [[VLCHomeVideoSourceTestCollection alloc] init];
    _dataSource = [[VLCLibraryHomeViewMediaContainerViewDataSource alloc] init];
    _dataSource.collectionView = _collection;
    _collection.dataSource = _dataSource;
    [self addTeardownBlock:^{
        VLCLibraryHomeVideoDataSourceTest * const test = weakSelf;
        [test->_dataSource disconnect];
        test->_collection.dataSource = nil;
        test->_dataSource = nil;
        [test drainMainQueue];
    }];
    [self loadGroup:VLCMediaLibraryParentGroupTypeRecentVideos];
}

- (id)libraryController
{
    return self;
}

- (id)libraryModel
{
    return _model;
}

- (XCTestExpectation *)expectDisplayedChange
{
    return [self expectationForNotification:VLCLibraryMediaCollectionViewDataSourceDisplayedCollectionChangedNotification
                                     object:_dataSource
                                    handler:nil];
}

- (void)loadGroup:(VLCMediaLibraryParentGroupType)group
{
    XCTestExpectation * const changed = [self expectDisplayedChange];
    _groupDescriptor = [[VLCLibraryMediaCollectionViewGroupDescriptor alloc] initWithLibraryGroup:group];
    _dataSource.groupDescriptor = _groupDescriptor;
    [self waitForExpectations:@[changed] timeout:5.];
}

- (void)reloadSource
{
    XCTestExpectation * const changed = [self expectDisplayedChange];
    [_dataSource reloadData];
    [self waitForExpectations:@[changed] timeout:5.];
}

- (NSArray<NSNumber *> *)displayedIDs
{
    NSMutableArray<NSNumber *> * const identifiers = NSMutableArray.array;
    const NSUInteger count = [_dataSource collectionView:_collection numberOfItemsInSection:0];
    for (NSUInteger index = 0; index < count; ++index) {
        NSIndexPath * const path = [NSIndexPath indexPathForItem:index inSection:0];
        id<VLCMediaLibraryItemProtocol> const item = [_dataSource libraryItemAtIndexPath:path
                                                                       forCollectionView:_collection];
        [identifiers addObject:@(item.libraryID)];
    }
    return identifiers;
}

- (void)testDisplayIndicesDriveCardsDetailsAndRepresentedItemActions
{
    NSIndexPath * const firstPath = [NSIndexPath indexPathForItem:0 inSection:0];
    NSIndexPath * const secondPath = [NSIndexPath indexPathForItem:1 inSection:0];
    XCTAssertEqualObjects([_dataSource indexPathForLibraryItem:_model.recentItems[0]], firstPath);
    XCTAssertEqualObjects([_dataSource indexPathForLibraryItem:_model.recentItems[1]], secondPath);

    VLCHomeVideoSourceTestCard * const card = (id)[_dataSource collectionView:_collection
                                          itemForRepresentedObjectAtIndexPath:firstPath];
    XCTAssertEqual(card.representedItem.item, _model.recentItems[0]);
    NSSet<NSIndexPath *> * const actionPaths = [NSSet setWithObject:secondPath];
    NSArray<VLCLibraryRepresentedItem *> * const actions =
        [_dataSource representedItemsAtIndexPaths:actionPaths forCollectionView:_collection];
    XCTAssertEqual(actions.firstObject.item, _model.recentItems[1]);
    NSCollectionViewSupplementaryElementKind const detailKind = VLCLibraryCollectionViewMediaItemSupplementaryDetailViewKind;
    VLCHomeVideoSourceTestDetail * const detail =
        (id)[_dataSource collectionView:_collection viewForSupplementaryElementOfKind:detailKind atIndexPath:firstPath];
    XCTAssertEqual(detail.representedItem.item, _model.recentItems[0]);

    NSIndexPath * const invalidSection = [NSIndexPath indexPathForItem:0 inSection:1];
    NSIndexPath * const invalidItem = [NSIndexPath indexPathForItem:3 inSection:0];
    XCTAssertNil([_dataSource libraryItemAtIndexPath:invalidSection forCollectionView:_collection]);
    XCTAssertNil([_dataSource libraryItemAtIndexPath:invalidItem forCollectionView:_collection]);
}

- (void)testUpdatesAndDeletionsUseDisplayIndices
{
    VLCMediaLibraryMediaItem * const updated = VLCHomeVideoSourceMediaItem(20);
    [NSNotificationCenter.defaultCenter postNotificationName:VLCLibraryModelRecentsMediaItemUpdated object:updated];
    NSIndexPath * const secondPath = [NSIndexPath indexPathForItem:1 inSection:0];
    XCTAssertEqualObjects(_collection.reloadedIndexPaths, [NSSet setWithObject:secondPath]);
    XCTAssertEqual([_dataSource libraryItemAtIndexPath:secondPath forCollectionView:_collection], updated);

    [NSNotificationCenter.defaultCenter postNotificationName:VLCLibraryModelRecentsMediaItemDeleted object:_model.recentItems[0]];
    NSIndexPath * const firstPath = [NSIndexPath indexPathForItem:0 inSection:0];
    XCTAssertEqualObjects(_collection.deletedIndexPaths, [NSSet setWithObject:firstPath]);
    XCTAssertEqualObjects(self.displayedIDs, (@[@20, @30]));
    XCTAssertEqual([_dataSource libraryItemAtIndexPath:firstPath forCollectionView:_collection], updated);
}

- (void)testDefaultVideoGridDisplaysItsWholeSnapshot
{
    [self loadGroup:VLCMediaLibraryParentGroupTypeVideoLibrary];
    XCTAssertEqualObjects(self.displayedIDs, (@[@40, @50, @60]));
    [NSNotificationCenter.defaultCenter postNotificationName:VLCLibraryModelVideoMediaItemDeleted object:_model.videoItems[1]];
    XCTAssertEqualObjects(self.displayedIDs, (@[@40, @60]));
}

- (void)testSupersededReloadCannotRestoreAnOldSource
{
    dispatch_semaphore_t const gate = dispatch_semaphore_create(0);
    XCTestExpectation * const captured = [self expectationWithDescription:@"older recent snapshot captured"];
    _model.readGate = gate;
    _model.readCaptured = ^{
        [captured fulfill];
    };
    [_dataSource reloadData];
    [self waitForExpectations:@[captured] timeout:5.];
    _model.recentItems = @[_model.recentItems[1], _model.recentItems[2]];
    [self reloadSource];
    XCTAssertEqualObjects(self.displayedIDs, (@[@20, @30]));

    XCTestExpectation * const stale = [self expectDisplayedChange];
    stale.inverted = YES;
    dispatch_semaphore_signal(gate);
    [self waitForExpectations:@[stale] timeout:.2];
    XCTAssertEqualObjects(self.displayedIDs, (@[@20, @30]));
}

- (void)testPendingReloadPreservesNewItemsAndConcurrentUpdatesAndDeletions
{
    VLCMediaLibraryMediaItem * const newItem = VLCHomeVideoSourceMediaItem(40);
    _model.recentItems = [@[newItem] arrayByAddingObjectsFromArray:_model.recentItems];
    dispatch_semaphore_t const gate = dispatch_semaphore_create(0);
    XCTestExpectation * const captured = [self expectationWithDescription:@"pending recent snapshot captured"];
    _model.readGate = gate;
    _model.readCaptured = ^{
        [captured fulfill];
    };
    [_dataSource reloadData];
    [self waitForExpectations:@[captured] timeout:5.];

    VLCMediaLibraryMediaItem * const updated = VLCHomeVideoSourceMediaItem(20);
    [NSNotificationCenter.defaultCenter postNotificationName:VLCLibraryModelRecentsMediaItemUpdated object:updated];
    [NSNotificationCenter.defaultCenter postNotificationName:VLCLibraryModelRecentsMediaItemDeleted object:_model.recentItems[1]];
    XCTestExpectation * const changed = [self expectDisplayedChange];
    dispatch_semaphore_signal(gate);
    [self waitForExpectations:@[changed] timeout:5.];

    XCTAssertEqualObjects(self.displayedIDs, (@[@40, @20, @30]));
    NSIndexPath * const secondPath = [NSIndexPath indexPathForItem:1 inSection:0];
    XCTAssertEqual([_dataSource libraryItemAtIndexPath:secondPath forCollectionView:_collection], updated);
}

@end
