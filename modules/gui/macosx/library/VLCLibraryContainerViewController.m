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
#import "extensions/NSView+VLCAdditions.h"
#import "extensions/NSString+Helpers.h"

#import "library/VLCLibraryAlbumDetailTracksTableViewDelegate.h"
#import "library/VLCLibraryArtistTracksDataSource.h"
#import "library/VLCLibraryArtistTracksTableDelegate.h"
#import "library/VLCLibraryCollectionView.h"
#import "library/VLCLibraryContainerCollectionViewDelegate.h"
#import "library/VLCLibraryCollectionViewFlowLayout.h"
#import "library/VLCLibraryCollectionViewItem.h"
#import "library/VLCLibraryContainerAlbumsDataSource.h"
#import "library/VLCLibraryContainerArtworkView.h"
#import "library/VLCLibraryContainerDocumentView.h"
#import "library/VLCLibraryDataTypes.h"
#import "library/VLCLibraryImageCache.h"
#import "library/VLCLibraryContainerMediaItemsDataSource.h"
#import "library/VLCLibraryItemInternalMediaItemsDataSource.h"
#import "library/VLCLibraryPage.h"
#import "library/VLCLibraryRepresentedItem.h"
#import "library/VLCLibrarySectionedTableViewDelegate.h"
#import "library/VLCLibraryDetailTracksTableView.h"
#import "library/VLCLibraryTableView.h"
#import "library/VLCLibraryTableViewDelegate.h"
#import "library/VLCLibraryWindow.h"

#import "library/audio-library/VLCLibrarySongTableCellView.h"
#import "library/video-library/VLCLibraryShowEpisodeTableViewDelegate.h"

#import "main/CompatibilityFixes.h"

#import "views/VLCImageView.h"
#import "views/VLCUIUnits.h"

static const CGFloat ArtworkShadowOpacity = 0.22;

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
    NSTextField *_titleField;
    NSStackView *_detailsStack;
    VLCImageView *_artworkView;
    NSLayoutConstraint *_artworkHeightConstraint;
    CGFloat _headerActionsHeight;
    VLCLibraryContainerAlbumsDataSource *_albumsDataSource;
    VLCLibraryCollectionViewDelegate *_collectionViewDelegate;
    VLCLibraryContainerMediaItemsDataSource *_mediaItemsDataSource;
    VLCLibraryArtistTracksDataSource *_artistTracksDataSource;
    VLCLibraryTableViewDelegate *_tableViewDelegate;
    VLCLibraryTableView *_tableView;
    NSLayoutConstraint *_mediaTableHeightConstraint;
}
@end

@implementation VLCLibraryContainerViewController

- (instancetype)initWithRepresentedItem:(VLCLibraryRepresentedItem *)representedItem
                          libraryWindow:(VLCLibraryWindow *)libraryWindow
{
    NSParameterAssert([representedItem.item conformsToProtocol:@protocol(VLCMediaLibraryContainerItem)]);
    NSParameterAssert(libraryWindow != nil);

    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _representedItem = representedItem;
        _libraryWindow = libraryWindow;
        id<VLCMediaLibraryContainerItem> const container =
            (id<VLCMediaLibraryContainerItem>)representedItem.item;
        NSNotificationCenter * const notifications = NSNotificationCenter.defaultCenter;
        [notifications addObserver:self
                          selector:@selector(containerUpdated:)
                              name:container.containerUpdatedNotification
                            object:nil];
        [notifications addObserver:self
                          selector:@selector(containerDeleted:)
                              name:container.containerDeletedNotification
                            object:nil];
    }
    return self;
}

- (void)dealloc
{
    if (_artistTracksDataSource != nil) {
        [_albumsDataSource removeObserver:self forKeyPath:@"representedListOfAlbums"];
    }
}

