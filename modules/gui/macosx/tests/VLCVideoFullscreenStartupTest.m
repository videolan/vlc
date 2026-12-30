/*****************************************************************************
 * VLCVideoFullscreenStartupTest.m: Video window fullscreen startup tests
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

#import "windows/video/VLCVideoFullscreenStartup.h"

@interface VLCVideoFullscreenStartupTest : XCTestCase
@end

@implementation VLCVideoFullscreenStartupTest

- (void)checkStartup:(VLCVideoFullscreenStartup)startup expectsFullscreen:(BOOL)expectsFullscreen
{
    XCTestExpectation * const finished = [self expectationWithDescription:@"Startup request processed"];
    dispatch_async(dispatch_get_main_queue(), ^{
        __block NSUInteger requests = 0;
        VLCScheduleFullscreenAtStartup(startup, ^{
            XCTAssertTrue(NSThread.isMainThread);
            requests++;
        });

        // A synchronous request here would re-enter the locked video output.
        XCTAssertEqual(requests, 0U);
        dispatch_async(dispatch_get_main_queue(), ^{
            XCTAssertEqual(requests, expectsFullscreen ? 1U : 0U);
            [finished fulfill];
        });
    });
    [self waitForExpectations:@[finished] timeout:5.];
}

- (void)testFullscreenPreferenceDefersStartup
{
    const VLCVideoFullscreenStartup startup = { .fullscreenPreference = YES };
    [self checkStartup:startup expectsFullscreen:YES];
}

- (void)testReenabledTrackDefersPlayerFullscreen
{
    const VLCVideoFullscreenStartup startup = { .playerFullscreen = YES };
    [self checkStartup:startup expectsFullscreen:YES];
}

- (void)testPlayerAndPreferenceRequestFullscreenOnlyOnce
{
    const VLCVideoFullscreenStartup startup = { .fullscreenPreference = YES, .playerFullscreen = YES };
    [self checkStartup:startup expectsFullscreen:YES];
}

- (void)testWindowedStartup
{
    const VLCVideoFullscreenStartup startup = { 0 };
    [self checkStartup:startup expectsFullscreen:NO];
}

- (void)testWallpaperSuppressesFullscreen
{
    const VLCVideoFullscreenStartup startup = { .videoWallpaper = YES, .fullscreenPreference = YES };
    [self checkStartup:startup expectsFullscreen:NO];
}

- (void)testSplitterSuppressesFullscreen
{
    const VLCVideoFullscreenStartup startup = { .hasVideoSplitter = YES, .playerFullscreen = YES };
    [self checkStartup:startup expectsFullscreen:NO];
}

@end
