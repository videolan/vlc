/*****************************************************************************
 * VLCPlayerControllerTimersTest.m: Player timer lifetime tests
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

#import <XCTest/XCTest.h>

#import "playqueue/VLCPlayerControllerTimers.h"

static NSTimer *PendingTimer(void)
{
    const NSTimeInterval interval = 60;
    return [NSTimer scheduledTimerWithTimeInterval:interval
                                          repeats:YES
                                            block:^(NSTimer * __unused timer) {}];
}

@interface VLCPlayerControllerTimersTest : XCTestCase
@end

@implementation VLCPlayerControllerTimersTest

- (void)testTerminationInvalidatesAllPendingTimers
{
    VLCPlayerControllerTimers * const timers = [[VLCPlayerControllerTimers alloc] init];
    NSTimer * const playbackEnd = PendingTimer();
    NSTimer * const position = PendingTimer();
    NSTimer * const time = PendingTimer();
    timers.playbackEndTimer = playbackEnd;
    timers.positionTimer = position;
    timers.timeTimer = time;

    [timers terminate];

    XCTAssertTrue(timers.terminated);
    XCTAssertFalse(playbackEnd.valid);
    XCTAssertFalse(position.valid);
    XCTAssertFalse(time.valid);
    XCTAssertNil(timers.playbackEndTimer);
    XCTAssertNil(timers.positionTimer);
    XCTAssertNil(timers.timeTimer);
}

- (void)testQueuedStopCannotSchedulePlaybackEndAfterTermination
{
    XCTestExpectation * const drained = [self expectationWithDescription:@"Player updates drained"];
    dispatch_async(dispatch_get_main_queue(), ^{
        VLCPlayerControllerTimers * const timers = [[VLCPlayerControllerTimers alloc] init];
        [timers enqueueUpdate:^{
            timers.playbackEndTimer = PendingTimer();
        }];
        [timers terminate];
        [timers enqueueUpdate:^{
            XCTFail(@"Accepted a new update after termination");
        }];

        dispatch_async(dispatch_get_main_queue(), ^{
            XCTAssertNil(timers.playbackEndTimer);
            [timers.playbackEndTimer invalidate];
            [drained fulfill];
        });
    });
    [self waitForExpectations:@[drained] timeout:5.];
}

- (void)testPlayerUpdatesReachMainThreadBeforeTermination
{
    XCTestExpectation * const delivered = [self expectationWithDescription:@"Player update delivered"];
    VLCPlayerControllerTimers * const timers = [[VLCPlayerControllerTimers alloc] init];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
        [timers enqueueUpdate:^{
            XCTAssertTrue(NSThread.isMainThread);
            [delivered fulfill];
        }];
    });
    [self waitForExpectations:@[delivered] timeout:5.];
}

@end