- (void)observeValueForKeyPath:(NSString *)keyPath
                      ofObject:(id)object
                        change:(NSDictionary *)change
                       context:(void *)context
{
    if (object == _albumsDataSource && [keyPath isEqualToString:@"representedListOfAlbums"]) {
        [self reloadArtistTracks];
    } else {
        [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
    }
}

- (void)loadView
{
    const id<VLCMediaLibraryItemProtocol> item = self.representedItem.item;
    const BOOL containsAlbums = [item isKindOfClass:VLCMediaLibraryArtist.class] ||
                                [item isKindOfClass:VLCMediaLibraryGenre.class];
    const CGFloat headerLeadingInset = containsAlbums
        ? VLCUIUnits.collectionViewSectionInsets.left
        : VLCUIUnits.extraLargeSpacing;
    NSView * const pageHeader = [self makePageHeaderWithLeadingInset:headerLeadingInset];
    NSView * const documentView = containsAlbums
        ? [self makeAlbumsGridWithHeader:pageHeader]
        : [self makeMediaTableDocumentWithHeader:pageHeader];

    NSEdgeInsets contentInsets = VLCUIUnits.libraryViewScrollViewContentInsets;
    contentInsets.top += VLCUIUnits.mediumSpacing;
    contentInsets.left = 0.;
    contentInsets.right = 0.;
    NSScrollView * const scrollView = [NSScrollView libraryScrollViewWithDocumentView:documentView
                                                                        contentInsets:contentInsets];
    NSEdgeInsets scrollerInsets = scrollView.scrollerInsets;
    scrollerInsets.left = 0.;
    scrollerInsets.right = 0.;
    scrollView.scrollerInsets = scrollerInsets;
    scrollView.drawsBackground = NO;
    scrollView.hasVerticalScroller = YES;
    scrollView.autohidesScrollers = YES;

    if (!containsAlbums) {
        NSClipView * const clipView = scrollView.contentView;
        [NSLayoutConstraint activateConstraints:@[
            [documentView.topAnchor constraintEqualToAnchor:clipView.topAnchor],
            [documentView.leadingAnchor constraintEqualToAnchor:clipView.leadingAnchor],
            [documentView.trailingAnchor constraintEqualToAnchor:clipView.trailingAnchor],
        ]];
    }

    _libraryPage = [[VLCLibraryPage alloc] initWithView:scrollView showsPageTitle:_titleField != nil];
    self.view = scrollView;
    [self updateContents];
}

- (NSView *)makePageHeaderWithLeadingInset:(CGFloat)leadingInset
{
    NSView * const pageHeader = [[NSView alloc] init];
    pageHeader.translatesAutoresizingMaskIntoConstraints = NO;
    if (@available(macOS 14.0, *)) {
        pageHeader.clipsToBounds = NO;
    }
    NSStackView * const header = [self makeHeader];
    [pageHeader addSubview:header];

    [NSLayoutConstraint activateConstraints:@[
        [header.topAnchor constraintEqualToAnchor:pageHeader.topAnchor],
        [header.leadingAnchor constraintEqualToAnchor:pageHeader.leadingAnchor constant:leadingInset],
        [header.trailingAnchor constraintEqualToAnchor:pageHeader.trailingAnchor constant:-VLCUIUnits.extraLargeSpacing],
    ]];

    if ([self.representedItem.item isKindOfClass:VLCMediaLibraryAlbum.class]) {
        [header.bottomAnchor constraintEqualToAnchor:pageHeader.bottomAnchor].active = YES;
        return pageHeader;
    }

    NSBox * const separator = [[NSBox alloc] init];
    separator.boxType = NSBoxSeparator;
    separator.translatesAutoresizingMaskIntoConstraints = NO;
    [pageHeader addSubview:separator];

    [NSLayoutConstraint activateConstraints:@[
        [separator.topAnchor constraintEqualToAnchor:header.bottomAnchor constant:VLCUIUnits.largeSpacing],
        [separator.leadingAnchor constraintEqualToAnchor:header.leadingAnchor],
        [separator.trailingAnchor constraintEqualToAnchor:header.trailingAnchor],
        [separator.bottomAnchor constraintEqualToAnchor:pageHeader.bottomAnchor],
    ]];
    return pageHeader;
}

- (NSView *)makeHeaderArtwork
{
    const id<VLCMediaLibraryItemProtocol> item = self.representedItem.item;
    const BOOL isArtist = [item isKindOfClass:VLCMediaLibraryArtist.class];
    _artworkView = [[VLCLibraryContainerArtworkView alloc] init];
    _artworkView.contentGravity = VLCImageViewContentGravityResizeAspectFill;
    _artworkView.cropsImagesToRoundedCorners = YES;
    _artworkView.circularArtwork = isArtist;
    [_artworkView setAccessibilityElement:NO];

    NSShadow * const shadow = [[NSShadow alloc] init];
    shadow.shadowBlurRadius = VLCUIUnits.smallSpacing;
    shadow.shadowOffset = NSMakeSize(0., -VLCUIUnits.extraSmallSpacing);
    shadow.shadowColor = [NSColor colorWithWhite:0. alpha:ArtworkShadowOpacity];

    // Pin the artwork to all edges so the wrapper cannot absorb the header's extra width.
    NSView * const artworkContainer = [[NSView alloc] init];
    artworkContainer.wantsLayer = YES;
    if (@available(macOS 14.0, *)) {
        artworkContainer.clipsToBounds = NO;
    }
    artworkContainer.shadow = shadow;
    _artworkView.translatesAutoresizingMaskIntoConstraints = NO;
    [artworkContainer addSubview:_artworkView];
    [_artworkView applyConstraintsToFillSuperview];
    return artworkContainer;
}

- (NSStackView *)makeHeader
{
    NSView * const artwork = [self makeHeaderArtwork];
    if (![self.representedItem.item isKindOfClass:VLCMediaLibraryPlaylist.class]) {
        _titleField = ContainerLabel(@"", NSFont.VLCLibraryPageTitleFont, NSColor.labelColor);
    }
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
    _headerActionsHeight = actions.fittingSize.height;

    NSArray<NSView *> * const textAndActions = _titleField != nil
        ? @[_titleField, _detailsStack, actions]
        : @[_detailsStack, actions];
    NSStackView * const titles = [NSStackView stackViewWithViews:textAndActions];
    titles.orientation = NSUserInterfaceLayoutOrientationVertical;
    titles.alignment = NSLayoutAttributeLeading;
    titles.spacing = VLCUIUnits.mediumSpacing;

    NSStackView * const header = [NSStackView stackViewWithViews:@[artwork, titles]];
    header.translatesAutoresizingMaskIntoConstraints = NO;
    if (@available(macOS 14.0, *)) {
        header.clipsToBounds = NO;
    }
    header.alignment = NSLayoutAttributeCenterY;
    header.spacing = VLCUIUnits.largeSpacing;

    const CGFloat titleHeight = _titleField != nil ? _titleField.intrinsicContentSize.height + titles.spacing : 0.;
    _artworkHeightConstraint = [_artworkView.heightAnchor constraintEqualToConstant:
        titleHeight + _headerActionsHeight + titles.spacing];
    [NSLayoutConstraint activateConstraints:@[
        _artworkHeightConstraint,
        [_artworkView.heightAnchor constraintEqualToAnchor:_artworkView.widthAnchor],
    ]];
    return header;
}

- (VLCLibraryCollectionView *)makeAlbumsGridWithHeader:(NSView *)pageHeader
{
    VLCLibraryCollectionView * const grid = [[VLCLibraryCollectionView alloc] init];
    grid.collectionViewLayout = VLCLibraryCollectionViewFlowLayout.standardLayout;
    grid.selectable = YES;
    grid.backgroundColors = @[NSColor.clearColor];
    [grid registerClass:VLCLibraryCollectionViewItem.class forItemWithIdentifier:VLCLibraryCollectionViewItemIdentifier];
    [grid registerClass:NSView.class forSupplementaryViewOfKind:NSCollectionElementKindSectionHeader withIdentifier:VLCLibraryContainerHeaderIdentifier];

    _collectionViewDelegate = [[VLCLibraryContainerCollectionViewDelegate alloc] initWithCollectionView:grid];
    grid.delegate = _collectionViewDelegate;
    _albumsDataSource = [[VLCLibraryContainerAlbumsDataSource alloc] init];
    _albumsDataSource.pageHeader = pageHeader;
    if ([self.representedItem.item isKindOfClass:VLCMediaLibraryArtist.class]) {
        [self setupArtistTracksForGrid:grid];
    }
    grid.dataSource = _albumsDataSource;
    _albumsDataSource.collectionView = grid;
    return grid;
}

- (void)setupArtistTracksForGrid:(NSCollectionView *)grid
{
    [grid registerClass:NSView.class forSupplementaryViewOfKind:NSCollectionElementKindSectionFooter withIdentifier:VLCLibraryContainerTracksIdentifier];
    _artistTracksDataSource = [[VLCLibraryArtistTracksDataSource alloc] init];
    VLCLibrarySectionedTableViewDelegate * const delegate = [[VLCLibraryArtistTracksTableDelegate alloc] init];
    delegate.cellViewIdentifier = VLCAudioLibrarySongCellIdentifier;
    delegate.rowHeight = VLCLibraryInternalMediaItemRowHeight;
    _tableViewDelegate = delegate;

    _tableView = [[VLCLibraryDetailTracksTableView alloc] init];
    _tableView.translatesAutoresizingMaskIntoConstraints = NO;
    _tableView.headerView = nil;
    _tableView.backgroundColor = NSColor.clearColor;
    _tableView.floatsGroupRows = NO;
    if (@available(macOS 11.0, *)) {
        // The footer supplies the grid inset, so AppKit's menu outline can use the row edges.
        _tableView.style = NSTableViewStyleFullWidth;
    }
    [_tableView addTableColumn:[[NSTableColumn alloc] initWithIdentifier:@"artistTrack"]];
    _tableView.delegate = delegate;
    _tableView.dataSource = _artistTracksDataSource;
    _tableView.target = self;
    _tableView.doubleAction = @selector(playMediaItem:);
    NSView * const trackList = [[NSView alloc] init];
    trackList.translatesAutoresizingMaskIntoConstraints = NO;
    [trackList addSubview:_tableView];
    NSCollectionViewFlowLayout * const layout = (NSCollectionViewFlowLayout *)grid.collectionViewLayout;
    const NSEdgeInsets insets = layout.sectionInset;
    [NSLayoutConstraint activateConstraints:@[
        [_tableView.leadingAnchor constraintEqualToAnchor:trackList.leadingAnchor constant:insets.left],
        [_tableView.trailingAnchor constraintEqualToAnchor:trackList.trailingAnchor constant:-insets.right],
        [_tableView.topAnchor constraintEqualToAnchor:trackList.topAnchor],
        [_tableView.bottomAnchor constraintEqualToAnchor:trackList.bottomAnchor],
    ]];
    _albumsDataSource.trackList = trackList;

    [_albumsDataSource addObserver:self forKeyPath:@"representedListOfAlbums" options:0 context:NULL];
}

- (void)reloadArtistTracks
{
    NSArray<VLCMediaLibraryAlbum *> * const albums = _albumsDataSource.representedListOfAlbums;
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSArray * const rows = [VLCLibraryArtistTracksDataSource rowsForAlbums:albums];
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf displayArtistTrackRows:rows forAlbums:albums];
        });
    });
}

