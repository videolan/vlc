/*****************************************************************************
 * VLCLibraryCollectionViewItem.m: MacOS X interface module
 *****************************************************************************
 * Copyright (C) 2026 VLC authors and VideoLAN
 *
 * Authors: Felix Paul Kühne <fkuehne # videolan -dot- org>
 *          Claudio Cambra <developer@claudiocambra.com>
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

#import "VLCLibraryCollectionViewItem.h"

#import "extensions/NSColor+VLCAdditions.h"
#import "extensions/NSString+Helpers.h"

#import "library/VLCLibraryCollectionViewDataSource.h"
#import "library/VLCLibraryCollectionViewFlowLayout.h"
#import "library/VLCLibraryContainerViewController.h"
#import "library/VLCLibraryDataTypes.h"
#import "library/VLCLibraryImageCache.h"
#import "library/VLCLibraryMarkUnplayedButton.h"
#import "library/VLCLibraryMenuController.h"
#import "library/VLCLibraryModel.h"
#import "library/VLCLibraryRepresentedItem.h"
#import "library/VLCLibraryWindow.h"

#import "views/VLCImageView.h"
#import "views/VLCLinearProgressIndicator.h"
#import "views/VLCMediaItemCollectionViewItem.h"
#import "views/VLCTrackingView.h"
#import "views/VLCUIUnits.h"

NSString *VLCLibraryCollectionViewItemIdentifier = @"VLCLibraryCollectionViewItemIdentifier";

@interface VLCLibraryCollectionViewItem () <NSGestureRecognizerDelegate>
{
    VLCLibraryMenuController *_menuController;
    NSLayoutConstraint *_videoImageViewAspectRatioConstraint;
}

@property (readwrite, strong, nonatomic) VLCLibraryMarkUnplayedButton *markUnplayedButton;

@end

@implementation VLCLibraryCollectionViewItem

@synthesize representedItem = _representedItem;

- (instancetype)initWithNibName:(NSNibName)nibNameOrNil bundle:(NSBundle *)nibBundleOrNil
{
    self = [super initWithNibName:nibNameOrNil bundle:nibBundleOrNil];
    if (self) {
        NSNotificationCenter * const nc = NSNotificationCenter.defaultCenter;
        [nc addObserver:self
               selector:@selector(mediaItemThumbnailGenerated:)
                   name:VLCLibraryModelMediaItemThumbnailGenerated
                 object:nil];
    }
    return self;
}

- (void)dealloc
{
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)awakeFromNib
{
    self.deselectWhenClickedIfSelected = YES;
    _videoImageViewAspectRatioConstraint = [NSLayoutConstraint constraintWithItem:self.mediaImageView
                                                                        attribute:NSLayoutAttributeHeight
                                                                        relatedBy:NSLayoutRelationEqual
                                                                           toItem:self.mediaImageView
                                                                        attribute:NSLayoutAttributeWidth
                                                                       multiplier:VLCUIUnits.videoItemCollectionViewImageViewAspectRatioMultiplier
                                                                         constant:1];
    _videoImageViewAspectRatioConstraint.priority = NSLayoutPriorityRequired;
    _videoImageViewAspectRatioConstraint.active = NO;

    [super awakeFromNib];

    NSClickGestureRecognizer * const openGesture =
        [[NSClickGestureRecognizer alloc] initWithTarget:self action:@selector(openContainerWithGesture:)];
    openGesture.delegate = self;
    [self.view addGestureRecognizer:openGesture];

    self.secondaryInfoTextField.textColor = NSColor.VLClibrarySubtitleColor;
    self.unplayedIndicatorTextField.stringValue = _NS("NEW");
    self.unplayedIndicatorTextField.font = [NSFont systemFontOfSize:NSFont.systemFontSize weight:NSFontWeightBold];
    self.unplayedIndicatorTextField.textColor = NSColor.VLCAccentColor;
}

- (void)prepareForReuse
{
    [super prepareForReuse];
    _representedItem = nil;
    self.mediaImageView.circularArtwork = NO;
    self.highlightBox.cornerRadius = VLCUIUnits.cornerRadius;
    self.view.accessibilityElement = NO;
    self.view.accessibilityLabel = nil;
    self.view.accessibilityRole = nil;
    self.view.accessibilityCustomActions = nil;
    self.showsMarkUnplayedButton = NO;
    self.secondaryInfoTextField.stringValue = [NSString stringWithTime:0];
    self.progressIndicator.hidden = YES;
    [self setUnplayedIndicatorHidden:YES];
}

- (void)setRepresentedItem:(VLCLibraryRepresentedItem *)representedItem
{
    if (_representedItem == representedItem) {
        return;
    }
    _representedItem = representedItem;
    const BOOL isContainer = [VLCLibraryContainerViewController canPresentLibraryItem:representedItem.item];
    self.view.accessibilityElement = isContainer;
    self.view.accessibilityLabel = isContainer ? representedItem.item.displayString : nil;
    self.view.accessibilityRole = isContainer ? NSAccessibilityGroupRole : nil;
    if (isContainer) {
        NSAccessibilityCustomAction * const action =
            [[NSAccessibilityCustomAction alloc] initWithName:_NS("Open")
                                                       target:self
                                                     selector:@selector(openContainer)];
        self.view.accessibilityCustomActions = @[action];
    } else {
        self.view.accessibilityCustomActions = nil;
    }
    [self updateMarkUnplayedButton];
    [self updateRepresentation];
}

- (void)setShowsMarkUnplayedButton:(BOOL)showsMarkUnplayedButton
{
    _showsMarkUnplayedButton = showsMarkUnplayedButton;
    [self updateMarkUnplayedButton];
}

- (void)updateMarkUnplayedButton
{
    if (!self.showsMarkUnplayedButton && self.markUnplayedButton == nil) {
        return;
    }

    id<VLCMediaLibraryItemProtocol> const item = self.representedItem.item;
    VLCMediaLibraryMediaItem * const mediaItem =
        [item isKindOfClass:VLCMediaLibraryMediaItem.class] ? (VLCMediaLibraryMediaItem *)item : nil;
    const BOOL showButton = self.showsMarkUnplayedButton && mediaItem.lastPlayedDate > 0;
    if (showButton) {
        if (self.markUnplayedButton == nil) {
            [self addMarkUnplayedButton];
        }
        [self.markUnplayedButton configureForMediaType:mediaItem.mediaType];
    }
    if (self.markUnplayedButton == nil) {
        return;
    }

    self.markUnplayedButton.hidden = !showButton;
    const CGFloat textInset = showButton
        ? VLCUIUnits.smallIconButtonSize + VLCUIUnits.smallSpacing
        : 0.;
    self.trailingTitleTextToTrailingSuperviewConstraint.constant = textInset;
    self.trailingSecondaryTextToTrailingSuperviewConstraint.constant = textInset;
    self.trailingUnplayedIndicatorToTrailingSuperviewConstraint.constant = textInset;
}

- (void)addMarkUnplayedButton
{
    NSAssert(self.trailingTitleTextToTrailingSuperviewConstraint != nil &&
             self.trailingSecondaryTextToTrailingSuperviewConstraint != nil &&
             self.trailingUnplayedIndicatorToTrailingSuperviewConstraint != nil,
             @"Footer constraints must be connected when showing the Mark as Unplayed button");
    VLCLibraryMarkUnplayedButton * const button = [[VLCLibraryMarkUnplayedButton alloc] initWithFrame:NSZeroRect];
    button.translatesAutoresizingMaskIntoConstraints = NO;
    button.target = self;
    button.action = @selector(markAsUnplayed:);
    [self.view addSubview:button];
    [NSLayoutConstraint activateConstraints:@[
        [button.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [button.centerYAnchor constraintEqualToAnchor:self.mediaTitleTextField.bottomAnchor],
        [button.widthAnchor constraintEqualToConstant:VLCUIUnits.smallIconButtonSize],
        [button.heightAnchor constraintEqualToConstant:VLCUIUnits.smallIconButtonSize],
    ]];
    self.markUnplayedButton = button;
}

- (void)viewDidLayout
{
    [super viewDidLayout];
    const NSRect bounds = self.highlightBox.bounds;
    self.highlightBox.cornerRadius = self.mediaImageView.circularArtwork
        ? MIN(NSWidth(bounds), NSHeight(bounds)) / 2.
        : VLCUIUnits.cornerRadius;
}

- (void)mediaItemThumbnailGenerated:(NSNotification *)aNotification
{
    VLCMediaLibraryMediaItem * const updatedMediaItem = aNotification.object;
    VLCLibraryRepresentedItem * const representedItem = self.representedItem;
    if (updatedMediaItem == nil || representedItem == nil ||
        ![representedItem.item isKindOfClass:VLCMediaLibraryMediaItem.class]) {
        return;
    }
    VLCMediaLibraryMediaItem * const mediaItem = (VLCMediaLibraryMediaItem *)representedItem.item;
    if (updatedMediaItem.libraryID == mediaItem.libraryID) {
        [self updateRepresentation];
    }
}

- (void)updateRepresentation
{
    VLCLibraryRepresentedItem * const libraryItem = self.representedItem;
    if (libraryItem == nil) {
        return;
    }
    id<VLCMediaLibraryItemProtocol> const actualItem = libraryItem.item;
    self.mediaImageView.circularArtwork = [actualItem isKindOfClass:VLCMediaLibraryArtist.class];
    self.view.needsLayout = YES;

    self.mediaTitleTextField.stringValue = actualItem.displayString ?: @"";
    self.secondaryInfoTextField.stringValue = actualItem.primaryDetailString ?: @"";
    self.secondaryInfoTextField.hidden = NO;

    __weak typeof(self) weakSelf = self;
    [VLCLibraryImageCache thumbnailForLibraryItem:actualItem
                                   withCompletion:^(NSImage * const thumbnail) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || strongSelf.representedItem != libraryItem) {
            return;
        }
        strongSelf.mediaImageView.image = thumbnail;
    }];

    if ([actualItem isKindOfClass:VLCMediaLibraryMediaItem.class]) {
        VLCMediaLibraryMediaItem * const mediaItem = (VLCMediaLibraryMediaItem *)actualItem;

        if (mediaItem.mediaType == VLC_ML_MEDIA_TYPE_VIDEO ||
            mediaItem.mediaType == VLC_ML_MEDIA_TYPE_UNKNOWN) {
            VLCMediaLibraryTrack * const videoTrack = mediaItem.firstVideoTrack;
            NSString * const resolutionLabel = videoTrack.resolutionLabel;
            if (resolutionLabel) {
                self.annotationTextField.stringValue = resolutionLabel;
                self.annotationTextField.hidden = NO;
            }
            if (!_videoImageViewAspectRatioConstraint.active) {
                self.imageViewAspectRatioConstraint.active = NO;
                _videoImageViewAspectRatioConstraint.active = YES;
            }
        } else {
            if (_videoImageViewAspectRatioConstraint.active) {
                _videoImageViewAspectRatioConstraint.active = NO;
                self.imageViewAspectRatioConstraint.active = YES;
            }
        }

        const CGFloat position = mediaItem.progress;
        if (position > VLCMediaItemCollectionViewItemMinimalDisplayedProgress &&
            position < VLCMediaItemCollectionViewItemMaximumDisplayedProgress) {
            self.progressIndicator.progress = position;
            self.progressIndicator.hidden = NO;
        }

        [self setUnplayedIndicatorHidden:mediaItem.playCount != 0];
    } else {
        [self setUnplayedIndicatorHidden:YES];
        self.progressIndicator.hidden = YES;
        if (_videoImageViewAspectRatioConstraint.active) {
            _videoImageViewAspectRatioConstraint.active = NO;
            self.imageViewAspectRatioConstraint.active = YES;
        }
    }
}

- (void)setUnplayedIndicatorHidden:(BOOL)indicatorHidden
{
    self.unplayedIndicatorTextField.hidden = indicatorHidden;
    self.trailingSecondaryTextToLeadingUnplayedIndicatorConstraint.active = !indicatorHidden;
    self.trailingSecondaryTextToTrailingSuperviewConstraint.active = indicatorHidden;
}

#pragma mark - actions

- (BOOL)canOpenContainer
{
    return [self.collectionView.window isKindOfClass:VLCLibraryWindow.class] &&
           [VLCLibraryContainerViewController canPresentLibraryItem:self.representedItem.item];
}

- (BOOL)openContainer
{
    if (!self.canOpenContainer) {
        return NO;
    }

    NSCollectionView * const collectionView = self.collectionView;
    VLCLibraryWindow * const libraryWindow = (VLCLibraryWindow *)collectionView.window;
    return [libraryWindow openLibraryContainer:self.representedItem fromView:collectionView];
}

- (void)openContainerWithGesture:(NSClickGestureRecognizer *)gesture
{
    if (gesture.state == NSGestureRecognizerStateEnded) {
        [self openContainer];
    }
}

- (BOOL)gestureRecognizer:(NSGestureRecognizer *)gestureRecognizer shouldAttemptToRecognizeWithEvent:(NSEvent *)event
{
    const NSEventModifierFlags selectionModifiers =
        NSEventModifierFlagControl | NSEventModifierFlagCommand | NSEventModifierFlagShift | NSEventModifierFlagOption;
    if (!self.canOpenContainer || (event.modifierFlags & selectionModifiers)) {
        return NO;
    }

    NSView * const itemView = self.view;
    const NSPoint location = [itemView.superview convertPoint:event.locationInWindow fromView:nil];
    for (NSView *hit = [itemView hitTest:location]; hit != nil && hit != itemView; hit = hit.superview) {
        if ([hit isKindOfClass:NSButton.class]) {
            return NO;
        }
    }
    return YES;
}

- (IBAction)markAsUnplayed:(NSButton *)sender
{
    if (sender.hidden || !self.showsMarkUnplayedButton) {
        return;
    }
    VLCMediaLibraryMediaItem * const mediaItem = (VLCMediaLibraryMediaItem *)self.representedItem.item;
    if ([mediaItem markAsUnplayed] == VLC_SUCCESS) {
        [self updateMarkUnplayedButton];
    }
}

- (IBAction)playInstantly:(id)sender
{
    [self.representedItem play];
}

- (IBAction)addToPlayQueue:(id)sender
{
    [self.representedItem queue];
}

- (void)openContextMenu:(NSEvent *)event
{
    if (!_menuController) {
        _menuController = [[VLCLibraryMenuController alloc] init];
    }
    NSCollectionView * const collectionView = self.collectionView;
    id const dataSource = collectionView.dataSource;
    Protocol * const vlcDataSourceProtocol = @protocol(VLCLibraryCollectionViewDataSource);
    if (![dataSource conformsToProtocol:vlcDataSourceProtocol]) {
        return;
    }
    NSObject<VLCLibraryCollectionViewDataSource> * const libraryDataSource =
        (NSObject<VLCLibraryCollectionViewDataSource> *)dataSource;
    NSSet<NSIndexPath *> * const indexPaths = collectionView.selectionIndexPaths;
    NSArray<VLCLibraryRepresentedItem *> * const selectedItems =
        [libraryDataSource representedItemsAtIndexPaths:indexPaths
                                      forCollectionView:collectionView];
    NSIndexPath * const clickedIndexPath = [collectionView indexPathForItem:self];
    NSArray<VLCLibraryRepresentedItem *> *items = nil;
    if (clickedIndexPath == nil || ![indexPaths containsObject:clickedIndexPath]) {
        items = @[self.representedItem];
    } else {
        items = selectedItems;
    }
    _menuController.representedItems = items;
    [_menuController popupMenuWithEvent:event forView:self.view];
}

- (void)mouseDown:(NSEvent *)event
{
    if (event.modifierFlags & NSEventModifierFlagControl) {
        [self openContextMenu:event];
        return;
    }
    if (self.deselectWhenClickedIfSelected &&
        self.selected &&
        !self.canOpenContainer &&
        [self.collectionView.dataSource conformsToProtocol:@protocol(VLCLibraryCollectionViewDataSource)]) {
        NSObject<VLCLibraryCollectionViewDataSource> * const libraryDataSource =
            (NSObject<VLCLibraryCollectionViewDataSource> *)self.collectionView.dataSource;
        NSIndexPath * const indexPath = [libraryDataSource indexPathForLibraryItem:self.representedItem.item];
        if (indexPath == nil) {
            NSLog(@"Received nil indexPath for item %@!", self.representedItem.item.displayString);
            [super mouseDown:event];
            return;
        }
        NSSet<NSIndexPath *> * const indexPathSet = [NSSet setWithObject:indexPath];
        [self.collectionView deselectItemsAtIndexPaths:indexPathSet];
        if ([self.collectionView.collectionViewLayout isKindOfClass:[VLCLibraryCollectionViewFlowLayout class]]) {
            VLCLibraryCollectionViewFlowLayout * const flowLayout =
                (VLCLibraryCollectionViewFlowLayout *)self.collectionView.collectionViewLayout;
            [flowLayout collapseDetailSectionAtIndex:indexPath];
        }
    }
    [super mouseDown:event];
}

@end
