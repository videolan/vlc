/*****************************************************************************
 * VLCLibraryContainerViewController.m: MacOS X interface module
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

#import "VLCLibraryContainerViewController.h"

#import "extensions/NSColor+VLCAdditions.h"
#import "extensions/NSFont+VLCAdditions.h"
#import "extensions/NSImage+VLCAdditions.h"
#import "extensions/NSScrollView+VLCAdditions.h"
#import "extensions/NSString+Helpers.h"

#import "library/VLCLibraryCollectionView.h"
#import "library/VLCLibraryCollectionViewDelegate.h"
#import "library/VLCLibraryCollectionViewFlowLayout.h"
#import "library/VLCLibraryCollectionViewItem.h"
#import "library/VLCLibraryDataTypes.h"
#import "library/VLCLibraryImageCache.h"
#import "library/VLCLibraryContainerMediaItemsDataSource.h"
#import "library/VLCLibraryItemInternalMediaItemsDataSource.h"
#import "library/VLCLibraryModel.h"
#import "library/VLCLibraryRepresentedItem.h"
#import "library/VLCLibraryTableView.h"
#import "library/VLCLibraryTableViewDelegate.h"
#import "library/VLCLibraryWindow.h"

#import "library/audio-library/VLCLibraryAlbumTracksTableViewDelegate.h"
#import "library/audio-library/VLCLibraryAudioGroupDataSource.h"
#import "library/video-library/VLCLibraryShowEpisodeTableViewDelegate.h"

#import "views/VLCImageView.h"
#import "views/VLCUIUnits.h"

static NSString *ContainerChangeNotification(id<VLCMediaLibraryItemProtocol> item, BOOL isDeletion)
{
    if ([item isKindOfClass:VLCMediaLibraryAlbum.class]) {
        return isDeletion ? VLCLibraryModelAlbumDeleted : VLCLibraryModelAlbumUpdated;
    }
    if ([item isKindOfClass:VLCMediaLibraryArtist.class]) {
        return isDeletion ? VLCLibraryModelArtistDeleted : VLCLibraryModelArtistUpdated;
    }
    if ([item isKindOfClass:VLCMediaLibraryGenre.class]) {
        return isDeletion ? VLCLibraryModelGenreDeleted : VLCLibraryModelGenreUpdated;
    }
    if ([item isKindOfClass:VLCMediaLibraryPlaylist.class]) {
        return isDeletion ? VLCLibraryModelPlaylistDeleted : VLCLibraryModelPlaylistUpdated;
    }
    if ([item isKindOfClass:VLCMediaLibraryShow.class]) {
        return isDeletion ? VLCLibraryModelShowDeleted : VLCLibraryModelShowUpdated;
    }
    return nil;
}

static NSTextField *ContainerLabel(NSString *text, NSFont *font, NSColor *textColor)
{
    NSTextField * const label = [NSTextField labelWithString:text];
    label.font = font;
    label.textColor = textColor;
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    [label setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow
                                    forOrientation:NSLayoutConstraintOrientationHorizontal];
    return label;
}

@interface VLCLibraryContainerViewController ()
{
    __weak VLCLibraryWindow *_libraryWindow;
    NSButton *_backButton;
    NSTextField *_titleField;
    NSStackView *_detailsStack;
    VLCImageView *_artworkView;
    VLCLibraryAudioGroupDataSource *_albumsDataSource;
    VLCLibraryCollectionViewDelegate *_collectionViewDelegate;
    VLCLibraryContainerMediaItemsDataSource *_mediaItemsDataSource;
    VLCLibraryTableViewDelegate *_tableViewDelegate;
    VLCLibraryTableView *_tableView;
}
@end

@implementation VLCLibraryContainerViewController

+ (BOOL)canPresentLibraryItem:(id<VLCMediaLibraryItemProtocol>)item
{
    return ContainerChangeNotification(item, NO) != nil;
}

- (instancetype)initWithRepresentedItem:(VLCLibraryRepresentedItem *)representedItem
                          libraryWindow:(VLCLibraryWindow *)libraryWindow
{
    NSParameterAssert([VLCLibraryContainerViewController canPresentLibraryItem:representedItem.item]);
    NSParameterAssert(libraryWindow != nil);

    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _representedItem = representedItem;
        _libraryWindow = libraryWindow;
        NSNotificationCenter * const notifications = NSNotificationCenter.defaultCenter;
        [notifications addObserver:self
                          selector:@selector(containerUpdated:)
                              name:ContainerChangeNotification(representedItem.item, NO)
                            object:nil];
        [notifications addObserver:self
                          selector:@selector(containerDeleted:)
                              name:ContainerChangeNotification(representedItem.item, YES)
                            object:nil];
    }
    return self;
}

- (void)loadView
{
    NSView * const view = [[NSView alloc] init];
    _backButton = [NSButton buttonWithTitle:_NS("Back") target:self action:@selector(goBack:)];
    _backButton.image = [NSImage imageNamed:NSImageNameGoLeftTemplate];
    _backButton.imagePosition = NSImageLeading;
    _backButton.translatesAutoresizingMaskIntoConstraints = NO;

    NSStackView * const header = [self makeHeader];
    const id<VLCMediaLibraryItemProtocol> item = self.representedItem.item;
    const BOOL containsAlbums = [item isKindOfClass:VLCMediaLibraryArtist.class] ||
                                [item isKindOfClass:VLCMediaLibraryGenre.class];
    NSView * const documentView = containsAlbums ? [self makeAlbumsGrid] : [self makeMediaItemsTable];

    NSEdgeInsets contentInsets = VLCUIUnits.libraryViewScrollViewContentInsets;
    const CGFloat headerTopInset = contentInsets.top + VLCUIUnits.mediumSpacing;
    contentInsets.top = 0.;
    NSScrollView * const scrollView = [NSScrollView libraryScrollViewWithDocumentView:documentView
                                                                        contentInsets:contentInsets];
    NSEdgeInsets scrollerInsets = scrollView.scrollerInsets;
    scrollerInsets.top = 0.;
    scrollView.scrollerInsets = scrollerInsets;
    scrollView.drawsBackground = NO;
    scrollView.hasVerticalScroller = YES;
    scrollView.autohidesScrollers = YES;

    [view addSubview:_backButton];
    [view addSubview:header];
    [view addSubview:scrollView];

    const CGFloat headerSideInset = VLCUIUnits.extraLargeSpacing;
    [NSLayoutConstraint activateConstraints:@[
        [_backButton.topAnchor constraintEqualToAnchor:view.topAnchor constant:headerTopInset],
        [_backButton.leadingAnchor constraintEqualToAnchor:view.leadingAnchor constant:headerSideInset],
        [header.topAnchor constraintEqualToAnchor:_backButton.bottomAnchor constant:VLCUIUnits.largeSpacing],
        [header.leadingAnchor constraintEqualToAnchor:_backButton.leadingAnchor],
        [header.trailingAnchor constraintEqualToAnchor:view.trailingAnchor constant:-headerSideInset],
        [scrollView.topAnchor constraintEqualToAnchor:header.bottomAnchor constant:VLCUIUnits.largeSpacing],
        [scrollView.leadingAnchor constraintEqualToAnchor:view.leadingAnchor],
        [scrollView.trailingAnchor constraintEqualToAnchor:view.trailingAnchor],
        [scrollView.bottomAnchor constraintEqualToAnchor:view.bottomAnchor],
    ]];

    self.view = view;
    [self updateContents];
}

- (NSStackView *)makeHeader
{
    _artworkView = [[VLCImageView alloc] init];
    _artworkView.contentGravity = VLCImageViewContentGravityResizeAspectFill;
    _artworkView.cropsImagesToRoundedCorners = YES;
    [_artworkView setAccessibilityElement:NO];

    _titleField = ContainerLabel(@"", NSFont.VLCLibraryPageTitleFont, NSColor.labelColor);
    _detailsStack = [[NSStackView alloc] init];
    _detailsStack.orientation = NSUserInterfaceLayoutOrientationVertical;
    _detailsStack.alignment = NSLayoutAttributeLeading;
    _detailsStack.spacing = VLCUIUnits.extraSmallSpacing;

    NSImage *playImage = NSImage.VLCPlayTemplateImage;
    NSImage *queueImage = [NSImage imageNamed:NSImageNameListViewTemplate];
    if (@available(macOS 11.0, *)) {
        playImage = [NSImage imageWithSystemSymbolName:@"play.fill" accessibilityDescription:nil] ?: playImage;
        queueImage = [NSImage imageWithSystemSymbolName:@"text.line.last.and.arrowtriangle.forward"
                              accessibilityDescription:nil] ?: queueImage;
    }

    NSButton * const playButton = [NSButton buttonWithImage:playImage target:self action:@selector(play:)];
    playButton.bezelColor = NSColor.VLCAccentColor;
    playButton.toolTip = _NS("Play");
    playButton.accessibilityLabel = playButton.toolTip;

    NSButton * const queueButton = [NSButton buttonWithImage:queueImage target:self action:@selector(queue:)];
    queueButton.toolTip = _NS("Append to Play Queue");
    queueButton.accessibilityLabel = queueButton.toolTip;
    NSStackView * const actions = [NSStackView stackViewWithViews:@[playButton, queueButton]];
    actions.spacing = VLCUIUnits.smallSpacing;

    NSStackView * const titles = [NSStackView stackViewWithViews:@[_titleField, _detailsStack, actions]];
    titles.orientation = NSUserInterfaceLayoutOrientationVertical;
    titles.alignment = NSLayoutAttributeLeading;
    titles.spacing = VLCUIUnits.mediumSpacing;

    NSStackView * const header = [NSStackView stackViewWithViews:@[_artworkView, titles]];
    header.translatesAutoresizingMaskIntoConstraints = NO;
    header.alignment = NSLayoutAttributeCenterY;
    header.spacing = VLCUIUnits.largeSpacing;

    const CGFloat artworkSize = VLCUIUnits.largeIllustrationSize + VLCUIUnits.largeSpacing;
    [NSLayoutConstraint activateConstraints:@[
        [_artworkView.widthAnchor constraintEqualToConstant:artworkSize],
        [_artworkView.heightAnchor constraintEqualToAnchor:_artworkView.widthAnchor],
    ]];
    return header;
}

- (VLCLibraryCollectionView *)makeAlbumsGrid
{
    VLCLibraryCollectionView * const grid = [[VLCLibraryCollectionView alloc] init];
    grid.collectionViewLayout = VLCLibraryCollectionViewFlowLayout.standardLayout;
    grid.selectable = YES;
    grid.backgroundColors = @[NSColor.clearColor];
    [grid registerClass:VLCLibraryCollectionViewItem.class forItemWithIdentifier:VLCLibraryCollectionViewItemIdentifier];

    _collectionViewDelegate = [[VLCLibraryCollectionViewDelegate alloc] init];
    grid.delegate = _collectionViewDelegate;
    _albumsDataSource = [[VLCLibraryAudioGroupDataSource alloc] init];
    grid.dataSource = _albumsDataSource;
    _albumsDataSource.collectionView = grid;
    return grid;
}

- (VLCLibraryTableView *)makeMediaItemsTable
{
    _tableView = [[VLCLibraryTableView alloc] init];
    _tableView.headerView = nil;
    _tableView.backgroundColor = NSColor.clearColor;
    _tableView.allowsMultipleSelection = YES;
    _tableView.columnAutoresizingStyle = NSTableViewUniformColumnAutoresizingStyle;
    _tableView.autoresizingMask = NSViewWidthSizable;
    [_tableView addTableColumn:[[NSTableColumn alloc] initWithIdentifier:@"mediaItem"]];

    const id<VLCMediaLibraryItemProtocol> item = self.representedItem.item;
    if ([item isKindOfClass:VLCMediaLibraryAlbum.class]) {
        _tableViewDelegate = [[VLCLibraryAlbumTracksTableViewDelegate alloc] init];
        _tableView.rowHeight = VLCLibraryInternalMediaItemRowHeight;
    } else if ([item isKindOfClass:VLCMediaLibraryShow.class]) {
        _tableViewDelegate = [[VLCLibraryShowEpisodeTableViewDelegate alloc] init];
        _tableView.rowHeight = VLCUIUnits.videoLibraryTableViewRowHeight;
    } else {
        _tableViewDelegate = [[VLCLibraryTableViewDelegate alloc] init];
        _tableView.rowHeight = VLCUIUnits.mediumTableViewRowHeight;
    }
    _tableView.delegate = _tableViewDelegate;
    _mediaItemsDataSource = [[VLCLibraryContainerMediaItemsDataSource alloc] init];
    _tableView.dataSource = _mediaItemsDataSource;
    _tableView.target = self;
    _tableView.doubleAction = @selector(playMediaItem:);
    return _tableView;
}

- (void)containerUpdated:(NSNotification *)notification
{
    const id<VLCMediaLibraryItemProtocol> item = notification.object;
    VLCLibraryRepresentedItem * const representedItem = self.representedItem;
    if (item.libraryID != representedItem.item.libraryID) {
        return;
    }

    _representedItem = [[VLCLibraryRepresentedItem alloc] initWithItem:item
                                                            parentType:representedItem.parentType
                                                            parentItem:representedItem.parentItem
                                                      positionInParent:representedItem.positionInParent];
    if (self.isViewLoaded) {
        [self updateContents];
    }
}

- (void)containerDeleted:(NSNotification *)notification
{
    // Show and playlist deletions carry an ID. The other deletions carry the removed item.
    id const deletedItem = notification.object;
    const int64_t deletedID = [deletedItem isKindOfClass:NSNumber.class]
        ? [deletedItem longLongValue]
        : [deletedItem libraryID];
    if (deletedID == self.representedItem.item.libraryID) {
        [_libraryWindow dismissLibraryContainers];
    }
}

- (void)updateContents
{
    const id<VLCMediaLibraryItemProtocol> item = self.representedItem.item;
    _titleField.stringValue = item.displayString ?: @"";

    for (NSView * const detailView in _detailsStack.arrangedSubviews) {
        [detailView removeFromSuperview];
    }
    NSString * const primaryDetail = item.primaryDetailString;
    NSString * const secondaryDetail = item.secondaryDetailString;
    [self addDetail:primaryDetail
             action:item.primaryActionableDetail ? @selector(openPrimaryDetail:) : NULL];
    [self addDetail:secondaryDetail
             action:item.secondaryActionableDetail ? @selector(openSecondaryDetail:) : NULL];

    NSString * const duration = item.durationString;
    NSMutableArray<NSString *> * const additionalDetails = NSMutableArray.array;
    if ([item isKindOfClass:VLCMediaLibraryAlbum.class]) {
        const VLCMediaLibraryAlbum * const album = (VLCMediaLibraryAlbum *)item;
        if (album.year != 0) {
            [additionalDetails addObject:[NSString stringWithFormat:@"%u", album.year]];
        }
        [additionalDetails addObject:_NPS("%u song", "%u songs", album.numberOfTracks)];
    }
    if (duration.length > 0 &&
        ![duration isEqualToString:primaryDetail] &&
        ![duration isEqualToString:secondaryDetail]) {
        [additionalDetails addObject:duration];
    }
    [self addDetail:[additionalDetails componentsJoinedByString:@" · "] action:NULL];

    __weak typeof(self) weakSelf = self;
    [VLCLibraryImageCache thumbnailForLibraryItem:item
                                   withCompletion:^(NSImage * const thumbnail) {
        VLCLibraryContainerViewController * const strongSelf = weakSelf;
        if (strongSelf != nil && strongSelf.representedItem.item == item) {
            strongSelf->_artworkView.image = thumbnail;
        }
    }];

    if (_albumsDataSource != nil) {
        _albumsDataSource.representedAudioGroup = (id<VLCMediaLibraryAudioGroupProtocol>)item;
    } else {
        __weak VLCLibraryTableView * const weakTableView = _tableView;
        [_mediaItemsDataSource setRepresentedItem:item
                                   withCompletion:^{
            [weakTableView reloadData];
        }];
    }
}

- (void)addDetail:(NSString *)detail action:(SEL)action
{
    if (detail.length == 0) {
        return;
    }
    NSFont * const font = NSFont.VLCLibrarySubsectionSubheaderFont;
    if (action == NULL) {
        [_detailsStack addArrangedSubview:ContainerLabel(detail, font, NSColor.secondaryLabelColor)];
        return;
    }

    NSButton * const link = [NSButton buttonWithTitle:detail target:self action:action];
    link.bordered = NO;
    link.font = font;
    link.toolTip = detail;
    link.cell.lineBreakMode = NSLineBreakByTruncatingTail;
    [link setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow
                                   forOrientation:NSLayoutConstraintOrientationHorizontal];
    if (@available(macOS 10.14, *)) {
        link.contentTintColor = NSColor.VLCAccentColor;
    }
    [_detailsStack addArrangedSubview:link];
}

- (void)focusContents
{
    [self.view.window makeFirstResponder:_backButton];
}

- (void)goBack:(id)sender
{
    [_libraryWindow goBackFromLibraryContainer];
}

- (void)play:(id)sender
{
    [self.representedItem play];
}

- (void)queue:(id)sender
{
    [self.representedItem queue];
}

- (void)playMediaItem:(NSTableView *)tableView
{
    [[_mediaItemsDataSource representedItemAtRow:tableView.clickedRow forTableView:tableView] play];
}

- (void)openPrimaryDetail:(id)sender
{
    [_libraryWindow presentLibraryItem:self.representedItem.item.primaryActionableDetailLibraryItem];
}

- (void)openSecondaryDetail:(id)sender
{
    [_libraryWindow presentLibraryItem:self.representedItem.item.secondaryActionableDetailLibraryItem];
}

@end