- (void)displayArtistTrackRows:(NSArray *)rows forAlbums:(NSArray<VLCMediaLibraryAlbum *> *)albums
{
    if (albums != _albumsDataSource.representedListOfAlbums) {
        return;
    }
    _artistTracksDataSource.rows = rows;
    [_tableView reloadData];
    const NSInteger lastRow = _tableView.numberOfRows - 1;
    VLCLibraryCollectionViewFlowLayout * const layout =
        (VLCLibraryCollectionViewFlowLayout *)_albumsDataSource.collectionView.collectionViewLayout;
    const CGFloat height = lastRow >= 0 ? NSMaxY([_tableView rectOfRow:lastRow]) : 0.;
    layout.footerReferenceSize = NSMakeSize(0., height);
}

- (NSView *)makeMediaTableDocumentWithHeader:(NSView *)pageHeader
{
    const id<VLCMediaLibraryItemProtocol> item = self.representedItem.item;
    const BOOL isAlbum = [item isKindOfClass:VLCMediaLibraryAlbum.class];
    NSView * const documentView = [[VLCLibraryContainerDocumentView alloc] init];
    documentView.translatesAutoresizingMaskIntoConstraints = NO;
    _tableView = isAlbum ? [[VLCLibraryDetailTracksTableView alloc] init] : [[VLCLibraryTableView alloc] init];
    _tableView.translatesAutoresizingMaskIntoConstraints = NO;
    _tableView.headerView = nil;
    _tableView.backgroundColor = NSColor.clearColor;
    _tableView.allowsMultipleSelection = YES;
    _tableView.columnAutoresizingStyle = isAlbum ? NSTableViewNoColumnAutoresizing : NSTableViewUniformColumnAutoresizingStyle;
    _mediaTableHeightConstraint = [_tableView.heightAnchor constraintEqualToConstant:0.];
    _mediaTableHeightConstraint.active = YES;
    [_tableView addTableColumn:[[NSTableColumn alloc] initWithIdentifier:@"mediaItem"]];

    if (isAlbum) {
        _tableViewDelegate = [[VLCLibraryAlbumDetailTracksTableViewDelegate alloc] init];
        _tableView.rowHeight = VLCLibraryInternalMediaItemRowHeight;
        if (@available(macOS 11.0, *)) {
            _tableView.style = NSTableViewStyleFullWidth;
        }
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
    [documentView addSubview:pageHeader];
    [documentView addSubview:_tableView];
    const CGFloat tableSideInset = isAlbum ? VLCUIUnits.extraLargeSpacing : VLCUIUnits.mediumSpacing;
    [NSLayoutConstraint activateConstraints:@[
        [pageHeader.topAnchor constraintEqualToAnchor:documentView.topAnchor],
        [pageHeader.leadingAnchor constraintEqualToAnchor:documentView.leadingAnchor],
        [pageHeader.trailingAnchor constraintEqualToAnchor:documentView.trailingAnchor],
        [_tableView.topAnchor constraintEqualToAnchor:pageHeader.bottomAnchor constant:VLCUIUnits.largeSpacing],
        [_tableView.leadingAnchor constraintEqualToAnchor:documentView.leadingAnchor constant:tableSideInset],
        [_tableView.trailingAnchor constraintEqualToAnchor:documentView.trailingAnchor constant:-tableSideInset],
        [_tableView.bottomAnchor constraintEqualToAnchor:documentView.bottomAnchor],
    ]];
    return documentView;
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
        [_libraryWindow updateLibraryToolbarSectionTitle];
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
             action:item.primaryActionableDetail ? @selector(openPrimaryDetail:) : NULL
               font:NSFont.VLCLibrarySubsectionHeaderFont];
    [self addDetail:secondaryDetail
             action:item.secondaryActionableDetail ? @selector(openSecondaryDetail:) : NULL
               font:NSFont.VLCLibrarySubsectionSubheaderFont];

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
    if (additionalDetails.count > 0) {
        [_detailsStack addArrangedSubview:ContainerLabel([additionalDetails componentsJoinedByString:@" · "],
                                                       NSFont.VLCLibrarySmallSubsectionSubheaderFont,
                                                       NSColor.secondaryLabelColor)];
    }
    // Measure the controls independently of the horizontal stack's layout.
    CGFloat headerHeight = _headerActionsHeight + VLCUIUnits.mediumSpacing;
    if (_titleField != nil) {
        headerHeight += _titleField.intrinsicContentSize.height + VLCUIUnits.mediumSpacing;
    }
    NSArray<NSView *> * const details = _detailsStack.arrangedSubviews;
    for (NSView * const detail in details) {
        headerHeight += detail.intrinsicContentSize.height;
    }
    if (details.count > 1) {
        headerHeight += (details.count - 1) * _detailsStack.spacing;
    }
    _artworkHeightConstraint.constant = headerHeight + 4 * VLCUIUnits.largeSpacing;

    __weak typeof(self) weakSelf = self;
    [VLCLibraryImageCache thumbnailForLibraryItem:item
                                   withCompletion:^(NSImage * const thumbnail) {
        VLCLibraryContainerViewController * const strongSelf = weakSelf;
        if (strongSelf != nil && strongSelf.representedItem.item == item) {
            strongSelf->_artworkView.image = thumbnail;
        }
    }];

    if (_albumsDataSource != nil) {
        VLCLibraryCollectionViewFlowLayout * const layout =
            (VLCLibraryCollectionViewFlowLayout *)_albumsDataSource.collectionView.collectionViewLayout;
        layout.headerReferenceSize = _albumsDataSource.pageHeader.fittingSize;
        _albumsDataSource.representedAudioGroup = (id<VLCMediaLibraryAudioGroupProtocol>)item;
    } else {
        [_mediaItemsDataSource setRepresentedItem:item
                                   withCompletion:^{
            [weakSelf reloadMediaTable];
        }];
    }
}

- (void)reloadMediaTable
{
    [_tableView reloadData];
    const NSInteger lastRow = _tableView.numberOfRows - 1;
    _mediaTableHeightConstraint.constant = lastRow >= 0 ? NSMaxY([_tableView rectOfRow:lastRow]) : 0.;
}

- (void)addDetail:(NSString *)detail action:(SEL)action font:(NSFont *)font
{
    if (detail.length == 0) {
        return;
    }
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
    NSView * const contents = _albumsDataSource != nil ? (NSView *)_albumsDataSource.collectionView : _tableView;
    [self.view.window makeFirstResponder:contents];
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
    id<VLCLibraryTableViewDataSource> const dataSource = (id<VLCLibraryTableViewDataSource>)tableView.dataSource;
    [[dataSource representedItemAtRow:tableView.clickedRow forTableView:tableView] play];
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
