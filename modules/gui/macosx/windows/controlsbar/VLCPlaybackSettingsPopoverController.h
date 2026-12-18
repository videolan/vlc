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
#import <vlc_es.h>

@class VLCPlayerController;
@class VLCTrackMetaData;

NS_ASSUME_NONNULL_BEGIN

@interface VLCPlaybackSettingsPopoverController : NSViewController

- (instancetype)initWithPlayerController:(VLCPlayerController *)playerController;
- (void)prepareForPopover:(NSPopover *)popover relativeToView:(NSView *)anchor;
- (void)showPopover:(NSPopover *)popover relativeToView:(NSView *)anchor;

#pragma mark - Subclass support

@property (nonatomic, readonly) VLCPlayerController *playerController;
@property (nonatomic, weak, readonly, nullable) NSPopover *popover;
@property (nonatomic, weak, readonly, nullable) NSView *anchor;

- (BOOL)isPopoverVisible;
- (void)refresh;
- (void)playbackChanged:(NSNotification *)notification;
- (vout_thread_t * _Nullable)videoOutput;
- (enum es_format_category_e)delayCategory;

- (NSView *)delayControlWithLabel:(NSString *)label resetLabel:(NSString *)resetLabel;
- (NSPopUpButton *)popUpWithLabel:(NSTextField *)label action:(SEL)action;
- (NSMenuItem *)addItemToPopUp:(NSPopUpButton *)popup
                         title:(NSString *)title
             representedObject:(nullable id)representedObject;
- (NSMenuItem *)addTrack:(VLCTrackMetaData *)track
                category:(enum es_format_category_e)category
                 toPopUp:(NSPopUpButton *)popup;
- (NSGridView *)setUpRows:(NSArray<NSArray<NSView *> *> *)rows footerButton:(nullable NSButton *)footerButton;
- (void)installPopoverContent:(NSView *)content;

@end

NS_ASSUME_NONNULL_END
