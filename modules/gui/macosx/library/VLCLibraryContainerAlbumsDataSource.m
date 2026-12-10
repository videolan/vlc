/*****************************************************************************
 * VLCLibraryContainerAlbumsDataSource.m: MacOS X interface module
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

#import "VLCLibraryContainerAlbumsDataSource.h"

#import "extensions/NSView+VLCAdditions.h"

NSString * const VLCLibraryContainerHeaderIdentifier = @"VLCLibraryContainerHeader";
NSString * const VLCLibraryContainerTracksIdentifier = @"VLCLibraryContainerTracks";

@implementation VLCLibraryContainerAlbumsDataSource

- (NSView *)collectionView:(NSCollectionView *)collectionView viewForSupplementaryElementOfKind:(NSCollectionViewSupplementaryElementKind)kind atIndexPath:(NSIndexPath *)indexPath
{
    const BOOL isHeader = [kind isEqualToString:NSCollectionElementKindSectionHeader];
    if (!isHeader && ![kind isEqualToString:NSCollectionElementKindSectionFooter]) {
        return [super collectionView:collectionView
   viewForSupplementaryElementOfKind:kind
                         atIndexPath:indexPath];
    }
    NSView * const contents = isHeader ? self.pageHeader : self.trackList;
    NSString * const identifier = isHeader ? VLCLibraryContainerHeaderIdentifier : VLCLibraryContainerTracksIdentifier;
    NSView * const reusableView =
        [collectionView makeSupplementaryViewOfKind:kind
                                     withIdentifier:identifier
                                       forIndexPath:indexPath];
    if (contents.superview != reusableView) {
        [reusableView addSubview:contents];
        [contents applyConstraintsToFillSuperview];
    }
    return reusableView;
}

@end
