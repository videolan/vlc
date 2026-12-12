/*****************************************************************************
 * VLCPlaybackSettingsPopoverController.h: MacOS X interface module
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

#import <Cocoa/Cocoa.h>

@class VLCPlayerController;

NS_ASSUME_NONNULL_BEGIN

@interface VLCPlaybackSettingsPopoverController : NSViewController

- (instancetype)initWithPlayerController:(VLCPlayerController *)playerController;
- (void)prepareForPopover:(NSPopover *)popover relativeToView:(NSView *)anchor;
- (void)showPopover:(NSPopover *)popover relativeToView:(NSView *)anchor;

@end

@interface VLCPlaybackRatePopoverController : VLCPlaybackSettingsPopoverController

+ (NSString *)displayStringForRate:(float)rate;

@end

@interface VLCAudioPopoverController : VLCPlaybackSettingsPopoverController
@end

@interface VLCSubtitlesPopoverController : VLCPlaybackSettingsPopoverController
@end

@interface VLCVideoPopoverController : VLCPlaybackSettingsPopoverController
@end

@interface VLCBookmarksPopoverController : VLCPlaybackSettingsPopoverController
@end

NS_ASSUME_NONNULL_END
