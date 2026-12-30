/*****************************************************************************
 * VLCVideoFullscreenStartup.h: Video window fullscreen startup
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

#import <Foundation/Foundation.h>

typedef struct {
    BOOL videoWallpaper;
    BOOL hasVideoSplitter;
    BOOL fullscreenPreference;
    BOOL playerFullscreen;
} VLCVideoFullscreenStartup;

static inline void VLCScheduleFullscreenAtStartup(VLCVideoFullscreenStartup startup, dispatch_block_t enterFullscreen)
{
    if (startup.videoWallpaper || startup.hasVideoSplitter)
        return;
    if (!startup.fullscreenPreference && !startup.playerFullscreen)
        return;

    // WindowEnable waits for the main queue while holding window_lock.
    // Setting player fullscreen can synchronously take the same lock again.
    dispatch_async(dispatch_get_main_queue(), enterFullscreen);
}
