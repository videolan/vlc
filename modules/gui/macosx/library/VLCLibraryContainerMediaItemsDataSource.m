/*****************************************************************************
 * VLCLibraryContainerMediaItemsDataSource.m: MacOS X interface module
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

#import "VLCLibraryContainerMediaItemsDataSource.h"

#import "library/VLCLibraryDataTypes.h"
#import "library/VLCLibraryRepresentedItem.h"

@implementation VLCLibraryContainerMediaItemsDataSource

- (id<VLCMediaLibraryItemProtocol>)parentItemForTableView:(NSTableView *)tableView
{
    return self.representedItem;
}

- (VLCMediaLibraryParentGroupType)currentParentType
{
    if ([self.representedItem isKindOfClass:VLCMediaLibraryShow.class]) {
        return VLCMediaLibraryParentGroupTypeShow;
    }
    return super.currentParentType;
}

- (VLCLibraryRepresentedItem *)representedItemAtRow:(NSInteger)row
                                       forTableView:(NSTableView *)tableView
{
    const id<VLCMediaLibraryItemProtocol> item = [self libraryItemAtRow:row forTableView:tableView];
    if (item == nil) {
        return nil;
    }
    return [[VLCLibraryRepresentedItem alloc] initWithItem:item
                                                parentType:self.currentParentType
                                                parentItem:self.representedItem
                                          positionInParent:row];
}

@end
