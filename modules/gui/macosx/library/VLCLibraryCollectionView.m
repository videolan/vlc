/*****************************************************************************
 * VLCLibraryCollectionView.m: MacOS X interface module
 *****************************************************************************
 * Copyright (C) 2024 VLC authors and VideoLAN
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

#import "VLCLibraryCollectionView.h"

#import <Carbon/Carbon.h>

#import "library/VLCLibraryCollectionViewDataSource.h"
#import "library/VLCLibraryCollectionViewDelegate.h"
#import "library/VLCLibraryCollectionViewFlowLayout.h"
#import "library/VLCLibraryWindow.h"

#import "views/VLCUIUnits.h"

NSString * const VLCLibraryCollectionViewItemAdjustmentBigger = @"VLCLibraryCollectionViewItemAdjustmentBigger";
NSString * const VLCLibraryCollectionViewItemAdjustmentSmaller = @"VLCLibraryCollectionViewItemAdjustmentSmaller";

@implementation VLCLibraryCollectionView

- (void)layout
{
    // Manually invalidate the collection view layout when we are going to layout the view; this
    // fixes issues with the collection view item size calculations not always being updated when
    // they should be
    [self.collectionViewLayout invalidateLayout];
    [super layout];
}

- (void)keyDown:(NSEvent *)event
{
    const NSEventModifierFlags keyboardModifiers =
        NSEventModifierFlagCommand | NSEventModifierFlagControl | NSEventModifierFlagOption | NSEventModifierFlagShift;
    const BOOL isEnterKey = event.keyCode == kVK_Return || event.keyCode == kVK_ANSI_KeypadEnter;
    if (isEnterKey && !(event.modifierFlags & keyboardModifiers) && [self openSelectedContainer]) {
        return;
    }

    NSString * const characters = event.charactersIgnoringModifiers;
    if (![self.collectionViewLayout isKindOfClass:VLCLibraryCollectionViewFlowLayout.class] ||
        ![self.delegate isKindOfClass:VLCLibraryCollectionViewDelegate.class] ||
        !(event.modifierFlags & NSEventModifierFlagCommand) ||
        characters.length == 0) {
        [super keyDown:event];
        return;
    }

    const unichar key = [characters characterAtIndex:0];
    if (key != '+' && key != '-') {
        [super keyDown:event];
        return;
    }

    VLCLibraryCollectionViewFlowLayout * const layout =
        (VLCLibraryCollectionViewFlowLayout *)self.collectionViewLayout;
    VLCLibraryCollectionViewDelegate * const delegate =
        (VLCLibraryCollectionViewDelegate *)self.delegate;
    VLCCollectionViewItemSizing * const currentRowItemSizing =
        [VLCUIUnits adjustedItemSizingForCollectionView:self
                                                    withLayout:layout
                                          withItemsAspectRatio:delegate.itemsAspectRatio];
    if (currentRowItemSizing.rowItemCount <= VLCUIUnits.collectionViewMinItemsInRow && key == '+') {
        return;
    } else if (currentRowItemSizing.itemSize.width <= VLCUIUnits.collectionViewItemMinimumWidth && key == '-') {
        return;
    }

    NSUserDefaults * const defaults = NSUserDefaults.standardUserDefaults;
    NSInteger collectionViewAdjustment =
        [defaults integerForKey:VLCLibraryCollectionViewItemAdjustmentKey];
    NSNotification *notification;
    if (key == '+') {
        collectionViewAdjustment--;
        notification =
            [NSNotification notificationWithName:VLCLibraryCollectionViewItemAdjustmentBigger
                                          object:self];
    } else if (key == '-') {
        if (currentRowItemSizing.rowItemCount == VLCUIUnits.collectionViewMinItemsInRow && currentRowItemSizing.unclampedRowItemCount <= VLCUIUnits.collectionViewMinItemsInRow) {
            // The adjustment works independently of the size of the collection view, which can lead
            // to situations where the adjustment is very negative and is being clamped to ensure we
            // do not go below the minimum items in row value. However, that means that when trying
            // to make collection view items smaller via a larger adjustment value, the user could
            // press CMD - multiple times before any change is visible to them (this can happen when
            // the collection view size has shrunk, for instance).
            //
            // To work around this we make a big adjustment that immediately provides visual
            // feedback. To do this we calculate what the adjustment must be to get the row item
            // count to be the minimum row item count value + 1.
            //
            // The unclampedRowItemCount is the number of items in row post-adjustment, so we need
            // to retrieve the original, unclamped, unadjusted row item count. We then work out the
            // difference between the unclamped&unadjusted row item count and the minimum row item
            // count:
            //   <adjustment> = <min items in row> - (<unclamped row item count> - <old adjustment>)
            //
            // To finish, we add 1 to visually change the row item count and show more items.
            collectionViewAdjustment = VLCUIUnits.collectionViewMinItemsInRow - (currentRowItemSizing.unclampedRowItemCount - collectionViewAdjustment) + 1;
        } else {
            ++collectionViewAdjustment;
        }
        notification =
            [NSNotification notificationWithName:VLCLibraryCollectionViewItemAdjustmentSmaller
                                          object:self];
    }
    [defaults setInteger:collectionViewAdjustment forKey:VLCLibraryCollectionViewItemAdjustmentKey];
    [NSNotificationCenter.defaultCenter postNotification:notification];
    [self.collectionViewLayout invalidateLayout];
}

- (BOOL)openSelectedContainer
{
    NSWindow * const window = self.window;
    id const dataSource = self.dataSource;
    NSSet<NSIndexPath *> * const selection = self.selectionIndexPaths;
    if (selection.count != 1 ||
        ![window isKindOfClass:VLCLibraryWindow.class] ||
        ![dataSource conformsToProtocol:@protocol(VLCLibraryCollectionViewDataSource)]) {
        return NO;
    }

    NSIndexPath * const indexPath = selection.anyObject;
    if (indexPath.section >= self.numberOfSections ||
        indexPath.item >= [self numberOfItemsInSection:indexPath.section]) {
        return NO;
    }

    id<VLCLibraryCollectionViewDataSource> const libraryDataSource = dataSource;
    VLCLibraryRepresentedItem * const item = [libraryDataSource representedItemsAtIndexPaths:selection
                                                                           forCollectionView:self].firstObject;
    return item != nil && [(VLCLibraryWindow *)window openLibraryContainer:item fromView:self];
}

@end
