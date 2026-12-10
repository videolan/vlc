/*****************************************************************************
 * VLCLibraryArtistTracksTableDelegate.m: MacOS X interface module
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

#import "VLCLibraryArtistTracksTableDelegate.h"

#import "extensions/NSView+VLCAdditions.h"
#import "library/VLCLibraryHeaderView.h"
#import "library/VLCLibrarySectionedTableViewDataSource.h"
#import "library/VLCLibraryTrackRowView.h"
#import "library/audio-library/VLCLibrarySongTableCellView.h"

@implementation VLCLibraryArtistTracksTableDelegate

- (NSTableRowView *)tableView:(NSTableView *)tableView rowViewForRow:(NSInteger)row
{
    id<VLCLibrarySectionedTableViewDataSource> const dataSource =
        (id<VLCLibrarySectionedTableViewDataSource>)tableView.dataSource;
    if (![dataSource isHeaderRow:row]) {
        return [[VLCLibraryTrackRowView alloc] init];
    }

    NSTableRowView * const rowView = [[NSTableRowView alloc] init];
    VLCLibraryHeaderView * const header = [[VLCLibraryHeaderView alloc] initWithFrame:NSZeroRect showsBackground:NO];
    header.translatesAutoresizingMaskIntoConstraints = NO;
    [header updateWithRepresentedItem:[dataSource representedItemForHeaderRow:row]
                        fallbackTitle:[dataSource titleForRow:row]
                       fallbackDetail:nil];
    // Use the group row's edges instead of the table column's content inset.
    [rowView addSubview:header];
    [header applyConstraintsToFillSuperview];
    return rowView;
}

- (NSView *)tableView:(NSTableView *)tableView viewForTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
    id<VLCLibrarySectionedTableViewDataSource> const dataSource =
        (id<VLCLibrarySectionedTableViewDataSource>)tableView.dataSource;
    if ([dataSource isHeaderRow:row]) {
        return nil;
    }
    return [super tableView:tableView viewForTableColumn:column row:row];
}

- (NSView<VLCLibraryTableCellViewProtocol> *)makeCellView
{
    return [VLCLibrarySongTableCellView fromNibWithOwner:self];
}

@end
