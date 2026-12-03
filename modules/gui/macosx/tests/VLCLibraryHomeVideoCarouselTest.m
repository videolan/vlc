/*****************************************************************************
 * VLCLibraryHomeVideoCarouselTest.m: Home video carousel lifecycle tests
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

#import "library/VLCLibraryCollectionViewFlowLayout.h"
#import "library/VLCLibraryRepresentedItemCollectionViewItem.h"
#import "library/home-library/VLCLibraryHomeViewMediaContainerViewDataSource.h"
#import "library/home-library/VLCLibraryHomeViewVideoCarouselContainerView.h"
#import "main/VLCMain.h"
#import "views/VLCSubScrollView.h"

@interface VLCHomeLifecycleTestMediaItem : NSObject
@property int64_t libraryID;
@end

@implementation VLCHomeLifecycleTestMediaItem
@end

static VLCMediaLibraryMediaItem *VLCHomeLifecycleMediaItem(int64_t libraryID)
{
    VLCHomeLifecycleTestMediaItem * const item = [[VLCHomeLifecycleTestMediaItem alloc] init];
    item.libraryID = libraryID;
    return (id)item;
}

@interface VLCHomeLifecycleTestItem : NSCollectionViewItem<VLCLibraryRepresentedItemCollectionViewItem>
@property (strong, nonatomic) VLCLibraryRepresentedItem *representedItem;
@end

@implementation VLCHomeLifecycleTestItem

- (void)loadView
{
    self.view = [[NSView alloc] initWithFrame:NSZeroRect];
}

@end

@interface VLCHomeLifecycleTestModel : NSObject
@property (copy) NSArray<VLCMediaLibraryMediaItem *> *listOfRecentMedia;
@property (copy) NSArray<VLCMediaLibraryMediaItem *> *listOfVideoMedia;
@end

@implementation VLCHomeLifecycleTestModel
@end

@interface VLCLibraryHomeVideoCarouselTest : VLCAppKitMockingTestCase
{
    VLCLibraryHomeViewVideoCarouselContainerView *_container;
    NSWindow *_window;
    VLCHomeLifecycleTestModel *_model;
}
@end

@implementation VLCLibraryHomeVideoCarouselTest

- (void)setUp
{
    [super setUp];
    _model = [[VLCHomeLifecycleTestModel alloc] init];
    _model.listOfRecentMedia = @[];
    _model.listOfVideoMedia = @[VLCHomeLifecycleMediaItem(1000)];
    __weak typeof(self) weakSelf = self;
    [self replaceClassMethod:@selector(sharedInstance)
                     onClass:VLCMain.class
                   withBlock:^id(id __unused receiver) {
        return weakSelf;
    }];
    [self replaceInstanceMethod:@selector(setup)
                        onClass:VLCLibraryHomeViewMediaContainerViewDataSource.class
                      withBlock:^(VLCLibraryHomeViewMediaContainerViewDataSource *dataSource) {
        [dataSource.collectionView registerClass:VLCHomeLifecycleTestItem.class
                           forItemWithIdentifier:dataSource.collectionViewItemIdentifier];
        dataSource.collectionView.dataSource = dataSource;
    }];
    _container = [[VLCLibraryHomeViewVideoCarouselContainerView alloc] init];
    XCTestExpectation * const initialLoad = [self expectSourceItems:@[]];
    _container.videoGroup = VLCMediaLibraryParentGroupTypeRecentVideos;
    [self waitForExpectations:@[initialLoad] timeout:5.];
    [self addTeardownBlock:^{
        VLCLibraryHomeVideoCarouselTest * const test = weakSelf;
        if (test != nil) {
            [test->_container disconnect];
            test->_container.collectionView.dataSource = nil;
            [test->_window close];
            test->_container = nil;
            test->_window = nil;
            [test drainMainQueue];
        }
    }];
}

- (void)layoutContainer
{
    if (_window == nil) {
        _window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0., 0., 900., 450.)
                                              styleMask:NSWindowStyleMaskBorderless
                                                backing:NSBackingStoreBuffered
                                                  defer:NO];
        _window.releasedWhenClosed = NO;
        _container.translatesAutoresizingMaskIntoConstraints = NO;
        [_window.contentView addSubview:_container];
        [NSLayoutConstraint activateConstraints:@[
            [_container.leadingAnchor constraintEqualToAnchor:_window.contentView.leadingAnchor],
            [_container.trailingAnchor constraintEqualToAnchor:_window.contentView.trailingAnchor],
            [_container.topAnchor constraintEqualToAnchor:_window.contentView.topAnchor],
        ]];
    }
    [_window.contentView layoutSubtreeIfNeeded];
    [self drainMainQueue];
    [_window.contentView layoutSubtreeIfNeeded];
}

- (id)libraryController
{
    return self;
}

- (id)libraryModel
{
    return _model;
}

- (XCTestExpectation *)expectSourceItems:(NSArray<VLCMediaLibraryMediaItem *> *)items
{
    NSCollectionView * const collectionView = _container.collectionView;
    NSIndexPath * const firstPath = [NSIndexPath indexPathForItem:0 inSection:0];
    return [self expectationForNotification:VLCLibraryMediaCollectionViewDataSourceDisplayedCollectionChangedNotification
                                     object:_container.dataSource
                                    handler:^BOOL(NSNotification *notification) {
        VLCLibraryHomeViewMediaContainerViewDataSource * const source = notification.object;
        const NSUInteger count = [source collectionView:collectionView numberOfItemsInSection:0];
        id<VLCMediaLibraryItemProtocol> const first = [source libraryItemAtIndexPath:firstPath
                                                                   forCollectionView:collectionView];
        return count == items.count && first == items.firstObject;
    }];
}

- (void)setRecentItems:(NSArray<VLCMediaLibraryMediaItem *> *)items
{
    _model.listOfRecentMedia = items;
    XCTestExpectation * const loaded = [self expectSourceItems:items];
    [_container reloadData];
    [self waitForExpectations:@[loaded] timeout:5.];
    XCTAssertEqual(_container.headerView.itemCount, items.count);
}

- (NSArray<NSNumber *> *)displayedVideoIDs
{
    NSMutableArray * const identifiers = NSMutableArray.array;
    VLCLibraryHomeViewMediaContainerViewDataSource * const source = _container.dataSource;
    NSCollectionView * const collectionView = _container.collectionView;
    const NSUInteger count = [source collectionView:collectionView numberOfItemsInSection:0];
    for (NSUInteger index = 0; index < count; ++index) {
        NSIndexPath * const path = [NSIndexPath indexPathForItem:index inSection:0];
        id<VLCMediaLibraryItemProtocol> const item = [source libraryItemAtIndexPath:path
                                                                  forCollectionView:collectionView];
        [identifiers addObject:@(item.libraryID)];
    }
    return identifiers;
}

- (void)testRecentVideosUseOneRowWithEveryItemAndNoLeadingHeader
{
    [self setRecentItems:@[
        VLCHomeLifecycleMediaItem(100),
        VLCHomeLifecycleMediaItem(101),
        VLCHomeLifecycleMediaItem(102),
    ]];
    [self layoutContainer];

    XCTAssertFalse(_container.hidden);
    XCTAssertTrue(NSEqualSizes(_container.collectionViewLayout.headerReferenceSize, NSZeroSize));
    XCTAssertEqualWithAccuracy(NSHeight(_container.scrollView.contentView.bounds), _container.itemHeight, .01);
    XCTAssertEqualObjects(self.displayedVideoIDs, (@[@100, @101, @102]));
}

- (void)testDeletingTheOnlyRecentVideoHidesTheSection
{
    XCTAssertTrue(_container.hidden);
    VLCMediaLibraryMediaItem * const item = VLCHomeLifecycleMediaItem(100);
    [self setRecentItems:@[item]];
    [self layoutContainer];
    XCTAssertFalse(_container.hidden);
    XCTAssertEqualObjects(self.displayedVideoIDs, @[@100]);

    _model.listOfRecentMedia = @[];
    [NSNotificationCenter.defaultCenter postNotificationName:VLCLibraryModelRecentsMediaItemDeleted object:item];
    XCTAssertEqual(_container.headerView.itemCount, (NSUInteger)0);
    XCTAssertEqualObjects(self.displayedVideoIDs, @[]);
    XCTAssertTrue(_container.hidden);
}

- (void)testSwitchingFromEmptyRecentsToVideoLibraryRestoresTheSection
{
    XCTAssertTrue(_container.hidden);
    XCTestExpectation * const videoLoad = [self expectSourceItems:_model.listOfVideoMedia];
    _container.videoGroup = VLCMediaLibraryParentGroupTypeVideoLibrary;
    [self waitForExpectations:@[videoLoad] timeout:5.];
    XCTAssertFalse(_container.hidden);
    XCTAssertEqualObjects(self.displayedVideoIDs, @[@1000]);

    XCTestExpectation * const recentLoad = [self expectSourceItems:@[]];
    _container.videoGroup = VLCMediaLibraryParentGroupTypeRecentVideos;
    [self waitForExpectations:@[recentLoad] timeout:5.];
    XCTAssertTrue(_container.hidden);
}

- (void)testReconnectRefreshesTheDisplayedItemCount
{
    [self setRecentItems:@[VLCHomeLifecycleMediaItem(100)]];
    [_container disconnect];
    _model.listOfRecentMedia = @[];
    XCTestExpectation * const reconnected = [self expectSourceItems:@[]];
    [_container connect];
    [self waitForExpectations:@[reconnected] timeout:5.];

    XCTAssertEqual(_container.headerView.itemCount, (NSUInteger)0);
    XCTAssertTrue(_container.hidden);
}

@end
