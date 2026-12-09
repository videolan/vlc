/*****************************************************************************
 * VLCLibraryCollectionViewDelegate.m: MacOS X interface module
 *****************************************************************************
 * Copyright (C) 2022 VLC authors and VideoLAN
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

#import "VLCLibraryCollectionViewDelegate.h"

#import "VLCLibraryCollectionViewDataSource.h"
#import "VLCLibraryCollectionViewFlowLayout.h"
#import "VLCLibraryCollectionViewItem.h"
#import "VLCLibraryDataTypes.h"

@implementation VLCLibraryCollectionViewDelegate

- (instancetype)init
{
    self = [super init];
    if (self) {
        _dynamicItemSizing = YES;
        _staticItemSize = VLCUIUnits.defaultMediaItemCollectionViewItemSize;
        _itemsAspectRatio = VLCLibraryCollectionViewItemAspectRatioDefaultItem;
    }
    return self;
}

- (void)collectionView:(NSCollectionView *)collectionView didSelectItemsAtIndexPaths:(NSSet<NSIndexPath *> *)indexPaths
{
    NSIndexPath *indexPath = indexPaths.anyObject;
    if (!indexPath) {
        return;
    }

    if (collectionView.selectionIndexPaths.count != 1) {
        return;
    }

    if (![collectionView.collectionViewLayout isKindOfClass:VLCLibraryCollectionViewFlowLayout.class]) {
        return;
    }

    VLCLibraryCollectionViewFlowLayout * const layout =
        (VLCLibraryCollectionViewFlowLayout *)collectionView.collectionViewLayout;
    NSCollectionViewItem * const item = [collectionView itemAtIndexPath:indexPath];
    if ([item isKindOfClass:VLCLibraryCollectionViewItem.class] &&
        ((VLCLibraryCollectionViewItem *)item).canOpenContainer) {
        [layout resetLayout];
    } else {
        [layout expandDetailSectionAtIndex:indexPath];
    }
}

- (void)collectionView:(NSCollectionView *)collectionView didDeselectItemsAtIndexPaths:(NSSet<NSIndexPath *> *)indexPaths
{
    if (collectionView.selectionIndexPaths.count > 0 ||
        ![collectionView.collectionViewLayout isKindOfClass:VLCLibraryCollectionViewFlowLayout.class]) {
        return;
    }

    VLCLibraryCollectionViewFlowLayout * const collectionViewFlowLayout = 
        (VLCLibraryCollectionViewFlowLayout*)collectionView.collectionViewLayout;

    if (collectionViewFlowLayout) {
        for (NSIndexPath * const indexPath in indexPaths) {
            [collectionViewFlowLayout collapseDetailSectionAtIndex:indexPath];
        }
    }
}

- (NSSize)collectionView:(NSCollectionView *)collectionView
                  layout:(NSCollectionViewLayout *)collectionViewLayout
  sizeForItemAtIndexPath:(NSIndexPath *)indexPath
{
    if (!_dynamicItemSizing) {
        return _staticItemSize;
    }
    
    VLCLibraryCollectionViewFlowLayout * const collectionViewFlowLayout = (VLCLibraryCollectionViewFlowLayout *)collectionViewLayout;
    if (collectionViewLayout) {
        VLCLibraryCollectionViewItemAspectRatio aspectRatio = _itemsAspectRatio;
        
        if ([collectionView.dataSource conformsToProtocol:@protocol(VLCLibraryCollectionViewDataSource)]) {
            id<VLCLibraryCollectionViewDataSource> libraryDataSource =
                (id<VLCLibraryCollectionViewDataSource>)collectionView.dataSource;

            if ([libraryDataSource respondsToSelector:@selector(collectionView:aspectRatioForSection:)]) {
                aspectRatio = [libraryDataSource collectionView:collectionView
                                          aspectRatioForSection:indexPath.section];
            }
        }
        
        return [VLCUIUnits adjustedCollectionViewItemSizeForCollectionView:collectionView
                                                                withLayout:collectionViewFlowLayout
                                                      withItemsAspectRatio:aspectRatio];
    }

    return NSZeroSize;
}

- (BOOL)collectionView:(NSCollectionView *)collectionView canDragItemsAtIndexPaths:(NSSet<NSIndexPath *> *)indexPaths withEvent:(NSEvent *)event
{
    return YES;
}

- (BOOL)collectionView:(NSCollectionView *)collectionView
writeItemsAtIndexPaths:(NSSet<NSIndexPath *> *)indexPaths
          toPasteboard:(NSPasteboard *)pasteboard
{
    if (![collectionView.dataSource conformsToProtocol:@protocol(VLCLibraryCollectionViewDataSource)]) {
        return NO;
    }

    NSObject<VLCLibraryCollectionViewDataSource> *vlcDataSource = (NSObject<VLCLibraryCollectionViewDataSource>*)collectionView.dataSource;

    NSUInteger numberOfIndexPaths = indexPaths.count;
    NSMutableArray *encodedLibraryItemsArray = [NSMutableArray arrayWithCapacity:numberOfIndexPaths];
    NSMutableArray *filePathsArray = [NSMutableArray arrayWithCapacity:numberOfIndexPaths];

    for (NSIndexPath *indexPath in indexPaths) {

        id<VLCMediaLibraryItemProtocol> libraryItem = [vlcDataSource libraryItemAtIndexPath:indexPath
                                                                          forCollectionView:collectionView];

        [libraryItem iterateMediaItemsWithBlock:^(VLCMediaLibraryMediaItem *mediaItem) {
            [encodedLibraryItemsArray addObject:mediaItem];

            VLCMediaLibraryFile *file = mediaItem.files.firstObject;
            if (file) {
                NSURL *url = [NSURL URLWithString:file.MRL];
                if (url.isFileURL && url.path.length > 0) {
                    [filePathsArray addObject:url.path];
                }
            }
        }];
    }

    NSError *archiveError = nil;
    NSData * const data = [NSKeyedArchiver archivedDataWithRootObject:encodedLibraryItemsArray
                                                requiringSecureCoding:YES
                                                                error:&archiveError];
    if (data == nil) {
        NSLog(@"Failed to archive MediaLibrary Item drag payload: %@", archiveError);
        return NO;
    }
    [pasteboard declareTypes:@[VLCMediaLibraryMediaItemUTI, NSFilenamesPboardType] owner:self];
    [pasteboard setPropertyList:filePathsArray forType:NSFilenamesPboardType];
    [pasteboard setData:data forType:VLCMediaLibraryMediaItemUTI];

    return YES;
}

@end
