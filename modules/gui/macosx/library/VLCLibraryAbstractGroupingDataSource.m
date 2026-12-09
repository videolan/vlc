/*****************************************************************************
 * VLCLibraryAbstractGroupingDataSource.m: MacOS X interface module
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

#import "VLCLibraryAbstractGroupingDataSource.h"

#import "extensions/NSPasteboardItem+VLCAdditions.h"

#import "library/VLCLibraryCollectionViewFlowLayout.h"
#import "library/VLCLibraryCollectionViewItem.h"
#import "library/VLCLibraryDataTypes.h"
#import "library/VLCLibraryRepresentedItem.h"

@interface VLCLibraryAbstractGroupingDataSource ()

@property (readwrite, copy) NSArray<id<VLCMediaLibraryItemProtocol>> *backingArraySnapshot;

@end

@implementation VLCLibraryAbstractGroupingDataSource

#pragma mark - Override points

- (NSArray<id<VLCMediaLibraryItemProtocol>> *)backingArray
{
    return self.backingArraySnapshot ?: @[];
}

- (NSArray<id<VLCMediaLibraryItemProtocol>> *)sourceBackingArray
{
    [self doesNotRecognizeSelector:_cmd];
    return nil;
}

- (VLCMediaLibraryParentGroupType)currentParentType
{
    [self doesNotRecognizeSelector:_cmd];
    return VLCMediaLibraryParentGroupTypeUnknown;
}

#pragma mark - Shared entry points

- (void)reloadData
{
    self.backingArraySnapshot = [self sourceBackingArray] ?: @[];
    [(VLCLibraryCollectionViewFlowLayout *)self.collectionView.collectionViewLayout resetLayout];
    [self.masterTableView reloadData];
    [self.detailTableView reloadData];
    [self.collectionView reloadData];
    [self updateHeaderInTableView:self.detailTableView forMasterSelection:self.masterTableView];
}

- (void)setLibraryModel:(VLCLibraryModel *)libraryModel
{
    if (_libraryModel == libraryModel) {
        return;
    }

    _libraryModel = libraryModel;
    [self reloadData];
}

- (void)applySnapshotForChangedItemID:(const int64_t)libraryID isDeletion:(BOOL)isDeletion
{
    NSArray<id<VLCMediaLibraryItemProtocol>> * const oldSnapshot = self.backingArraySnapshot ?: @[];
    NSArray<id<VLCMediaLibraryItemProtocol>> * const newSnapshot = [self sourceBackingArray] ?: @[];
    const NSInteger selectedRow = self.masterTableView.selectedRow;
    const int64_t selectedItemID =
        selectedRow > -1 && selectedRow < (NSInteger)oldSnapshot.count
            ? oldSnapshot[selectedRow].libraryID
            : -1;

    NSArray<NSNumber *> * const oldIDs = [self backingArrayIDsForSnapshot:oldSnapshot];
    NSArray<NSNumber *> * const newIDs = [self backingArrayIDsForSnapshot:newSnapshot];
    const NSUInteger oldIndex = [oldIDs indexOfObject:@(libraryID)];
    const NSUInteger newIndex = [newIDs indexOfObject:@(libraryID)];

    if (isDeletion) {
        const BOOL canDeleteItem =
            oldIndex != NSNotFound &&
            newIndex == NSNotFound &&
            oldSnapshot.count == newSnapshot.count + 1 &&
            [self newIDs:newIDs equalOldIDs:oldIDs withoutID:@(libraryID)];

        if (!canDeleteItem) {
            [self reloadViewsWithSnapshot:newSnapshot
                   preservingSelectionRow:selectedRow
                           selectedItemID:selectedItemID];
            return;
        }

        self.backingArraySnapshot = newSnapshot;
        [(VLCLibraryCollectionViewFlowLayout *)self.collectionView.collectionViewLayout resetLayout];
        NSIndexPath * const indexPath = [NSIndexPath indexPathForItem:oldIndex inSection:0];
        [self.collectionView performBatchUpdates:^{
            [self.collectionView deleteItemsAtIndexPaths:[NSSet setWithObject:indexPath]];
        } completionHandler:nil];
        [self reloadTableViewsPreservingSelectionItemID:selectedItemID
                                            fallbackRow:selectedRow];
        return;
    }

    const BOOL canReloadItem =
        oldIndex != NSNotFound &&
        newIndex != NSNotFound &&
        oldIndex == newIndex &&
        [oldIDs isEqualToArray:newIDs];

    if (!canReloadItem) {
        [self reloadViewsWithSnapshot:newSnapshot
               preservingSelectionRow:selectedRow
                       selectedItemID:selectedItemID];
        return;
    }

    self.backingArraySnapshot = newSnapshot;
    NSIndexPath * const indexPath = [NSIndexPath indexPathForItem:newIndex inSection:0];
    [self.collectionView performBatchUpdates:^{
        [self.collectionView reloadItemsAtIndexPaths:[NSSet setWithObject:indexPath]];
    } completionHandler:nil];
    [self reloadTableViewsPreservingSelectionItemID:selectedItemID
                                        fallbackRow:selectedRow];
}

#pragma mark - Utilities

- (NSUInteger)indexOfMediaItem:(const int64_t)libraryId inArray:(NSArray const *)array
{
    return [array indexOfObjectPassingTest:^BOOL(const id<VLCMediaLibraryItemProtocol> findItem,
                                                 const NSUInteger __unused idx,
                                                 BOOL * const __unused stop) {
        NSAssert(findItem != nil, @"Collection should not contain nil items");
        return findItem.libraryID == libraryId;
    }];
}

- (NSInteger)rowForLibraryItem:(id<VLCMediaLibraryItemProtocol>)libraryItem
{
    if (libraryItem == nil) {
        return NSNotFound;
    }
    return [self indexOfMediaItem:libraryItem.libraryID inArray:self.backingArray];
}

- (NSInteger)rowForLibraryItemID:(const int64_t)libraryID
{
    return [self indexOfMediaItem:libraryID inArray:self.backingArray];
}

#pragma mark - Table view data source and delegation

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView
{
    if (tableView == self.masterTableView) {
        return self.backingArray.count;
    }

    const NSInteger selectedMasterRow = self.masterTableView.selectedRow;
    const NSInteger backingItemsCount = self.backingArray.count;
    const BOOL selectedRowIsValid = selectedMasterRow > -1 && selectedMasterRow < backingItemsCount;

    if (tableView == self.detailTableView && backingItemsCount > 0 && selectedRowIsValid) {
        return self.backingArray[selectedMasterRow].mediaItems.count;
    }

    return 0;
}

- (id<NSPasteboardWriting>)tableView:(NSTableView *)tableView pasteboardWriterForRow:(NSInteger)row
{
    const id<VLCMediaLibraryItemProtocol> libraryItem = [self libraryItemAtRow:row
                                                                  forTableView:tableView];
    return [NSPasteboardItem pasteboardItemWithLibraryItem:libraryItem];
}

- (id<VLCMediaLibraryItemProtocol>)libraryItemAtRow:(NSInteger)row
                                       forTableView:(NSTableView *)tableView
{
    if (tableView == self.masterTableView) {
        return self.backingArray[row];
    }

    const NSInteger selectedMasterRow = self.masterTableView.selectedRow;
    if (tableView == self.detailTableView && selectedMasterRow > -1) {
        const id<VLCMediaLibraryItemProtocol> item = self.backingArray[selectedMasterRow];
        return item.mediaItems[row];
    }

    return nil;
}

- (void)updateHeaderInTableView:(NSTableView *)detailTableView forMasterSelection:(NSTableView *)masterTableView
{
    if (self.headerDelegate == nil) {
        return;
    }

    VLCLibraryRepresentedItem *representedItem = nil;
    NSString *fallbackTitle = nil;
    NSString *fallbackDetail = nil;

    const NSInteger selectedRow = masterTableView.selectedRow;
    if (selectedRow != -1) {
        const id<VLCMediaLibraryItemProtocol> selectedItem = [self libraryItemAtRow:selectedRow forTableView:masterTableView];
        representedItem = [[VLCLibraryRepresentedItem alloc] initWithItem:selectedItem parentType:self.currentParentType];
        fallbackTitle = selectedItem.displayString;
        fallbackDetail = selectedItem.primaryDetailString;
    }

    [self.headerDelegate updateHeaderForTableView:detailTableView
                              withRepresentedItem:representedItem
                                    fallbackTitle:fallbackTitle
                                   fallbackDetail:fallbackDetail];
}

#pragma mark - Collection view data source and delegation

- (NSInteger)numberOfSectionsInCollectionView:(NSCollectionView *)collectionView
{
    return 1;
}

- (NSInteger)collectionView:(NSCollectionView *)collectionView
     numberOfItemsInSection:(NSInteger)section
{
    return self.backingArray.count;
}

- (VLCLibraryCollectionViewItemAspectRatio)collectionView:(NSCollectionView *)collectionView
                                    aspectRatioForSection:(NSInteger)section
{
    return VLCLibraryCollectionViewItemAspectRatioDefaultItem;
}

- (NSCollectionViewItem *)collectionView:(NSCollectionView *)collectionView
     itemForRepresentedObjectAtIndexPath:(NSIndexPath *)indexPath
{
    VLCLibraryCollectionViewItem * const viewItem =
        [collectionView makeItemWithIdentifier:VLCLibraryCollectionViewItemIdentifier
                                  forIndexPath:indexPath];
    const id<VLCMediaLibraryItemProtocol> item =
        [self libraryItemAtIndexPath:indexPath forCollectionView:collectionView];
    VLCLibraryRepresentedItem * const representedItem =
        [[VLCLibraryRepresentedItem alloc] initWithItem:item parentType:self.currentParentType];
    viewItem.representedItem = representedItem;
    return viewItem;
}

- (id<VLCMediaLibraryItemProtocol>)libraryItemAtIndexPath:(NSIndexPath *)indexPath
                                        forCollectionView:(NSCollectionView *)collectionView
{
    NSArray<id<VLCMediaLibraryItemProtocol>> * const items = self.backingArray;
    if (indexPath.section != 0 || (NSUInteger)indexPath.item >= items.count) {
        return nil;
    }
    return items[indexPath.item];
}

- (NSIndexPath *)indexPathForLibraryItem:(id<VLCMediaLibraryItemProtocol>)libraryItem
{
    if (![libraryItem isKindOfClass:self.backingArray.firstObject.class]) {
        return nil;
    }

    const NSInteger itemIndex = [self rowForLibraryItem:libraryItem];
    return itemIndex != NSNotFound ? [NSIndexPath indexPathForItem:itemIndex inSection:0] : nil;
}

- (NSArray<VLCLibraryRepresentedItem *> *)representedItemsAtIndexPaths:(NSSet<NSIndexPath *> *)indexPaths
                                                     forCollectionView:(NSCollectionView *)collectionView
{
    NSMutableArray<VLCLibraryRepresentedItem *> * const representedItems =
        [NSMutableArray arrayWithCapacity:indexPaths.count];

    for (NSIndexPath * const indexPath in indexPaths) {
        const id<VLCMediaLibraryItemProtocol> libraryItem =
            [self libraryItemAtIndexPath:indexPath forCollectionView:collectionView];
        if (libraryItem == nil) {
            continue;
        }
        VLCLibraryRepresentedItem * const representedItem =
            [[VLCLibraryRepresentedItem alloc] initWithItem:libraryItem
                                                 parentType:self.currentParentType];
        [representedItems addObject:representedItem];
    }

    return representedItems;
}

- (NSString *)supplementaryDetailViewKind
{
    return nil;
}

#pragma mark - Snapshot helpers

- (NSArray<NSNumber *> *)backingArrayIDsForSnapshot:(NSArray<id<VLCMediaLibraryItemProtocol>> *)snapshot
{
    NSMutableArray<NSNumber *> * const snapshotIDs = [NSMutableArray arrayWithCapacity:snapshot.count];

    for (id<VLCMediaLibraryItemProtocol> const item in snapshot) {
        [snapshotIDs addObject:@(item.libraryID)];
    }

    return snapshotIDs.copy;
}

- (BOOL)newIDs:(NSArray<NSNumber *> *)newIDs
   equalOldIDs:(NSArray<NSNumber *> *)oldIDs
     withoutID:(NSNumber * _Nullable)removedID
{
    NSMutableArray<NSNumber *> * const filteredOldIDs =
        [NSMutableArray arrayWithCapacity:oldIDs.count];

    for (NSNumber * const itemID in oldIDs) {
        if (removedID != nil && [itemID isEqualToNumber:removedID]) {
            continue;
        }
        [filteredOldIDs addObject:itemID];
    }

    return [filteredOldIDs isEqualToArray:newIDs];
}

- (void)reloadViewsWithSnapshot:(NSArray<id<VLCMediaLibraryItemProtocol>> *)snapshot
         preservingSelectionRow:(const NSInteger)selectedRow
                 selectedItemID:(const int64_t)selectedItemID
{
    self.backingArraySnapshot = snapshot;
    [(VLCLibraryCollectionViewFlowLayout *)self.collectionView.collectionViewLayout resetLayout];
    [self.collectionView reloadData];
    [self reloadTableViewsPreservingSelectionItemID:selectedItemID
                                        fallbackRow:selectedRow];
}

- (void)reloadTableViewsPreservingSelectionItemID:(const int64_t)selectedItemID
                                      fallbackRow:(const NSInteger)selectedRow
{
    [self.masterTableView reloadData];
    [self restoreMasterSelectionUsingItemID:selectedItemID fallbackRow:selectedRow];
    [self.detailTableView reloadData];
    [self updateHeaderInTableView:self.detailTableView forMasterSelection:self.masterTableView];
}

- (void)restoreMasterSelectionUsingItemID:(const int64_t)itemID
                              fallbackRow:(const NSInteger)fallbackRow
{
    NSInteger rowToSelect = NSNotFound;

    if (itemID != -1) {
        rowToSelect = [self rowForLibraryItemID:itemID];
    }

    if (rowToSelect == NSNotFound && fallbackRow != NSNotFound) {
        if (self.backingArray.count == 0) {
            rowToSelect = NSNotFound;
        } else {
            rowToSelect = MIN(fallbackRow, (NSInteger)self.backingArray.count - 1);
        }
    }

    if (rowToSelect != NSNotFound) {
        [self.masterTableView selectRowIndexes:[NSIndexSet indexSetWithIndex:rowToSelect]
                          byExtendingSelection:NO];
    }
}

@end
