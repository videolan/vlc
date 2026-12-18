/*****************************************************************************
 * PIPMutablePlaybackState.h: Picture in Picture private API
 *****************************************************************************
 * Copyright (C) 2026 VLC authors and VideoLAN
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

#import <AVFoundation/AVPlayer.h>

#import "PIPPlaybackState.h"

NS_ASSUME_NONNULL_BEGIN

@interface PIPMutablePlaybackState : PIPPlaybackState

@property (nonatomic) PIPContentType contentType;
@property (nonatomic) NSTimeInterval contentDuration;
@property (nonatomic) BOOL requiresLinearPlayback;

- (void)setPlaybackRate:(double)rate
            elapsedTime:(NSTimeInterval)elapsedTime
      timeControlStatus:(AVPlayerTimeControlStatus)status;

@end

NS_ASSUME_NONNULL_END
