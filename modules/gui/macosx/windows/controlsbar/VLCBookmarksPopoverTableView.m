/*****************************************************************************
 * VLCBookmarksPopoverTableView.m: MacOS X interface module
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

#import "VLCBookmarksPopoverTableView.h"

@implementation VLCBookmarksPopoverTableView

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
