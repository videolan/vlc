/*****************************************************************************
 * VLCLibraryDetailTracksTableView.m: MacOS X interface module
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

#import "VLCLibraryDetailTracksTableView.h"

@implementation VLCLibraryDetailTracksTableView

- (void)layout
{
    [super layout];
    NSTableColumn * const column = self.tableColumns.firstObject;
    if (column != nil && self.numberOfRows > 0) {
        // The enclosing scroll view is wider than the table.
        const CGFloat columnInset = NSMinX([self frameOfCellAtColumn:0 row:0]);
        const CGFloat width = MAX(column.minWidth, NSWidth(self.bounds) - 2 * columnInset);
        if (column.width != width) {
            column.width = width;
        }
    }
}

@end
