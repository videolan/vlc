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

- (NSView *)originalView
{
    return _entries.firstObject.originalView;
}

- (NSViewController *)currentController
{
    return _entries.lastObject.controller;
}

- (BOOL)pushController:(NSViewController *)controller fromView:(NSView *)sourceView
{
    NSView * const targetView = _targetView;
    if (targetView == nil || sourceView == targetView || ![sourceView isDescendantOf:targetView]) {
        return NO;
    }

    if (_entries.count == 0) {
        // The grid can be nested in a page that also contains a search field.
        // Hide the whole page, and keep the grid as the Back focus target.
        NSView *originalView = sourceView;
        while (originalView.superview != targetView) {
            originalView = originalView.superview;
        }

        // Keep the original screen installed to preserve its selection and scroll position.
        VLCLibraryNavigationEntry * const root = [[VLCLibraryNavigationEntry alloc] init];
        root.originalView = originalView;
        root.focusView = sourceView;
        [_entries addObject:root];
        originalView.hidden = YES;
    } else {
        NSView * const currentView = self.currentController.view;
        // The hidden original page is still attached to the target.
        // Only the active detail page can open another detail.
        if (![sourceView isDescendantOf:currentView]) {
            return NO;
        }
        [currentView removeFromSuperview];
    }

    VLCLibraryNavigationEntry * const detail = [[VLCLibraryNavigationEntry alloc] init];
    detail.controller = controller;
    [_entries addObject:detail];
    [self showCurrentView];
    return YES;
}

- (void)goBack
{
    if (self.currentController == nil) {
        return;
    }

    [self.currentController.view removeFromSuperview];
    [_entries removeLastObject];
    if (self.currentController != nil) {
        [self showCurrentView];
        return;
    }

    NSView * const focusView = _entries.firstObject.focusView;
    [self dismiss];
    NSWindow * const window = _targetView.window;
    if (focusView.window == window) {
        [window makeFirstResponder:focusView];
    }
}

- (BOOL)dismissFromView:(NSView *)view
{
    if (![_entries.firstObject.focusView isDescendantOf:view]) {
        return NO;
    }

    [self dismiss];
    return YES;
}

- (void)dismiss
{
    [self.currentController.view removeFromSuperview];
    self.originalView.hidden = NO;
    [_entries removeAllObjects];
}

- (void)showCurrentView
{
    NSView * const targetView = _targetView;
    NSView * const overlay = _loadingOverlayView;
    NSView * const view = self.currentController.view;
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
