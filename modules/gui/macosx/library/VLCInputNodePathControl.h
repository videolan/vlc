/*****************************************************************************
 * VLCInputNodePathControl.h: MacOS X interface module
 *****************************************************************************
 * Copyright (C) 2023 VLC authors and VideoLAN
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

#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

@class VLCInputNodePathControlItem;

@interface VLCInputNodePathControl : NSPathControl

@property (readonly) NSMutableDictionary<NSString *, VLCInputNodePathControlItem *> *inputNodePathControlItems;
// The path items in display order, resolved back to their
// VLCInputNodePathControlItem instances. Used to snapshot the full breadcrumb
// for a navigation state so it can be restored later.
@property (readonly) NSArray<VLCInputNodePathControlItem *> *orderedInputNodePathControlItems;

- (void)appendInputNodePathControlItem:(VLCInputNodePathControlItem *)inputNodePathControlItem;
- (void)clearInputNodePathControlItems;
- (void)clearPathControlItemsAheadOf:(NSPathControlItem *)item;
// Replaces the entire breadcrumb with the given ordered items, rebuilding the
// backing lookup table. Used when restoring a navigation state.
- (void)setPathWithInputNodePathControlItems:(NSArray<VLCInputNodePathControlItem *> *)items;

@end

NS_ASSUME_NONNULL_END
