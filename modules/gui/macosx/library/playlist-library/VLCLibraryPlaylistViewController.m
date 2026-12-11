/*****************************************************************************
 * VLCLibraryPlaylistViewController.m: MacOS X interface module
 *****************************************************************************
 * Copyright (C) 2023 VLC authors and VideoLAN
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

#import "VLCLibraryPlaylistViewController.h"

#import "extensions/NSImage+VLCAdditions.h"
#import "extensions/NSScrollView+VLCAdditions.h"
#import "extensions/NSString+Helpers.h"
#import "extensions/NSView+VLCAdditions.h"

#import "library/VLCLibraryCollectionView.h"
#import "library/VLCLibraryContainerCollectionViewDelegate.h"
#import "library/VLCLibraryCollectionViewFlowLayout.h"
#import "library/VLCLibraryController.h"
#import "library/VLCLibraryHeaderCell.h"
#import "library/VLCLibraryHeaderView.h"
#import "library/VLCLibraryMasterDetailViewTableViewDelegate.h"
#import "library/VLCLibraryModel.h"
#import "library/VLCLibraryTableCellView.h"
#import "library/VLCLibraryTableView.h"
#import "library/VLCLibraryTwoPaneSplitViewDelegate.h"
#import "library/VLCLibraryPage.h"
#import "library/VLCLibraryWindow.h"
#import "library/VLCLibraryWindowPersistentPreferences.h"

#import "library/audio-library/VLCLibraryAudioViewController.h"

#import "library/playlist-library/VLCLibraryPlaylistDataSource.h"

#import "library/video-library/VLCLibraryVideoViewController.h"

#import "main/VLCMain.h"

#import "views/VLCUIUnits.h"

#import "windows/video/VLCMainVideoViewController.h"

@interface VLCLibraryPlaylistViewController () <VLCLibraryGroupHeaderDelegate>
{
    NSArray<NSLayoutConstraint *> *_internalPlaceholderImageViewSizeConstraints;
}
@end

@implementation VLCLibraryPlaylistViewController

- (instancetype)initWithLibraryWindow:(VLCLibraryWindow *)libraryWindow
{
    self = [super initWithLibraryWindow:libraryWindow];

    if (self) {
        _dataSource = [[VLCLibraryPlaylistDataSource alloc] init];
        _splitViewDelegate = [[VLCLibraryTwoPaneSplitViewDelegate alloc] init];

        [self setupPlaylistCollectionView];
        [self setupPlaylistTableView];
        [self setupPlaylistLibraryContainerView];
        [self setupPlaylistPlaceholderView];

        NSNotificationCenter * const notificationCenter = NSNotificationCenter.defaultCenter;
        [notificationCenter addObserver:self
                               selector:@selector(libraryModelUpdated:)
                                   name:VLCLibraryModelPlaylistAdded
                                 object:nil];
        [notificationCenter addObserver:self
                               selector:@selector(libraryModelUpdated:)
                                   name:VLCLibraryModelAllCachesDropped
                                 object:nil];
        [notificationCenter addObserver:self
                               selector:@selector(libraryModelPlaylistDeleted:)
                                   name:VLCLibraryModelPlaylistDeleted
                                 object:nil];

        NSString * const playlistListResetLongLoadStartNotification = [VLCLibraryModelPlaylistAdded stringByAppendingString:VLCLongNotificationNameStartSuffix];
        NSString * const playlistListResetLongLoadFinishNotification = [VLCLibraryModelPlaylistAdded stringByAppendingString:VLCLongNotificationNameFinishSuffix];
        NSString * const playlistDeletedLongLoadStartNotification = [VLCLibraryModelPlaylistDeleted stringByAppendingString:VLCLongNotificationNameStartSuffix];
        NSString * const playlistDeletedLongLoadFinishNotification = [VLCLibraryModelPlaylistDeleted stringByAppendingString:VLCLongNotificationNameFinishSuffix];

        [notificationCenter addObserver:self
                               selector:@selector(libraryModelLongLoadStarted:)
                                   name:playlistListResetLongLoadStartNotification
                                 object:nil];
        [notificationCenter addObserver:self
                               selector:@selector(libraryModelLongLoadFinished:)
                                   name:playlistListResetLongLoadFinishNotification
                                 object:nil];
        [notificationCenter addObserver:self
                               selector:@selector(libraryModelLongLoadStarted:)
                                   name:playlistDeletedLongLoadStartNotification
                                 object:nil];
        [notificationCenter addObserver:self
                               selector:@selector(libraryModelLongLoadFinished:)
                                   name:playlistDeletedLongLoadFinishNotification
                                 object:nil];
    }

    return self;
}

- (void)setupPlaylistCollectionView
{
    _libraryView = [[NSView alloc] init];
    _collectionView = [[VLCLibraryCollectionView alloc] init];
    _collectionViewDelegate = [[VLCLibraryContainerCollectionViewDelegate alloc] initWithCollectionView:_collectionView];

    _collectionViewScrollView = [NSScrollView libraryScrollViewWithDocumentView:_collectionView];

    _collectionView.delegate = _collectionViewDelegate;
    _collectionView.collectionViewLayout = VLCLibraryCollectionViewFlowLayout.standardLayout;
    _collectionView.selectable = YES;
    _collectionView.allowsMultipleSelection = YES;
    _collectionView.allowsEmptySelection = YES;

    self.dataSource.collectionViews = @[self.collectionView];
}

- (void)setupPlaylistTableView
{
    _tableViewDelegate = [[VLCLibraryMasterDetailViewTableViewDelegate alloc] init];
    _masterTableView = [[VLCLibraryTableView alloc] init];
    _detailTableView = [[VLCLibraryTableView alloc] init];
    _listViewSplitView = [[NSSplitView alloc] init];

    self.dataSource.headerDelegate = self;

    self.listViewSplitView.translatesAutoresizingMaskIntoConstraints = NO;
    self.masterTableView.translatesAutoresizingMaskIntoConstraints = NO;
    self.detailTableView.translatesAutoresizingMaskIntoConstraints = NO;

    _masterTableViewScrollView = [NSScrollView libraryScrollViewWithDocumentView:self.masterTableView];
    _detailTableViewScrollView = [NSScrollView libraryDetailScrollViewWithDocumentView:self.detailTableView];

    self.listViewSplitView.vertical = YES;
    self.listViewSplitView.dividerStyle = NSSplitViewDividerStyleThin;
    self.listViewSplitView.delegate = self.splitViewDelegate;
    [self.listViewSplitView addArrangedSubview:self.masterTableViewScrollView];
    [self.listViewSplitView addArrangedSubview:self.detailTableViewScrollView];

    NSTableColumn * const masterColumn = [[NSTableColumn alloc] initWithIdentifier:@"playlists"];
    NSTableColumn * const detailColumn =
        [[NSTableColumn alloc] initWithIdentifier:@"selectedPlaylist"];

    [self.masterTableView addTableColumn:masterColumn];
    [self.detailTableView addTableColumn:detailColumn];

    NSNib * const tableCellViewNib =
        [[NSNib alloc] initWithNibNamed:NSStringFromClass(VLCLibraryTableCellView.class)
                                 bundle:nil];
    [self.masterTableView registerNib:tableCellViewNib
                        forIdentifier:@"VLCLibraryTableViewCellIdentifier"];
    [self.detailTableView registerNib:tableCellViewNib
                        forIdentifier:@"VLCLibraryTableViewCellIdentifier"];

    _detailTableHeaderView = [VLCLibraryHeaderView paddedHeaderView];
    _detailTableHeaderView.hidesTitle = YES;

    self.masterTableView.headerView = nil;
    self.masterTableView.allowsEmptySelection = NO;
    self.detailTableView.headerView = self.detailTableHeaderView;
    self.detailTableView.allowsMultipleSelection = YES;
    [self.detailTableView registerForDraggedTypes:@[VLCMediaLibraryMediaItemUTI]];

    detailColumn.headerCell = [VLCLibraryHeaderCell new];

    self.masterTableView.rowHeight = VLCUIUnits.mediumTableViewRowHeight;
    self.detailTableView.rowHeight = VLCUIUnits.mediumTableViewRowHeight;

    self.masterTableView.delegate = self.tableViewDelegate;
    self.detailTableView.delegate = self.tableViewDelegate;

    self.dataSource.masterTableView = self.masterTableView;
    self.dataSource.detailTableView = self.detailTableView;

    self.masterTableView.dataSource = self.dataSource;
    self.detailTableView.dataSource = self.dataSource;
}

- (void)setupPlaylistPlaceholderView
{
    _internalPlaceholderImageViewSizeConstraints = @[
        [NSLayoutConstraint constraintWithItem:self.libraryWindow.placeholderImageView
                                     attribute:NSLayoutAttributeWidth
                                     relatedBy:NSLayoutRelationEqual
                                        toItem:nil
                                     attribute:NSLayoutAttributeNotAnAttribute
                                    multiplier:0.f
                                      constant:149.f],
        [NSLayoutConstraint constraintWithItem:self.libraryWindow.placeholderImageView
                                     attribute:NSLayoutAttributeHeight
                                     relatedBy:NSLayoutRelationEqual
                                        toItem:nil
                                     attribute:NSLayoutAttributeNotAnAttribute
                                    multiplier:0.f
                                      constant:149.f],
    ];
}

- (NSArray<NSLayoutConstraint *> *)placeholderImageViewSizeConstraints
{
    return _internalPlaceholderImageViewSizeConstraints;
}

- (id<VLCLibraryDataSource>)currentDataSource
{
    return self.dataSource;
}

- (void)presentPlaceholderPlaylistLibraryView
{
    const vlc_ml_playlist_type_t playlistType = self.dataSource.playlistType;
    NSString *placeholderPlaylistsString = nil;
    switch (playlistType) {
        case VLC_ML_PLAYLIST_TYPE_ALL:
            placeholderPlaylistsString =
                _NS("Your playlists will appear here.\n"
                    "Go to the Browse section to add playlists you love.");
            break;
        case VLC_ML_PLAYLIST_TYPE_AUDIO:
        case VLC_ML_PLAYLIST_TYPE_AUDIO_ONLY:
            placeholderPlaylistsString =
                _NS("Your music playlists will appear here.\n"
                    "Go to the Browse section to add playlists you love.");
            break;
        case VLC_ML_PLAYLIST_TYPE_VIDEO:
        case VLC_ML_PLAYLIST_TYPE_VIDEO_ONLY:
            placeholderPlaylistsString =
                _NS("Your video playlists will appear here.\n"
                    "Go to the Browse section to add playlists you love.");
            break;
    }

    [self.libraryWindow displayLibraryPlaceholderViewWithImage:NSImage.VLCPlaceholderGroupImage
                                              usingConstraints:self.placeholderImageViewSizeConstraints
                                             displayingMessage:placeholderPlaylistsString];
}

- (void)presentPlaylistLibraryView
{
    const VLCLibraryViewModeSegment viewModeSegment =
        VLCLibraryWindowPersistentPreferences.sharedInstance.playlistLibraryViewMode;
    const BOOL gridMode = viewModeSegment == VLCLibraryGridViewModeSegment;
    self.listViewSplitView.hidden = gridMode;
    self.collectionViewScrollView.hidden = !gridMode;
    VLCLibraryPage * const page = [[VLCLibraryPage alloc] initWithView:self.libraryView
                                                        showsPageTitle:NO];
    [self.libraryWindow displayLibraryPage:page];

    if (!gridMode) {
        [self.splitViewDelegate resetDefaultSplitForSplitView:self.listViewSplitView];
        [self.dataSource updateHeaderInTableView:self.detailTableView
                              forMasterSelection:self.masterTableView];
    }
}

- (NSString *)toolbarSectionTitleForView:(NSView *)view
{
    if (view != self.libraryView || self.listViewSplitView.hidden) {
        return nil;
    }
    return [self.dataSource parentItemForTableView:self.detailTableView].displayString;
}

- (void)updateHeaderForTableView:(NSTableView *)tableView
             withRepresentedItem:(VLCLibraryRepresentedItem *)representedItem
                   fallbackTitle:(NSString *)fallbackTitle
                  fallbackDetail:(NSString *)fallbackDetail
{
    if (tableView == self.detailTableView) {
        [self.detailTableHeaderView updateWithRepresentedItem:representedItem
                                                fallbackTitle:fallbackTitle
                                               fallbackDetail:fallbackDetail];
        [self.libraryWindow updateLibraryToolbarSectionTitle];
    }
}

- (void)setupPlaylistLibraryContainerView
{
    self.collectionViewScrollView.translatesAutoresizingMaskIntoConstraints = NO;
    self.listViewSplitView.translatesAutoresizingMaskIntoConstraints = NO;

    [self.libraryView addSubview:self.collectionViewScrollView];
    [self.libraryView addSubview:self.listViewSplitView];

    [self.collectionViewScrollView applyConstraintsToFillSuperview];
    [self.listViewSplitView applyConstraintsToFillSuperview];
}

- (void)updatePresentedView
{
    const vlc_ml_playlist_type_t playlistType = self.dataSource.playlistType;
    VLCLibraryModel * const libraryModel = VLCMain.sharedInstance.libraryController.libraryModel;
    [self.dataSource reloadData];
    if ([libraryModel numberOfPlaylistsOfType:playlistType] > 0) {
        [self presentPlaylistLibraryView];
    } else if (self.dataSource.libraryModel.filterString.length > 0) {
        [self.libraryWindow displayNoResultsMessage];
    } else {
        [self presentPlaceholderPlaylistLibraryView];
    }
}

- (void)presentPlaylistsView
{
    [self updatePresentedView];
}

- (void)presentPlaylistsViewForPlaylistType:(enum vlc_ml_playlist_type_t)playlistType
{
    self.dataSource.playlistType = playlistType;
    [self presentPlaylistsView];
}

- (void)libraryModelUpdated:(NSNotification *)notification
{
    VLCLibraryModel * const model = VLCMain.sharedInstance.libraryController.libraryModel;
    const vlc_ml_playlist_type_t playlistType = self.dataSource.playlistType;
    const size_t numberOfPlaylists = [model numberOfPlaylistsOfType:playlistType];
    const BOOL isPlaylistSegmentActive =
        self.libraryWindow.librarySegmentType == VLCLibraryPlaylistsSegmentType ||
        self.libraryWindow.librarySegmentType == VLCLibraryPlaylistsMusicOnlyPlaylistsSubSegmentType ||
        self.libraryWindow.librarySegmentType == VLCLibraryPlaylistsVideoOnlyPlaylistsSubSegmentType;
    const BOOL shouldRefreshForFilterChange =
        [notification.name isEqualToString:VLCLibraryModelAllCachesDropped];

    if (isPlaylistSegmentActive &&
        (shouldRefreshForFilterChange ||
         (numberOfPlaylists == 0 && ![self.libraryWindow.libraryTargetView.subviews containsObject:self.libraryWindow.emptyLibraryView]) ||
         (numberOfPlaylists > 0 && ![self.libraryWindow.libraryTargetView.subviews containsObject:_collectionViewScrollView])) &&
        !self.libraryWindow.embeddedVideoPlaybackActive) {

        [self updatePresentedView];
    }
}

- (void)libraryModelPlaylistDeleted:(NSNotification *)notification
{
    NSParameterAssert(notification);
    if (self.libraryWindow.librarySegmentType != VLCLibraryPlaylistsSegmentType ||
        self.libraryWindow.embeddedVideoPlaybackActive ||
        [self.dataSource.libraryModel numberOfPlaylistsOfType:self.dataSource.playlistType] > 0) {
        return;
    }

    if (self.dataSource.libraryModel.filterString.length > 0) {
        [self.libraryWindow displayNoResultsMessage];
    } else {
        [self presentPlaceholderPlaylistLibraryView];
    }
}

- (void)libraryModelLongLoadStarted:(NSNotification *)notification
{
    if (self.connected) {
        [self.dataSource disconnect];
    }
    [self.libraryWindow showLoadingOverlay];
}

- (void)libraryModelLongLoadFinished:(NSNotification *)notification
{
    if (self.connected) {
        [self.dataSource connect];
    }
    [self.libraryWindow hideLoadingOverlay];
}

@end
