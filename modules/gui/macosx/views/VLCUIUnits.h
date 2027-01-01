/*****************************************************************************
 * VLCUIUnits.h: MacOS X interface module
 *****************************************************************************
 * Copyright (C) 2022 VLC authors and VideoLAN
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

#import <Cocoa/Cocoa.h>

@class VLCLibraryCollectionViewFlowLayout;

typedef NS_ENUM(NSUInteger, VLCLibraryCollectionViewItemAspectRatio) {
    VLCLibraryCollectionViewItemAspectRatioDefaultItem = 0,
    VLCLibraryCollectionViewItemAspectRatioVideoItem,
};

typedef NS_ENUM(NSInteger, VLCSpacingToken) {
    VLCSpacingTokenNone = 0,
    VLCSpacingTokenSmall = 1,   // smallSpacing (4pt)
    VLCSpacingTokenMedium = 2,  // mediumSpacing (8pt)
    VLCSpacingTokenLarge = 3    // largeSpacing (16pt)
};

NS_ASSUME_NONNULL_BEGIN

extern NSString * const VLCLibraryCollectionViewItemAdjustmentKey;

@interface VLCCollectionViewItemSizing: NSObject

@property (readwrite) NSInteger unclampedRowItemCount;
@property (readwrite) NSUInteger rowItemCount;
@property (readwrite) NSSize itemSize;

@end

@interface VLCUIUnits : NSObject

// Note that these values are not necessarily linked to the layout defined in the .xib files.
// If the spacing in the layout is changed you will want to change these values too.
@property (class, readonly) const CGFloat extraLargeSpacing;
@property (class, readonly) const CGFloat largeSpacing;
@property (class, readonly) const CGFloat mediumSpacing;
@property (class, readonly) const CGFloat smallSpacing;
@property (class, readonly) const CGFloat extraSmallSpacing;
@property (class, readonly) const CGFloat compactControlPadding;

@property (class, readonly) const CGFloat cornerRadius;
@property (class, readonly) const CGFloat mediumCornerRadius;
@property (class, readonly) const CGFloat largeCornerRadius;

@property (class, readonly) const CGFloat borderThickness;
@property (class, readonly) const CGFloat dashedBorderDashLength;
@property (class, readonly) const CGFloat dashedBorderDashSpacing;

@property (class, readonly) const CGFloat disabledOpacity;

// Minimum mouse movement, in points, before a click becomes a drag.
@property (class, readonly) const CGFloat mouseDragThreshold;

// Common icon, illustration and action-button sizes.
@property (class, readonly) const CGFloat smallIconSize;
@property (class, readonly) const CGFloat mediumIconSize;
@property (class, readonly) const CGFloat largeIconSize;
@property (class, readonly) const CGFloat smallIconButtonSize;
@property (class, readonly) const CGFloat largeIconContainerSize;
@property (class, readonly) const CGFloat largeIllustrationSize;
@property (class, readonly) const CGFloat largeActionButtonHeight;
@property (class, readonly) const CGFloat actionButtonCompactWidthThreshold;
@property (class, readonly) const CGFloat actionButtonNarrowWidthThreshold;
@property (class, readonly) const NSUInteger actionButtonMaximumTitleLines;

@property (class, readonly) const CGFloat scrollBarSmallSideSize;

@property (class, readonly) const CGFloat largeTableViewRowHeight;
@property (class, readonly) const CGFloat mediumTableViewRowHeight;
@property (class, readonly) const CGFloat smallTableViewRowHeight;
@property (class, readonly) const CGFloat videoLibraryTableViewRowHeight;
@property (class, readonly) const CGFloat mediumDetailSupplementaryViewCollectionViewWidth;
@property (class, readonly) const CGFloat mediumDetailSupplementaryViewCollectionViewHeight;
@property (class, readonly) const CGFloat largeDetailSupplementaryViewCollectionViewWidth;
@property (class, readonly) const CGFloat largeDetailSupplementaryViewCollectionViewHeight;

// NOTE: These will need to be changed after changes to the VLCMediaItemCollectionViewItem XIB
@property (class, readonly) const CGFloat mediaItemCollectionViewItemFooterTextHeight;
@property (class, readonly) const CGFloat videoItemCollectionViewImageViewAspectRatioMultiplier;
@property (class, readonly) const CGFloat defaultMediaItemCollectionViewItemWidth;
@property (class, readonly) const NSSize defaultMediaItemCollectionViewItemSize;
@property (class, readonly) const NSSize defaultVideoItemCollectionViewItemSize;

@property (class, readonly) const NSSize libraryCompactCardSize;

@property (class, readonly) const CGFloat dynamicCollectionViewItemMinimumWidth;
@property (class, readonly) const CGFloat dynamicCollectionViewItemMaximumWidth;
@property (class, readonly) const CGFloat collectionViewItemMinimumWidth;
@property (class, readonly) const unsigned short collectionViewMinItemsInRow;

@property (class, readonly) const CGFloat collectionViewItemSpacing;
@property (class, readonly) const NSEdgeInsets collectionViewSectionInsets;

@property (class, readonly) const CGFloat carouselViewVideoItemViewWidth;
@property (class, readonly) const CGFloat carouselViewItemViewHeight;

// Home drop-area layout.
@property (class, readonly) const CGFloat libraryHomeActionsMinimumHeight;
@property (class, readonly) const CGFloat libraryHomeActionsNarrowWidthThreshold;
@property (class, readonly) const CGFloat libraryHomeActionsGridWidthMultiplier;
@property (class, readonly) const CGFloat libraryHomeActionsLogoWidthMultiplier;

@property (class, readonly) const NSEdgeInsets libraryViewScrollViewContentInsets;
@property (class, readonly) const NSEdgeInsets libraryViewScrollViewDetailListContentInsets;
@property (class, readonly) const NSEdgeInsets libraryViewScrollViewDetailGridContentInsets;
@property (class, readonly) const NSEdgeInsets libraryViewScrollViewScrollerInsets;

@property (class, readonly) const CGFloat libraryWindowContentSafeTopInset;
@property (class, readonly) const CGFloat libraryToolbarSectionTitleMaximumWidth;

@property (class, readonly) const CGFloat controlsFadeAnimationDuration;

@property (class, readonly) const CGFloat libraryWindowControlsBarHeight;
@property (class, readonly) const CGFloat libraryWindowControlsBarNarrowWidthThreshold;

@property (class, readonly) const CGFloat librarySplitViewSelectionViewMinimumWidth;
@property (class, readonly) const CGFloat librarySplitViewSelectionViewDefaultWidth;
@property (class, readonly) const CGFloat librarySplitViewMainViewMinimumWidth;
@property (class, readonly) const CGFloat libraryWindowNavSidebarMinWidth;
@property (class, readonly) const CGFloat libraryWindowNavSidebarMaxWidth;
@property (class, readonly) const CGFloat libraryWindowPlayQueueSidebarMinWidth;
@property (class, readonly) const CGFloat libraryWindowPlayQueueSidebarMaxWidth;

@property (class, readonly) const CGFloat largePlaybackControlButtonSize;
@property (class, readonly) const CGFloat mediumPlaybackControlButtonSize;
@property (class, readonly) const CGFloat smallPlaybackControlButtonSize;

@property (class, readonly) const CGFloat playbackSettingsPopoverControlColumnWidth;
@property (class, readonly) const CGFloat playbackSettingsPopoverMinimumContentWidth;

@property (class, readonly) const CGFloat playbackPopoverRowHeight;
@property (class, readonly) const CGFloat playbackPopoverNameColumnWidth;
@property (class, readonly) const CGFloat playbackPopoverTimeColumnWidth;

@property (class, readonly) const CGFloat sliderTickThickness;

+ (const NSSize)adjustedCollectionViewItemSizeForCollectionView:(NSCollectionView *)collectionView
                                                     withLayout:(VLCLibraryCollectionViewFlowLayout *)collectionViewLayout
                                           withItemsAspectRatio:(VLCLibraryCollectionViewItemAspectRatio)itemsAspectRatio;

+ (VLCCollectionViewItemSizing *)adjustedItemSizingForCollectionView:(NSCollectionView *)collectionView
                                                          withLayout:(VLCLibraryCollectionViewFlowLayout *)collectionViewLayout
                                                withItemsAspectRatio:(VLCLibraryCollectionViewItemAspectRatio)itemsAspectRatio;

@end

NS_ASSUME_NONNULL_END
