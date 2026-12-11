/*****************************************************************************
 * VLCLibraryNavigationStackTest.m: Library page navigation tests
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
#import "library/VLCLibraryPage.h"

static const NSInteger VLCNavigationTestRowCount = 30;
static const NSInteger VLCNavigationTestSelectedRow = 15;

static NSViewController *VLCNavigationTestController(void)
{
    NSViewController * const controller = [[NSViewController alloc] init];
    controller.view = [[NSView alloc] initWithFrame:NSZeroRect];
    return controller;
}

@interface VLCLibraryNavigationStackTest : VLCAppKitMockingTestCase <NSTableViewDataSource>
{
    NSWindow *_window;
    NSView *_targetView;
    NSView *_originalView;
    VLCLibraryPage *_rootPage;
    NSView *_overlayView;
    NSScrollView *_scrollView;
    NSTableView *_tableView;
    VLCLibraryNavigationStack *_stack;
}
@end

@implementation VLCLibraryNavigationStackTest

- (void)setUp
{
    [super setUp];
    const NSRect frame = NSMakeRect(0., 0., 480., 320.);
    _window = [[NSWindow alloc] initWithContentRect:frame
                                          styleMask:NSWindowStyleMaskTitled
                                            backing:NSBackingStoreBuffered
                                              defer:NO];
    _window.releasedWhenClosed = NO;
    _targetView = _window.contentView;
    _originalView = [[NSView alloc] initWithFrame:_targetView.bounds];
    [_targetView addSubview:_originalView];

    _scrollView = [[NSScrollView alloc] initWithFrame:_originalView.bounds];
    _scrollView.hasVerticalScroller = YES;
    [_originalView addSubview:_scrollView];
    _tableView = [[NSTableView alloc] initWithFrame:_scrollView.contentView.bounds];
    [_tableView addTableColumn:[[NSTableColumn alloc] initWithIdentifier:@"tracks"]];
    _tableView.headerView = nil;
    _tableView.dataSource = self;
    _scrollView.documentView = _tableView;
    [_tableView reloadData];

    _overlayView = [[NSView alloc] initWithFrame:_targetView.bounds];
    [_targetView addSubview:_overlayView];
    _overlayView.hidden = YES;
    _stack = [[VLCLibraryNavigationStack alloc] initWithTargetView:_targetView loadingOverlayView:_overlayView];
    _rootPage = [[VLCLibraryPage alloc] initWithView:_originalView showsPageTitle:YES];
    [_stack replaceRootPage:_rootPage];
}

- (void)tearDown
{
    [_window close];
    [super tearDown];
}

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView
{
    return VLCNavigationTestRowCount;
}

- (void)testNestedBackRestoresTheOriginalPageSelectionScrollAndFocus
{
    [_tableView selectRowIndexes:[NSIndexSet indexSetWithIndex:VLCNavigationTestSelectedRow] byExtendingSelection:NO];
    [_tableView scrollRowToVisible:VLCNavigationTestSelectedRow];
    const NSPoint originalScrollPosition = _scrollView.contentView.bounds.origin;
    XCTAssertGreaterThan(originalScrollPosition.y, 0.);

    NSViewController * const firstPage = VLCNavigationTestController();
    NSView * const nestedSource = [[NSView alloc] initWithFrame:NSZeroRect];
    [firstPage.view addSubview:nestedSource];
    NSViewController * const secondPage = VLCNavigationTestController();

    XCTAssertTrue([_stack pushController:firstPage showsPageTitle:NO fromView:_tableView]);
    XCTAssertEqual(_stack.originalView, _originalView);
    XCTAssertEqual(_stack.currentController, firstPage);
    XCTAssertEqual(_stack.currentPage.view, firstPage.view);
    XCTAssertFalse(_stack.currentPage.showsPageTitle);
    XCTAssertEqual(_originalView.superview, _targetView);
    XCTAssertTrue(_originalView.hidden);
    XCTAssertEqualObjects(_targetView.subviews, (@[_originalView, firstPage.view, _overlayView]));

    XCTAssertTrue([_stack pushController:secondPage showsPageTitle:YES fromView:nestedSource]);
    XCTAssertEqual(_stack.originalView, _originalView);
    XCTAssertEqual(_stack.currentController, secondPage);
    XCTAssertEqual(_stack.currentPage.view, secondPage.view);
    XCTAssertTrue(_stack.currentPage.showsPageTitle);
    XCTAssertNil(firstPage.view.superview);
    XCTAssertEqualObjects(_targetView.subviews, (@[_originalView, secondPage.view, _overlayView]));

    [_stack goBack];
    XCTAssertEqual(_stack.originalView, _originalView);
    XCTAssertEqual(_stack.currentController, firstPage);
    XCTAssertEqual(_stack.currentPage.view, firstPage.view);
    XCTAssertFalse(_stack.currentPage.showsPageTitle);
    XCTAssertNil(secondPage.view.superview);
    XCTAssertTrue(_originalView.hidden);
    XCTAssertEqualObjects(_targetView.subviews, (@[_originalView, firstPage.view, _overlayView]));

    [_stack goBack];
    XCTAssertNil(_stack.originalView);
    XCTAssertNil(_stack.currentController);
    XCTAssertEqual(_stack.currentPage, _rootPage);
    XCTAssertNil(firstPage.view.superview);
    XCTAssertFalse(_originalView.hidden);
    XCTAssertEqualObjects(_targetView.subviews, (@[_originalView, _overlayView]));
    XCTAssertEqual(_window.firstResponder, _tableView);
    XCTAssertEqual(_tableView.selectedRow, VLCNavigationTestSelectedRow);
    XCTAssertTrue(NSEqualPoints(_scrollView.contentView.bounds.origin, originalScrollPosition));
}

- (void)testItRejectsSourcesOutsideTheCurrentPage
{
    NSViewController * const rejectedPage = VLCNavigationTestController();
    NSView * const detachedSource = [[NSView alloc] initWithFrame:NSZeroRect];
    XCTAssertFalse([_stack pushController:rejectedPage showsPageTitle:NO fromView:detachedSource]);
    XCTAssertFalse([_stack pushController:rejectedPage showsPageTitle:NO fromView:_targetView]);
    XCTAssertNil(_stack.originalView);
    XCTAssertEqual(_stack.currentPage, _rootPage);
    XCTAssertFalse(_originalView.hidden);

    NSViewController * const firstPage = VLCNavigationTestController();
    NSViewController * const secondPage = VLCNavigationTestController();
    XCTAssertTrue([_stack pushController:firstPage showsPageTitle:NO fromView:_tableView]);
    XCTAssertTrue([_stack pushController:secondPage showsPageTitle:NO fromView:firstPage.view]);

    XCTAssertFalse([_stack pushController:rejectedPage showsPageTitle:NO fromView:firstPage.view]);
    XCTAssertFalse([_stack pushController:rejectedPage showsPageTitle:NO fromView:_tableView]);
    XCTAssertFalse([_stack pushController:rejectedPage showsPageTitle:NO fromView:_overlayView]);
    XCTAssertNil(rejectedPage.view.superview);
    XCTAssertEqual(_stack.currentController, secondPage);
    XCTAssertEqualObjects(_targetView.subviews, (@[_originalView, secondPage.view, _overlayView]));
}

- (void)testDismissingNestedPagesAllowsNavigationFromAReplacementOriginalPage
{
    NSViewController * const firstPage = VLCNavigationTestController();
    NSViewController * const secondPage = VLCNavigationTestController();
    XCTAssertTrue([_stack pushController:firstPage showsPageTitle:NO fromView:_tableView]);
    XCTAssertTrue([_stack pushController:secondPage showsPageTitle:NO fromView:firstPage.view]);

    [_stack dismiss];
    XCTAssertNil(_stack.originalView);
    XCTAssertNil(_stack.currentController);
    XCTAssertFalse(_originalView.hidden);
    XCTAssertNil(firstPage.view.superview);
    XCTAssertNil(secondPage.view.superview);

    [_originalView removeFromSuperview];
    NSView * const replacementView = [[NSView alloc] initWithFrame:_targetView.bounds];
    [_targetView addSubview:replacementView positioned:NSWindowBelow relativeTo:_overlayView];
    VLCLibraryPage * const replacementPage = [[VLCLibraryPage alloc] initWithView:replacementView showsPageTitle:NO];
    [_stack replaceRootPage:replacementPage];
    XCTAssertTrue([_stack pushController:firstPage showsPageTitle:NO fromView:replacementView]);
    XCTAssertEqual(_stack.originalView, replacementView);
    XCTAssertTrue(replacementView.hidden);

    [_stack goBack];
    XCTAssertNil(_stack.originalView);
    XCTAssertNil(_stack.currentController);
    XCTAssertEqual(_stack.currentPage, replacementPage);
    XCTAssertFalse(replacementView.hidden);
    XCTAssertEqualObjects(_targetView.subviews, (@[replacementView, _overlayView]));
}

@end
