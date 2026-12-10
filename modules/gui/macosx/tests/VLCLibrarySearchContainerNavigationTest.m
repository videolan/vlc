/*****************************************************************************
 * VLCLibrarySearchContainerNavigationTest.m: navigation from library search results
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

#import "VLCAppKitMockingTestCase.h"

#import "library/VLCLibraryNavigationStack.h"

static NSViewController *SearchResultDetails(void)
{
    NSViewController * const controller = [[NSViewController alloc] init];
    controller.view = [[NSView alloc] init];
    return controller;
}

@interface VLCLibrarySearchContainerNavigationTest : VLCAppKitMockingTestCase
{
    NSView *_targetView;
    VLCLibraryNavigationStack *_stack;
}
@end

@implementation VLCLibrarySearchContainerNavigationTest

- (void)setUp
{
    [super setUp];
    _targetView = [[NSView alloc] init];
    _stack = [[VLCLibraryNavigationStack alloc] initWithTargetView:_targetView loadingOverlayView:nil];
}

- (void)testDismissingDedicatedSearchDetailsRestoresTheEnclosingPage
{
    NSView * const searchPage = [[NSView alloc] init];
    NSView * const searchResults = [[NSView alloc] init];
    NSCollectionView * const resultGrid = [[NSCollectionView alloc] init];
    [_targetView addSubview:searchPage];
    [searchPage addSubview:searchResults];
    [searchResults addSubview:resultGrid];

    NSViewController * const resultDetail = SearchResultDetails();
    NSViewController * const nestedDetail = SearchResultDetails();
    XCTAssertTrue([_stack pushController:resultDetail fromView:resultGrid]);
    XCTAssertTrue([_stack pushController:nestedDetail fromView:resultDetail.view]);
    XCTAssertEqual(_stack.originalView, searchPage);
    XCTAssertTrue(searchPage.hidden);
    XCTAssertFalse(searchResults.hidden);

    XCTAssertTrue([_stack dismissFromView:searchResults]);
    XCTAssertFalse(searchPage.hidden);
    XCTAssertEqualObjects(_targetView.subviews, (@[searchPage]));
    XCTAssertEqual(resultGrid.superview, searchResults);
    XCTAssertNil(_stack.currentController);
}

- (void)testDismissingSearchOverlayDetailsRestoresTheOverlay
{
    NSView * const mainPage = [[NSView alloc] init];
    NSView * const searchOverlay = [[NSView alloc] init];
    NSCollectionView * const resultGrid = [[NSCollectionView alloc] init];
    [_targetView addSubview:mainPage];
    [_targetView addSubview:searchOverlay];
    [searchOverlay addSubview:resultGrid];

    NSViewController * const resultDetail = SearchResultDetails();
    XCTAssertTrue([_stack pushController:resultDetail fromView:resultGrid]);
    XCTAssertEqual(_stack.originalView, searchOverlay);
    XCTAssertTrue(searchOverlay.hidden);

    XCTAssertTrue([_stack dismissFromView:searchOverlay]);
    XCTAssertFalse(searchOverlay.hidden);
    XCTAssertEqualObjects(_targetView.subviews, (@[mainPage, searchOverlay]));
    XCTAssertEqual(resultGrid.superview, searchOverlay);
    XCTAssertNil(_stack.currentController);
}

- (void)testDismissingSearchDetailsLeavesAnUnrelatedNavigationSourceOpen
{
    NSView * const originalPage = [[NSView alloc] init];
    NSView * const searchResults = [[NSView alloc] init];
    NSCollectionView * const mainGrid = [[NSCollectionView alloc] init];
    [_targetView addSubview:originalPage];
    [originalPage addSubview:searchResults];
    [originalPage addSubview:mainGrid];

    NSViewController * const libraryDetail = SearchResultDetails();
    XCTAssertTrue([_stack pushController:libraryDetail fromView:mainGrid]);
    XCTAssertTrue(originalPage.hidden);

    XCTAssertFalse([_stack dismissFromView:searchResults]);
    XCTAssertEqual(_stack.currentController, libraryDetail);
    XCTAssertEqual(libraryDetail.view.superview, _targetView);
    XCTAssertTrue(originalPage.hidden);

    [_stack dismiss];
    XCTAssertFalse([_stack dismissFromView:searchResults]);
}

@end
