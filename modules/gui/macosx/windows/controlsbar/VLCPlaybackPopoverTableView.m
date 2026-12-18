/*****************************************************************************
 * VLCPlaybackPopoverTableView.m: MacOS X interface module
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

#import "VLCPlaybackPopoverTableView.h"

#import "extensions/NSString+Helpers.h"
#import "views/VLCUIUnits.h"

@implementation VLCPlaybackPopoverTableView

- (instancetype)initWithNameColumn:(NSUserInterfaceItemIdentifier)nameIdentifier
                        timeColumn:(NSUserInterfaceItemIdentifier)timeIdentifier
{
    self = [super initWithFrame:NSZeroRect];
    if (self) {
        self.headerView = nil;
        self.backgroundColor = NSColor.clearColor;
        self.autoresizingMask = NSViewWidthSizable;
        self.columnAutoresizingStyle = NSTableViewFirstColumnOnlyAutoresizingStyle;
        self.rowHeight = VLCUIUnits.playbackPopoverRowHeight;

        NSTableColumn * const nameColumn = [[NSTableColumn alloc] initWithIdentifier:nameIdentifier];
        nameColumn.title = _NS("Name");
        nameColumn.editable = NO;
        nameColumn.width = VLCUIUnits.playbackPopoverNameColumnWidth;
        nameColumn.resizingMask = NSTableColumnAutoresizingMask;
        NSCell * const nameCell = nameColumn.dataCell;
        nameCell.lineBreakMode = NSLineBreakByTruncatingTail;
        [self addTableColumn:nameColumn];

        NSTableColumn * const timeColumn = [[NSTableColumn alloc] initWithIdentifier:timeIdentifier];
        timeColumn.title = _NS("Time");
        timeColumn.editable = NO;
        timeColumn.width = VLCUIUnits.playbackPopoverTimeColumnWidth;
        timeColumn.resizingMask = NSTableColumnNoResizing;
        NSCell * const timeCell = timeColumn.dataCell;
        timeCell.alignment = NSTextAlignmentRight;
        [self addTableColumn:timeColumn];
    }
    return self;
}

- (NSScrollView *)wrapInScrollView
{
    NSScrollView * const scrollView = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    scrollView.drawsBackground = NO;
    scrollView.hasVerticalScroller = YES;
    scrollView.autohidesScrollers = YES;
    scrollView.documentView = self;
    return scrollView;
}

- (CGFloat)visibleContentHeight
{
    const NSUInteger count = self.numberOfRows;
    const CGFloat rowSpacing = self.rowHeight + self.intercellSpacing.height;
    const NSUInteger maximumVisibleRows = 12;
    const NSUInteger hiddenRows = count - MIN(count, maximumVisibleRows);
    // The table's fitting height includes AppKit's padding around the rows.
    return self.fittingSize.height - hiddenRows * rowSpacing;
}

- (void)keyDown:(NSEvent *)event
{
    NSString * const key = event.charactersIgnoringModifiers;
    const unichar character = key.length == 1 ? [key characterAtIndex:0] : 0;
    const BOOL activate = character == NSCarriageReturnCharacter || character == NSEnterCharacter;
    if (activate && self.selectedRow >= 0) {
        [self sendAction:self.action to:self.target];
        return;
    }
    [super keyDown:event];
}

@end
