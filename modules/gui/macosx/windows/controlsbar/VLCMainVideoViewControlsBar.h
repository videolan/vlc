/*****************************************************************************
 * VLCMainVideoViewControlsBar.h: MacOS X interface module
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

#import "VLCControlsBarCommon.h"

NS_ASSUME_NONNULL_BEGIN

@interface VLCMainVideoViewControlsBar : VLCControlsBarCommon

@property (readwrite, weak) IBOutlet NSButton *bookmarksButton;
@property (readwrite, weak) IBOutlet NSButton *subtitlesButton;
@property (readwrite, weak) IBOutlet NSButton *audioButton;
@property (readwrite, weak) IBOutlet NSButton *titlesAndChaptersButton;
@property (readwrite, weak) IBOutlet NSButton *videoButton;
@property (readwrite, weak) IBOutlet NSButton *lyricsButton;
@property (readwrite, weak) IBOutlet NSButton *floatOnTopButton;
@property (readwrite, weak) IBOutlet NSButton *playbackRateButton;
@property (readwrite, weak, nullable) IBOutlet NSButton *overflowButton;
@property (readonly) BOOL playbackSettingsShown;

- (IBAction)openPlaybackRate:(id)sender;
- (IBAction)openBookmarks:(id)sender;
- (IBAction)openSubtitlesMenu:(id)sender;
- (IBAction)openAudioMenu:(id)sender;
- (IBAction)openTitlesAndChapters:(id)sender;
- (IBAction)openVideoMenu:(id)sender;
- (IBAction)showOverflowPopover:(id)sender;
- (IBAction)toggleFloatOnTop:(id)sender;
- (IBAction)toggleLyrics:(id)sender;

@end

NS_ASSUME_NONNULL_END
