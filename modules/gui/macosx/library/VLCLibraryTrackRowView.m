/*****************************************************************************
 * VLCLibraryTrackRowView.m: MacOS X interface module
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

#import "VLCLibraryTrackRowView.h"

#import "views/VLCUIUnits.h"

@implementation VLCLibraryTrackRowView

- (void)drawBackgroundInRect:(NSRect)dirtyRect
{
    [super drawBackgroundInRect:dirtyRect];
    const NSRect bounds = self.bounds;
    const CGFloat thickness = VLCUIUnits.borderThickness;
    const CGFloat bottom = self.isFlipped ? NSMaxY(bounds) - thickness : NSMinY(bounds);
    const NSRect separatorRect = NSMakeRect(NSMinX(bounds), bottom, NSWidth(bounds), thickness);
    if (@available(macOS 10.14, *)) {
        [NSColor.separatorColor setFill];
    } else {
        [NSColor.gridColor setFill];
    }
    NSRectFillUsingOperation(separatorRect, NSCompositingOperationSourceOver);
}

- (void)drawSelectionInRect:(NSRect)dirtyRect
{
    if (@available(macOS 10.14, *)) {
        NSColor * const color = self.emphasized
            ? NSColor.selectedContentBackgroundColor
            : NSColor.unemphasizedSelectedContentBackgroundColor;
        [color setFill];
    } else {
        [super drawSelectionInRect:dirtyRect];
        return;
    }
    const CGFloat radius = VLCUIUnits.cornerRadius;
    [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:radius yRadius:radius] fill];
}

@end
