/*****************************************************************************
 * PIPVoutViewController.m: MacOS X interface module
 *****************************************************************************
 * Copyright (C) 2024 VLC authors and VideoLAN
 *
 * Authors: Claudio Cambra <developer@claudiocambra.com>
 *          Maxime Chapelet <umxprime at videolabs dot io>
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

#import "PIPVoutViewController.h"

#import "extensions/NSView+VLCAdditions.h"
#import "playqueue/VLCPlayerController.h"
#import "private/PIPViewController.h"

static const NSTimeInterval PIPTimeTolerance = 0.1;

@implementation PIPVoutViewController
{
    __weak PIPViewController *_pipViewController;
    NSRect _previousBounds;
}

- (instancetype)initWithPIPViewController:(PIPViewController *)pipViewController
                         playerController:(VLCPlayerController *)playerController
{
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _pipViewController = pipViewController;
        NSNotificationCenter * const center = NSNotificationCenter.defaultCenter;
        NSArray<NSNotificationName> * const notifications = @[
            VLCPlayerStateChanged,
            VLCPlayerBufferChanged,
            VLCPlayerCapabilitiesChanged,
            VLCPlayerLengthChanged,
            VLCPlayerRateChanged,
            VLCPlayerTimeAndPositionChanged
        ];
        for (NSNotificationName name in notifications) {
            [center addObserver:self
                       selector:@selector(playerChanged:)
                           name:name
                         object:playerController];
        }
        [self updatePlaybackStateForPlayer:playerController];
    }
    return self;
}

- (void)playerChanged:(NSNotification *)notification
{
    VLCPlayerController * const player = notification.object;
    if ([notification.name isEqualToString:VLCPlayerTimeAndPositionChanged]) {
        PIPViewController * const pip = _pipViewController;
        if (player.length <= 0 || ![pip respondsToSelector:@selector(playbackState)]) {
            return;
        }

        // PiP advances its own clock during playback. Keep paused seeks frame-accurate.
        const NSTimeInterval drift = pip.playbackState.elapsedTime - secf_from_vlc_tick(player.time);
        if (player.playerState == VLC_PLAYER_STATE_PLAYING && fabs(drift) < PIPTimeTolerance) {
            return;
        }
    }
    [self updatePlaybackStateForPlayer:player];
}

- (void)updatePlaybackStateForPlayer:(VLCPlayerController *)player
{
    PIPViewController * const pip = _pipViewController;
    const BOOL playing = player.playerState == VLC_PLAYER_STATE_PLAYING;
    if (![pip respondsToSelector:@selector(updatePlaybackStateUsingBlock:)]) {
        pip.playing = playing;
        return;
    }

    AVPlayerTimeControlStatus status = AVPlayerTimeControlStatusPaused;
    if (playing) {
        status = player.bufferFill < 1.0 ? AVPlayerTimeControlStatusWaitingToPlayAtSpecifiedRate
                                         : AVPlayerTimeControlStatusPlaying;
    }

    const BOOL hasDuration = player.length > 0;
    [pip updatePlaybackStateUsingBlock:^(PIPMutablePlaybackState *state) {
        state.contentType = hasDuration ? PIPContentTypeVideoOnDemand : PIPContentTypeUnknown;
        state.contentDuration = hasDuration ? secf_from_vlc_tick(player.length) : 0;
        state.requiresLinearPlayback = !player.seekable;
        [state setPlaybackRate:player.playbackRate
                   elapsedTime:secf_from_vlc_tick(player.time)
             timeControlStatus:status];
    }];
}

- (void)setView:(NSView *)view
{
    [super setView:view];
    _previousBounds = NSZeroRect;
}

- (void)viewWillAppear
{
    [super viewWillAppear];

    if (self.view.superview) {
        [self.view applyConstraintsToFillSuperview];
    }
}

- (void)viewDidLayout
{
    [super viewDidLayout];

    const NSRect currentBounds = self.view.bounds;
    if (!NSIsEmptyRect(currentBounds) && !NSEqualRects(currentBounds, _previousBounds)) {
        _previousBounds = currentBounds;

        dispatch_async(
            dispatch_get_main_queue(),
            ^{
                if (self.boundsChangeHandler) {
                    self.boundsChangeHandler();
                    self.boundsChangeHandler = nil;
                }
            }
        );
    }
}

@end
