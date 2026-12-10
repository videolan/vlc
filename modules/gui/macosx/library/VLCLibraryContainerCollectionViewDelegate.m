/*****************************************************************************
 * VLCLibraryContainerCollectionViewDelegate.m: MacOS X interface module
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

#import "VLCLibraryContainerCollectionViewDelegate.h"

#import "extensions/NSString+Helpers.h"

#import "VLCLibraryCollectionViewDataSource.h"
#import "VLCLibraryCollectionViewItem.h"
#import "VLCLibraryContainerViewController.h"
#import "VLCLibraryDataTypes.h"
#import "VLCLibraryRepresentedItem.h"
#import "VLCLibraryWindow.h"

@interface VLCLibraryContainerCollectionViewDelegate () <NSGestureRecognizerDelegate>
@end

@implementation VLCLibraryContainerCollectionViewDelegate

- (instancetype)initWithCollectionView:(NSCollectionView *)collectionView
{
    self = [super init];
    if (self) {
        NSClickGestureRecognizer * const gesture = [[NSClickGestureRecognizer alloc] initWithTarget:self
                                                                                             action:@selector(activateContainer:)];
        gesture.delegate = self;
        [collectionView addGestureRecognizer:gesture];
    }
    return self;
}

- (nullable VLCLibraryRepresentedItem *)collectionView:(NSCollectionView *)collectionView
                                  containerAtIndexPath:(nullable NSIndexPath *)indexPath
{
    id const dataSource = collectionView.dataSource;
    if (indexPath == nil ||
        indexPath.section >= collectionView.numberOfSections ||
        indexPath.item >= [collectionView numberOfItemsInSection:indexPath.section] ||
        ![dataSource conformsToProtocol:@protocol(VLCLibraryCollectionViewDataSource)]) {
        return nil;
    }

    id<VLCLibraryCollectionViewDataSource> const libraryDataSource = dataSource;
    id<VLCMediaLibraryItemProtocol> const item = [libraryDataSource libraryItemAtIndexPath:indexPath
                                                                         forCollectionView:collectionView];
    if (![VLCLibraryContainerViewController canPresentLibraryItem:item]) {
        return nil;
    }

    return [libraryDataSource representedItemsAtIndexPaths:[NSSet setWithObject:indexPath]
                                         forCollectionView:collectionView].firstObject;
}

- (BOOL)collectionView:(NSCollectionView *)collectionView openContainerAtIndexPath:(NSIndexPath *)indexPath
{
    NSWindow * const window = collectionView.window;
    if (![window isKindOfClass:VLCLibraryWindow.class]) {
        return NO;
    }

    VLCLibraryRepresentedItem * const item = [self collectionView:collectionView containerAtIndexPath:indexPath];
    VLCLibraryWindow * const libraryWindow = (VLCLibraryWindow *)window;
    return item != nil && [libraryWindow openLibraryContainer:item fromView:collectionView];
}

- (BOOL)collectionView:(NSCollectionView *)collectionView handleKeyDown:(NSEvent *)event
{
    NSString * const characters = event.charactersIgnoringModifiers;
    const NSEventModifierFlags modifiers =
        NSEventModifierFlagControl | NSEventModifierFlagCommand | NSEventModifierFlagShift | NSEventModifierFlagOption;
    NSSet<NSIndexPath *> * const selection = collectionView.selectionIndexPaths;
    if (characters.length != 1 || (event.modifierFlags & modifiers) != 0 || selection.count != 1) {
        return NO;
    }

    const unichar key = [characters characterAtIndex:0];
    const BOOL isEnterKey = key == NSCarriageReturnCharacter || key == NSEnterCharacter;
    return isEnterKey && [self collectionView:collectionView openContainerAtIndexPath:selection.anyObject];
}

- (BOOL)gestureRecognizer:(NSGestureRecognizer *)gestureRecognizer shouldAttemptToRecognizeWithEvent:(NSEvent *)event
{
    const NSEventModifierFlags modifiers =
        NSEventModifierFlagControl | NSEventModifierFlagCommand | NSEventModifierFlagShift | NSEventModifierFlagOption;
    if ((event.modifierFlags & modifiers) != 0) {
        return NO;
    }

    NSCollectionView * const collectionView = (NSCollectionView *)gestureRecognizer.view;
    const NSPoint location = [collectionView.superview convertPoint:event.locationInWindow fromView:nil];
    for (NSView *hit = [collectionView hitTest:location]; hit != nil && hit != collectionView; hit = hit.superview) {
        if ([hit isKindOfClass:NSButton.class]) {
            return NO;
        }
    }

    const NSPoint itemLocation = [collectionView convertPoint:event.locationInWindow fromView:nil];
    NSIndexPath * const indexPath = [collectionView indexPathForItemAtPoint:itemLocation];
    return [self collectionView:collectionView containerAtIndexPath:indexPath] != nil;
}

- (void)activateContainer:(NSClickGestureRecognizer *)gesture
{
    NSCollectionView * const collectionView = (NSCollectionView *)gesture.view;
    NSIndexPath * const indexPath = [collectionView indexPathForItemAtPoint:[gesture locationInView:collectionView]];
    if (indexPath != nil) {
        [self collectionView:collectionView openContainerAtIndexPath:indexPath];
    }
}

- (void)collectionView:(NSCollectionView *)collectionView
       willDisplayItem:(NSCollectionViewItem *)viewItem
forRepresentedObjectAtIndexPath:(NSIndexPath *)indexPath
{
    VLCLibraryRepresentedItem * const item = [self collectionView:collectionView containerAtIndexPath:indexPath];
    if ([viewItem isKindOfClass:VLCLibraryCollectionViewItem.class]) {
        ((VLCLibraryCollectionViewItem *)viewItem).deselectWhenClickedIfSelected = item == nil;
    }
    if (item == nil) {
        return;
    }

    viewItem.view.accessibilityElement = YES;
    viewItem.view.accessibilityLabel = item.item.displayString;
    viewItem.view.accessibilityRole = NSAccessibilityGroupRole;
    __weak typeof(self) weakSelf = self;
    __weak NSCollectionViewItem * const weakViewItem = viewItem;
    __weak NSCollectionView * const weakCollectionView = collectionView;
    NSAccessibilityCustomAction * const action =
        [[NSAccessibilityCustomAction alloc] initWithName:_NS("Open")
                                                  handler:^BOOL{
            NSCollectionView * const grid = weakCollectionView;
            NSCollectionViewItem * const currentItem = weakViewItem;
            NSIndexPath * const currentPath = currentItem != nil ? [grid indexPathForItem:currentItem] : nil;
            return currentPath != nil && [weakSelf collectionView:grid openContainerAtIndexPath:currentPath];
        }];
    viewItem.view.accessibilityCustomActions = @[action];
}

- (BOOL)collectionView:(NSCollectionView *)collectionView showsInlineDetailsForItemAtIndexPath:(NSIndexPath *)indexPath
{
    return [self collectionView:collectionView containerAtIndexPath:indexPath] == nil;
}

@end
