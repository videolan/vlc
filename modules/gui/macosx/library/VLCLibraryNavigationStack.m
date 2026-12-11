/*****************************************************************************
 * VLCLibraryNavigationStack.m: MacOS X interface module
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

#import "VLCLibraryNavigationStack.h"

#import "VLCLibraryNavigationEntry.h"
#import "VLCLibraryPage.h"

#import "extensions/NSView+VLCAdditions.h"

@interface VLCLibraryNavigationStack ()
{
    __weak NSView *_targetView;
    __weak NSView *_loadingOverlayView;
    NSMutableArray<VLCLibraryNavigationEntry *> *_entries;
}
@end

@implementation VLCLibraryNavigationStack

- (instancetype)initWithTargetView:(NSView *)targetView loadingOverlayView:(NSView *)loadingOverlayView
{
    self = [super init];
    if (self) {
        _targetView = targetView;
        _loadingOverlayView = loadingOverlayView;
        _entries = [NSMutableArray array];
    }
    return self;
}

- (VLCLibraryPage *)currentPage
{
    return _entries.lastObject.page;
}

- (VLCLibraryNavigationEntry *)originEntry
{
    for (VLCLibraryNavigationEntry * const entry in _entries.reverseObjectEnumerator) {
        if (entry.controller == nil) {
            return entry;
        }
    }
    return nil;
}

- (NSView *)originalView
{
    return self.currentController != nil ? self.originEntry.page.view : nil;
}

- (NSViewController *)currentController
{
    return _entries.lastObject.controller;
}

- (void)replaceRootPage:(VLCLibraryPage *)page
{
    [self dismiss];
    [_entries removeAllObjects];
    if (page != nil) {
        VLCLibraryNavigationEntry * const root = [[VLCLibraryNavigationEntry alloc] init];
        root.page = page;
        [_entries addObject:root];
    }
}

- (void)pushOverlayPage:(VLCLibraryPage *)page
{
    [self dismiss];
    VLCLibraryNavigationEntry * const entry = [[VLCLibraryNavigationEntry alloc] init];
    entry.page = page;
    entry.overlay = YES;
    [_entries addObject:entry];
}

- (BOOL)dismissOverlayForView:(NSView *)view
{
    const NSUInteger index = [_entries indexOfObjectPassingTest:^BOOL(VLCLibraryNavigationEntry * const entry,
                                                                       NSUInteger __unused index,
                                                                       BOOL * __unused stop) {
        return entry.overlay && entry.page.view == view;
    }];
    if (index == NSNotFound) {
        return NO;
    }

    VLCLibraryNavigationEntry * const entry = _entries[index];
    if (entry == self.originEntry) {
        [self dismiss];
    }
    [_entries removeObjectAtIndex:index];
    return YES;
}

- (BOOL)pushController:(NSViewController *)controller
        showsPageTitle:(BOOL)showsPageTitle
              fromView:(NSView *)sourceView
{
    NSView * const currentView = self.currentPage.view;
    NSView * const targetView = _targetView;
    if (targetView == nil ||
        currentView.superview != targetView ||
        ![sourceView isDescendantOf:currentView]) {
        return NO;
    }

    if (self.currentController == nil) {
        // Keep the originating page installed to preserve its selection and scroll position.
        _entries.lastObject.focusView = sourceView;
        currentView.hidden = YES;
    } else {
        [currentView removeFromSuperview];
    }

    VLCLibraryNavigationEntry * const detail = [[VLCLibraryNavigationEntry alloc] init];
    detail.controller = controller;
    detail.page = [[VLCLibraryPage alloc] initWithView:controller.view showsPageTitle:showsPageTitle];
    [_entries addObject:detail];
    [self showCurrentView];
    return YES;
}

- (void)goBack
{
    if (self.currentController == nil) {
        return;
    }

    [self.currentPage.view removeFromSuperview];
    [_entries removeLastObject];
    if (self.currentController != nil) {
        [self showCurrentView];
        return;
    }

    self.currentPage.view.hidden = NO;
    NSView * const focusView = _entries.lastObject.focusView;
    _entries.lastObject.focusView = nil;
    NSWindow * const window = _targetView.window;
    if (focusView != nil && focusView.window == window) {
        [window makeFirstResponder:focusView];
    }
}

- (BOOL)dismissFromView:(NSView *)view
{
    if (self.currentController == nil || ![self.originEntry.focusView isDescendantOf:view]) {
        return NO;
    }

    [self dismiss];
    return YES;
}

- (void)dismiss
{
    if (self.currentController == nil) {
        return;
    }

    [self.currentPage.view removeFromSuperview];
    while (self.currentController != nil) {
        [_entries removeLastObject];
    }
    self.currentPage.view.hidden = NO;
    _entries.lastObject.focusView = nil;
}

- (void)showCurrentView
{
    NSView * const targetView = _targetView;
    NSView * const overlay = _loadingOverlayView;
    NSView * const view = self.currentPage.view;
    view.translatesAutoresizingMaskIntoConstraints = NO;
    if (overlay.superview == targetView) {
        [targetView addSubview:view
                    positioned:NSWindowBelow
                    relativeTo:overlay];
    } else {
        [targetView addSubview:view];
    }
    [view applyConstraintsToFillSuperview];
}

@end
