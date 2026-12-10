/*****************************************************************************
 * VLCLibraryArtworkViewTest.m: library artwork layout tests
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

#import "VLCAppKitMockingTestCase.h"

#import "library/VLCLibraryContainerArtworkView.h"
#import "views/VLCUIUnits.h"

#import <QuartzCore/QuartzCore.h>

@interface VLCLibraryArtworkViewTest : VLCAppKitMockingTestCase
@end

@implementation VLCLibraryArtworkViewTest

- (void)testCircularCropUsesHalfTheShorterEdgeAfterResize
{
    const NSRect landscapeFrame = NSMakeRect(0., 0., 160., 120.);
    const NSRect portraitFrame = NSMakeRect(0., 0., 90., 135.);
    VLCImageView * const view = [[VLCImageView alloc] initWithFrame:landscapeFrame];
    // Artist cards enable circular cropping on the image view.
    view.circularArtwork = YES;
    [view layoutSubtreeIfNeeded];

    XCTAssertTrue(view.layer.masksToBounds);
    XCTAssertEqual(view.layer.cornerRadius, NSHeight(landscapeFrame) / 2.);

    view.frame = portraitFrame;
    [view layoutSubtreeIfNeeded];

    XCTAssertEqual(view.layer.cornerRadius, NSWidth(portraitFrame) / 2.);
}

- (void)testTurningOffCircularCropRestoresRoundedCorners
{
    VLCImageView * const view = [[VLCImageView alloc] initWithFrame:NSMakeRect(0, 0, 120, 120)];
    view.circularArtwork = YES;
    [view layoutSubtreeIfNeeded];
    XCTAssertGreaterThan(view.layer.cornerRadius, VLCUIUnits.cornerRadius);

    // Simulate reusing the image view from an artist card for an album.
    view.circularArtwork = NO;
    view.frame = NSMakeRect(0, 0, 200, 100);
    [view layoutSubtreeIfNeeded];

    XCTAssertTrue(view.layer.masksToBounds);
    XCTAssertEqual(view.layer.cornerRadius, VLCUIUnits.cornerRadius);
}

- (void)testLoadingArtworkDoesNotSetTheHeaderArtworkSize
{
    VLCLibraryContainerArtworkView * const artwork = [[VLCLibraryContainerArtworkView alloc] init];
    XCTAssertEqual(artwork.intrinsicContentSize.width, NSViewNoIntrinsicMetric);
    XCTAssertEqual(artwork.intrinsicContentSize.height, NSViewNoIntrinsicMetric);

    artwork.image = [[NSImage alloc] initWithSize:NSMakeSize(2048, 1024)];

    XCTAssertEqual(artwork.intrinsicContentSize.width, NSViewNoIntrinsicMetric);
    XCTAssertEqual(artwork.intrinsicContentSize.height, NSViewNoIntrinsicMetric);
}

@end
