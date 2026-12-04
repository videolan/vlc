/*****************************************************************************
 * VLCLibrarySegment.m: MacOS X interface module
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

#import "VLCLibrarySegment.h"

#import "main/VLCMain.h"

#import "extensions/NSImage+VLCAdditions.h"
#import "extensions/NSString+Helpers.h"

#import "library/VLCInputItem.h"
#import "library/VLCInputNode.h"
#import "library/VLCLibraryController.h"
#import "library/VLCLibraryDataTypes.h"
#import "library/VLCLibraryModel.h"
#import "library/VLCLibrarySegmentBookmarkedLocation.h"
#import "library/VLCLibraryWindow.h"
#import "library/VLCLibraryWindowPersistentPreferences.h"
#import "library/VLCLibraryWindowToolbarDelegate.h"

#import "library/audio-library/VLCLibraryAudioViewController.h"
#import "library/audio-library/VLCLibraryMusicViewController.h"

#import "library/favorites-library/VLCLibraryFavoritesViewController.h"

#import "library/groups-library/VLCLibraryGroupsViewController.h"

#import "library/home-library/VLCLibraryHomeViewController.h"

#import "library/history-library/VLCLibraryHistoryViewController.h"

#import "library/media-source/VLCLibraryMediaSourceViewController.h"
#import "library/media-source/VLCMediaSource.h"
#import "library/media-source/VLCMediaSourceProvider.h"

#import "library/playlist-library/VLCLibraryPlaylistViewController.h"

#import "library/search-library/VLCLibrarySearchViewController.h"

#import "library/video-library/VLCLibraryVideoViewController.h"

#import <vlc_modules.h>

NSString * const VLCLibraryBookmarkedLocationsKey = @"VLCLibraryBookmarkedLocations";
NSString * const VLCLibraryBookmarkedLocationsChanged = @"VLCLibraryBookmarkedLocationsChanged";

static const VLCLibraryWindowToolbarDisplayFlags standardLibraryViewToolbarDisplayFlags =
    VLCLibraryWindowToolbarDisplayFlagSortOrderButton |
    VLCLibraryWindowToolbarDisplayFlagLibrarySearchBar |
    VLCLibraryWindowToolbarDisplayFlagToggleViewModeSegmentButton;

static const VLCLibraryWindowToolbarDisplayFlags mediaSourceViewToolbarDisplayFlags =
    VLCLibraryWindowToolbarDisplayFlagNavigationButtons |
    VLCLibraryWindowToolbarDisplayFlagToggleViewModeSegmentButton;

NSArray<NSString *> *defaultBookmarkedLocations()
{
    NSMutableArray<NSString *> * const locationMrls = NSMutableArray.array;
    NSArray<VLCMediaSource *> * const localMediaSources =
        VLCMediaSourceProvider.listOfLocalMediaSources;

    for (VLCMediaSource * const mediaSource in localMediaSources) {
        VLCInputNode * const rootNode = mediaSource.rootNode;
        NSError * const error = [mediaSource preparseInputNodeWithinTree:rootNode];
        if (error)
            continue;
        

        if (rootNode.children != nil) {
            for (VLCInputNode * const node in rootNode.children) {
                [locationMrls addObject:node.inputItem.MRL];
            }
        }
    }

    return locationMrls.copy;
}


// MARK: - Properties used by public VLCLibrarySegment methods internally and set by subclasses

@interface VLCLibrarySegment ()

@property NSString *internalDisplayString;
@property (nullable) NSString *internalSearchFieldPlaceholder;
@property NSImage *internalDisplayImage;
@property (nullable) Class internalLibraryViewControllerClass;
@property (nullable) NSArray<NSTreeNode *> *internalChildNodes;
@property (nullable) VLCLibraryAbstractSegmentViewController *(^internalLibraryViewControllerCreator)(void);
@property (nullable) void (^internalLibraryViewPresenter)(VLCLibraryAbstractSegmentViewController *);
@property (nullable) void (^internalSaveViewModePreference)(NSInteger);
@property (nullable) NSInteger (^internalGetViewModePreference)(void);
@property VLCLibraryWindowToolbarDisplayFlags internalToolbarDisplayFlags;
@property BOOL internalMediaLibraryRequired;

- (instancetype)initWithSegmentType:(VLCLibrarySegmentType)segmentType;

@end


// MARK: - VLCLibraryHeaderSegment

@interface VLCLibraryHeaderSegment : VLCLibrarySegment

- (instancetype)initWithDisplayString:(NSString *)displayString;

@end

@implementation VLCLibraryHeaderSegment

- (instancetype)initWithDisplayString:(NSString *)displayString{
    self = [super initWithSegmentType:VLCLibraryHeaderSegmentType];
    if (self) {
        self.internalDisplayString = displayString;
    }
    return self;
}

@end


// MARK: - VLCLibraryHomeSegment

@interface VLCLibraryHomeSegment : VLCLibrarySegment
@end

@implementation VLCLibraryHomeSegment

- (instancetype)init
{
    self = [super initWithSegmentType:VLCLibraryHomeSegmentType];
    if (self) {
        self.internalDisplayString = _NS("Home");
        if (@available(macOS 11.0, *)) {
            self.internalDisplayImage = [NSImage imageWithSystemSymbolName:@"house"
                                                  accessibilityDescription:@"Home icon"];
        } else {
            self.internalDisplayImage = NSImage.VLCBWHomeImage;
            self.internalDisplayImage.template = YES;
        }
        self.internalMediaLibraryRequired = YES;
        self.internalLibraryViewControllerClass = VLCLibraryHomeViewController.class;
        self.internalLibraryViewControllerCreator = ^{
            return [[VLCLibraryHomeViewController alloc] initWithLibraryWindow:VLCMain.sharedInstance.libraryWindow];
        };
        self.internalLibraryViewPresenter = ^(VLCLibraryAbstractSegmentViewController * const controller) {
            [(VLCLibraryHomeViewController *)controller presentHomeView];
        };
        self.internalSaveViewModePreference = ^(const NSInteger viewMode) {
            VLCLibraryWindowPersistentPreferences.sharedInstance.homeLibraryViewMode = viewMode;
        };
        self.internalGetViewModePreference = ^{
            return VLCLibraryWindowPersistentPreferences.sharedInstance.homeLibraryViewMode;
        };
    }
    return self;
}

@end

// MARK: - VLCLibrarySearchSegment

@interface VLCLibrarySearchSegment : VLCLibrarySegment
@end

@implementation VLCLibrarySearchSegment

- (instancetype)init
{
    self = [super initWithSegmentType:VLCLibrarySearchSegmentType];
    if (self) {
        self.internalDisplayString = _NS("Search");
        if (@available(macOS 11.0, *)) {
            self.internalDisplayImage = [NSImage imageWithSystemSymbolName:@"magnifyingglass"
                                                  accessibilityDescription:self.internalDisplayString];
        } else {
            self.internalDisplayImage = [NSImage imageNamed:NSImageNameTouchBarSearchTemplate];
        }
        self.internalMediaLibraryRequired = YES;
        self.internalLibraryViewControllerClass = VLCLibrarySearchViewController.class;
        self.internalLibraryViewControllerCreator = ^{
            return [[VLCLibrarySearchViewController alloc] initWithLibraryWindow:VLCMain.sharedInstance.libraryWindow];
        };
        self.internalLibraryViewPresenter = ^(VLCLibraryAbstractSegmentViewController * const controller) {
            [(VLCLibrarySearchViewController *)controller presentSearchView];
        };
        self.internalSaveViewModePreference = ^(const NSInteger viewMode) {
            VLCLibraryWindowPersistentPreferences.sharedInstance.searchLibraryViewMode = viewMode;
        };
        self.internalGetViewModePreference = ^{
            return VLCLibraryWindowPersistentPreferences.sharedInstance.searchLibraryViewMode;
        };
        self.internalToolbarDisplayFlags = VLCLibraryWindowToolbarDisplayFlagToggleViewModeSegmentButton;
    }
    return self;
}

@end

// MARK: - VLCLibraryFavoritesSegment

@interface VLCLibraryFavoritesSegment : VLCLibrarySegment
@end

@implementation VLCLibraryFavoritesSegment

- (instancetype)init
{
    self = [super initWithSegmentType:VLCLibraryFavoritesSegmentType];
    if (self) {
        self.internalDisplayString = _NS("Favorites");
        self.internalSearchFieldPlaceholder = _NS("Search your favorites");
        if (@available(macOS 11.0, *)) {
            self.internalDisplayImage = [NSImage imageWithSystemSymbolName:@"heart"
                                                  accessibilityDescription:@"Favorites icon"];
        } else {
            self.internalDisplayImage = NSImage.VLCBWHomeImage;
            self.internalDisplayImage.template = YES;
        }
        self.internalMediaLibraryRequired = YES;
        self.internalLibraryViewControllerClass = VLCLibraryFavoritesViewController.class;
        self.internalLibraryViewControllerCreator = ^{
            return [[VLCLibraryFavoritesViewController alloc] initWithLibraryWindow:VLCMain.sharedInstance.libraryWindow];
        };
        self.internalLibraryViewPresenter = ^(VLCLibraryAbstractSegmentViewController * const controller) {
            [(VLCLibraryFavoritesViewController *)controller presentFavoritesView];
        };
        self.internalSaveViewModePreference = ^(const NSInteger viewMode) {
            VLCLibraryWindowPersistentPreferences.sharedInstance.favoritesLibraryViewMode = viewMode;
        };
        self.internalGetViewModePreference = ^{
            return VLCLibraryWindowPersistentPreferences.sharedInstance.favoritesLibraryViewMode;
        };
        self.internalToolbarDisplayFlags = standardLibraryViewToolbarDisplayFlags;
    }
    return self;
}

@end

// MARK: - VLCLibraryHistorySegment

@interface VLCLibraryHistorySegment : VLCLibrarySegment
@end

@implementation VLCLibraryHistorySegment

- (instancetype)init
{
    self = [super initWithSegmentType:VLCLibraryHistorySegmentType];
    if (self) {
        self.internalDisplayString = _NS("History");
        self.internalSearchFieldPlaceholder = _NS("Search your history");
        if (@available(macOS 11.0, *)) {
            self.internalDisplayImage = [NSImage imageWithSystemSymbolName:@"clock.arrow.circlepath"
                                                  accessibilityDescription:@"History icon"];
        } else {
            self.internalDisplayImage = [NSImage imageNamed:NSImageNameRefreshTemplate];
        }
        self.internalMediaLibraryRequired = YES;
        self.internalLibraryViewControllerClass = VLCLibraryHistoryViewController.class;
        self.internalLibraryViewControllerCreator = ^{
            return [[VLCLibraryHistoryViewController alloc] initWithLibraryWindow:VLCMain.sharedInstance.libraryWindow];
        };
        self.internalLibraryViewPresenter = ^(VLCLibraryAbstractSegmentViewController * const controller) {
            [(VLCLibraryHistoryViewController *)controller presentHistoryView];
        };
        self.internalGetViewModePreference = ^{
            return VLCLibraryWindowPersistentPreferences.sharedInstance.historyLibraryViewMode;
        };
        self.internalSaveViewModePreference = ^(const NSInteger viewMode) {
            VLCLibraryWindowPersistentPreferences.sharedInstance.historyLibraryViewMode = viewMode;
        };
        self.internalToolbarDisplayFlags = VLCLibraryWindowToolbarDisplayFlagToggleViewModeSegmentButton |
                                           VLCLibraryWindowToolbarDisplayFlagLibrarySearchBar |
                                           VLCLibraryWindowToolbarDisplayFlagClearHistoryButton;
    }
    return self;
}

@end

// MARK: - Video library view segments

@interface VLCLibraryVideoShowsSubSegment : VLCLibrarySegment
@end

@interface VLCLibraryVideoMoviesSubSegment : VLCLibrarySegment
@end

@implementation VLCLibraryVideoMoviesSubSegment

- (instancetype)init
{
    self = [super initWithSegmentType:VLCLibraryMoviesVideoSubSegmentType];
    if (self) {
        self.internalDisplayString = _NS("Movies");
        self.internalSearchFieldPlaceholder = _NS("Search your movies");
        if (@available(macOS 11.0, *)) {
            self.internalDisplayImage = [NSImage imageWithSystemSymbolName:@"film"
                                                  accessibilityDescription:@"Movies icon"];
        } else {
            self.internalDisplayImage = NSImage.VLCSidebarMovieImage;
            self.internalDisplayImage.template = YES;
        }
        self.internalMediaLibraryRequired = YES;
        self.internalLibraryViewControllerClass = VLCLibraryVideoViewController.class;
        self.internalLibraryViewControllerCreator = ^{
            return [[VLCLibraryVideoViewController alloc] initWithLibraryWindow:VLCMain.sharedInstance.libraryWindow];
        };
        self.internalLibraryViewPresenter = ^(VLCLibraryAbstractSegmentViewController * const controller) {
            [(VLCLibraryVideoViewController *)controller presentMoviesView];
        };
        self.internalSaveViewModePreference = ^(const NSInteger viewMode) {
            VLCLibraryWindowPersistentPreferences.sharedInstance.moviesLibraryViewMode = viewMode;
        };
        self.internalGetViewModePreference = ^{
            return VLCLibraryWindowPersistentPreferences.sharedInstance.moviesLibraryViewMode;
        };
        self.internalToolbarDisplayFlags = standardLibraryViewToolbarDisplayFlags;
    }
    return self;
}

@end

@implementation VLCLibraryVideoShowsSubSegment

- (instancetype)init
{
    self = [super initWithSegmentType:VLCLibraryShowsVideoSubSegmentType];
    if (self) {
        self.internalDisplayString = _NS("Shows");
        self.internalSearchFieldPlaceholder = _NS("Search your shows");
        if (@available(macOS 11.0, *)) {
            self.internalDisplayImage = [NSImage imageWithSystemSymbolName:@"tv"
                                                  accessibilityDescription:@"Shows icon"];
        } else {
            self.internalDisplayImage = NSImage.VLCSidebarMovieImage;
            self.internalDisplayImage.template = YES;
        }
        self.internalMediaLibraryRequired = YES;
        self.internalLibraryViewControllerClass = VLCLibraryVideoViewController.class;
        self.internalLibraryViewControllerCreator = ^{
            return [[VLCLibraryVideoViewController alloc] initWithLibraryWindow:VLCMain.sharedInstance.libraryWindow];
        };
        self.internalLibraryViewPresenter = ^(VLCLibraryAbstractSegmentViewController * const controller) {
            [(VLCLibraryVideoViewController *)controller presentShowsView];
        };
        self.internalSaveViewModePreference = ^(const NSInteger viewMode) {
            VLCLibraryWindowPersistentPreferences.sharedInstance.showsLibraryViewMode = viewMode;
        };
        self.internalGetViewModePreference = ^{
            return VLCLibraryWindowPersistentPreferences.sharedInstance.showsLibraryViewMode;
        };
        self.internalToolbarDisplayFlags = standardLibraryViewToolbarDisplayFlags;
    }
    return self;
}

@end


@interface VLCLibraryVideoSegment : VLCLibrarySegment
@end

@implementation VLCLibraryVideoSegment

- (instancetype)init
{
    self = [super initWithSegmentType:VLCLibraryVideoSegmentType];
    if (self) {
        self.internalDisplayString = _NS("Videos");
        self.internalSearchFieldPlaceholder = _NS("Search your videos");
        if (@available(macOS 11.0, *)) {
            self.internalDisplayImage = [NSImage imageWithSystemSymbolName:@"film.stack"
                                                  accessibilityDescription:@"Video icon"];
        } else {
            self.internalDisplayImage = NSImage.VLCSidebarMovieImage;
            self.internalDisplayImage.template = YES;
        }
        self.internalMediaLibraryRequired = YES;
        self.internalLibraryViewControllerClass = VLCLibraryVideoViewController.class;
        self.internalLibraryViewControllerCreator = ^{
            return [[VLCLibraryVideoViewController alloc] initWithLibraryWindow:VLCMain.sharedInstance.libraryWindow];
        };
        self.internalLibraryViewPresenter = ^(VLCLibraryAbstractSegmentViewController * const controller) {
            [(VLCLibraryVideoViewController *)controller presentVideoView];
        };
        self.internalSaveViewModePreference = ^(const NSInteger viewMode) {
            VLCLibraryWindowPersistentPreferences.sharedInstance.videoLibraryViewMode = viewMode;
        };
        self.internalGetViewModePreference = ^{
            return VLCLibraryWindowPersistentPreferences.sharedInstance.videoLibraryViewMode;
        };
        self.internalToolbarDisplayFlags = standardLibraryViewToolbarDisplayFlags;
        self.internalChildNodes = @[
            [[VLCLibraryVideoShowsSubSegment alloc] init],
            [[VLCLibraryVideoMoviesSubSegment alloc] init]
        ];
    }
    return self;
}

@end


// MARK: - Audio library view segments

@interface VLCLibraryMusicArtistSubSegment : VLCLibrarySegment
@end

@implementation VLCLibraryMusicArtistSubSegment

- (instancetype)init
{
    self = [super initWithSegmentType:VLCLibraryArtistsMusicSubSegmentType];
    if (self) {
        self.internalDisplayString = _NS("Artists");
        self.internalSearchFieldPlaceholder = _NS("Search your artists");
        if (@available(macOS 11.0, *)) {
            self.internalDisplayImage = [NSImage imageWithSystemSymbolName:@"music.mic"
                                                  accessibilityDescription:@"Music artists icon"];
        } else {
            self.internalDisplayImage = NSImage.VLCSidebarMusicImage;
            self.internalDisplayImage.template = YES;
        }
        self.internalMediaLibraryRequired = YES;
        self.internalLibraryViewControllerClass = VLCLibraryAudioViewController.class;
        self.internalLibraryViewControllerCreator = ^{
            return [[VLCLibraryAudioViewController alloc] initWithLibraryWindow:VLCMain.sharedInstance.libraryWindow];
        };
        self.internalLibraryViewPresenter = ^(VLCLibraryAbstractSegmentViewController * const controller) {
            [(VLCLibraryAudioViewController *)controller presentAudioView];
        };
        self.internalSaveViewModePreference = ^(const NSInteger viewMode) {
            VLCLibraryWindowPersistentPreferences.sharedInstance.artistLibraryViewMode = viewMode;
        };
        self.internalGetViewModePreference = ^{
            return VLCLibraryWindowPersistentPreferences.sharedInstance.artistLibraryViewMode;
        };
        self.internalToolbarDisplayFlags = standardLibraryViewToolbarDisplayFlags;
    }
    return self;
}

@end


@interface VLCLibraryMusicAlbumSubSegment : VLCLibrarySegment
@end

@implementation VLCLibraryMusicAlbumSubSegment

- (instancetype)init
{
    self = [super initWithSegmentType:VLCLibraryAlbumsMusicSubSegmentType];
    if (self) {
        self.internalDisplayString = _NS("Albums");
        self.internalSearchFieldPlaceholder = _NS("Search your albums");
        if (@available(macOS 11.0, *)) {
            self.internalDisplayImage = [NSImage imageWithSystemSymbolName:@"square.stack"
                                                  accessibilityDescription:@"Music albums icon"];
        } else {
            self.internalDisplayImage = NSImage.VLCSidebarMusicImage;
            self.internalDisplayImage.template = YES;
        }
        self.internalMediaLibraryRequired = YES;
        self.internalLibraryViewControllerClass = VLCLibraryAudioViewController.class;
        self.internalLibraryViewControllerCreator = ^{
            return [[VLCLibraryAudioViewController alloc] initWithLibraryWindow:VLCMain.sharedInstance.libraryWindow];
        };
        self.internalLibraryViewPresenter = ^(VLCLibraryAbstractSegmentViewController * const controller) {
            [(VLCLibraryAudioViewController *)controller presentAudioView];
        };
        self.internalSaveViewModePreference = ^(const NSInteger viewMode) {
            VLCLibraryWindowPersistentPreferences.sharedInstance.albumLibraryViewMode = viewMode;
        };
        self.internalGetViewModePreference = ^{
            return VLCLibraryWindowPersistentPreferences.sharedInstance.albumLibraryViewMode;
        };
        self.internalToolbarDisplayFlags = standardLibraryViewToolbarDisplayFlags;
    }
    return self;
}

@end


@interface VLCLibraryMusicSongSubSegment : VLCLibrarySegment
@end

@implementation VLCLibraryMusicSongSubSegment

- (instancetype)init
{
    self = [super initWithSegmentType:VLCLibrarySongsMusicSubSegmentType];
    if (self) {
        self.internalDisplayString = _NS("Songs");
        self.internalSearchFieldPlaceholder = _NS("Search your songs");
        if (@available(macOS 11.0, *)) {
            self.internalDisplayImage = [NSImage imageWithSystemSymbolName:@"music.note"
                                                  accessibilityDescription:@"Music songs icon"];
        } else {
            self.internalDisplayImage = NSImage.VLCSidebarMusicImage;
            self.internalDisplayImage.template = YES;
        }
        self.internalMediaLibraryRequired = YES;
        self.internalLibraryViewControllerClass = VLCLibraryAudioViewController.class;
        self.internalLibraryViewControllerCreator = ^{
            return [[VLCLibraryAudioViewController alloc] initWithLibraryWindow:VLCMain.sharedInstance.libraryWindow];
        };
        self.internalLibraryViewPresenter = ^(VLCLibraryAbstractSegmentViewController * const controller) {
            [(VLCLibraryAudioViewController *)controller presentAudioView];
        };
        self.internalSaveViewModePreference = ^(const NSInteger viewMode) {
            VLCLibraryWindowPersistentPreferences.sharedInstance.songsLibraryViewMode = viewMode;
        };
        self.internalGetViewModePreference = ^{
            return VLCLibraryWindowPersistentPreferences.sharedInstance.songsLibraryViewMode;
        };
        self.internalToolbarDisplayFlags = standardLibraryViewToolbarDisplayFlags;
    }
    return self;
}

@end


@interface VLCLibraryMusicGenreSubSegment : VLCLibrarySegment
@end

@implementation VLCLibraryMusicGenreSubSegment

- (instancetype)init
{
    self = [super initWithSegmentType:VLCLibraryGenresMusicSubSegmentType];
    if (self) {
        self.internalDisplayString = _NS("Genres");
        self.internalSearchFieldPlaceholder = _NS("Search your genres");
        if (@available(macOS 11.0, *)) {
            self.internalDisplayImage = [NSImage imageWithSystemSymbolName:@"guitars"
                                                  accessibilityDescription:@"Music genres icon"];
        } else {
            self.internalDisplayImage = NSImage.VLCSidebarMusicImage;
            self.internalDisplayImage.template = YES;
        }
        self.internalMediaLibraryRequired = YES;
        self.internalLibraryViewControllerClass = VLCLibraryAudioViewController.class;
        self.internalLibraryViewControllerCreator = ^{
            return [[VLCLibraryAudioViewController alloc] initWithLibraryWindow:VLCMain.sharedInstance.libraryWindow];
        };
        self.internalLibraryViewPresenter = ^(VLCLibraryAbstractSegmentViewController * const controller) {
            [(VLCLibraryAudioViewController *)controller presentAudioView];
        };
        self.internalSaveViewModePreference = ^(const NSInteger viewMode) {
            VLCLibraryWindowPersistentPreferences.sharedInstance.genreLibraryViewMode = viewMode;
        };
        self.internalGetViewModePreference = ^{
            return VLCLibraryWindowPersistentPreferences.sharedInstance.genreLibraryViewMode;
        };
        self.internalToolbarDisplayFlags = standardLibraryViewToolbarDisplayFlags;
    }
    return self;
}

@end


@interface VLCLibraryMusicSegment : VLCLibrarySegment
@end

@implementation VLCLibraryMusicSegment

- (instancetype)init
{
    self = [super initWithSegmentType:VLCLibraryMusicSegmentType];
    if (self) {
        self.internalDisplayString = _NS("Music");
        self.internalSearchFieldPlaceholder = _NS("Search your music");
        if (@available(macOS 11.0, *)) {
            self.internalDisplayImage = [NSImage imageWithSystemSymbolName:@"music.note"
                                                  accessibilityDescription:@"Music icon"];
        } else {
            self.internalDisplayImage = NSImage.VLCSidebarMusicImage;
            self.internalDisplayImage.template = YES;
        }
        self.internalMediaLibraryRequired = YES;
        self.internalLibraryViewControllerClass = VLCLibraryMusicViewController.class;
        self.internalLibraryViewControllerCreator = ^{
            return [[VLCLibraryMusicViewController alloc] initWithLibraryWindow:VLCMain.sharedInstance.libraryWindow];
        };
        self.internalLibraryViewPresenter = ^(VLCLibraryAbstractSegmentViewController * const controller) {
            [(VLCLibraryMusicViewController *)controller presentMusicView];
        };
        self.internalChildNodes = @[
            [[VLCLibraryMusicArtistSubSegment alloc] init],
            [[VLCLibraryMusicAlbumSubSegment alloc] init],
            [[VLCLibraryMusicSongSubSegment alloc] init],
            [[VLCLibraryMusicGenreSubSegment alloc] init],
        ];
    }
    return self;
}

@end


// MARK: - Playlist library view segments

@interface VLCLibraryPlaylistMusicPlaylistSubSegment : VLCLibrarySegment
@end

@implementation VLCLibraryPlaylistMusicPlaylistSubSegment

- (instancetype)init
{
    self = [super initWithSegmentType:VLCLibraryPlaylistsMusicOnlyPlaylistsSubSegmentType];
    if (self) {
        self.internalDisplayString = _NS("Music playlists");
        self.internalSearchFieldPlaceholder = _NS("Search your music playlists");
        if (@available(macOS 11.0, *)) {
            self.internalDisplayImage = [NSImage imageWithSystemSymbolName:@"music.note.list"
                                                  accessibilityDescription:@"Music playlists icon"];
        } else {
            self.internalDisplayImage = NSImage.VLCSidebarMusicImage;
            self.internalDisplayImage.template = YES;
        }
        self.internalMediaLibraryRequired = YES;
        self.internalLibraryViewControllerClass = VLCLibraryPlaylistViewController.class;
        self.internalLibraryViewControllerCreator = ^{
            return [[VLCLibraryPlaylistViewController alloc] initWithLibraryWindow:VLCMain.sharedInstance.libraryWindow];
        };
        self.internalLibraryViewPresenter = ^(VLCLibraryAbstractSegmentViewController * const controller) {
            [(VLCLibraryPlaylistViewController *)controller presentPlaylistsViewForPlaylistType:VLC_ML_PLAYLIST_TYPE_AUDIO_ONLY];
        };
        self.internalSaveViewModePreference = ^(const NSInteger viewMode) {
            VLCLibraryWindowPersistentPreferences.sharedInstance.musicOnlyPlaylistLibraryViewMode = viewMode;
        };
        self.internalGetViewModePreference = ^{
            return VLCLibraryWindowPersistentPreferences.sharedInstance.musicOnlyPlaylistLibraryViewMode;
        };
        self.internalToolbarDisplayFlags = standardLibraryViewToolbarDisplayFlags;
    }
    return self;
}

@end


@interface VLCLibraryPlaylistVideoPlaylistSubSegment : VLCLibrarySegment
@end

@implementation VLCLibraryPlaylistVideoPlaylistSubSegment

- (instancetype)init
{
    self = [super initWithSegmentType:VLCLibraryPlaylistsVideoOnlyPlaylistsSubSegmentType];
    if (self) {
        self.internalDisplayString = _NS("Video playlists");
        self.internalSearchFieldPlaceholder = _NS("Search your video playlists");
        if (@available(macOS 11.0, *)) {
            self.internalDisplayImage = [NSImage imageWithSystemSymbolName:@"list.and.film"
                                                  accessibilityDescription:@"Video playlists icon"];
        } else {
            self.internalDisplayImage = NSImage.VLCSidebarMovieImage;
            self.internalDisplayImage.template = YES;
        }
        self.internalMediaLibraryRequired = YES;
        self.internalLibraryViewControllerClass = VLCLibraryPlaylistViewController.class;
        self.internalLibraryViewControllerCreator = ^{
            return [[VLCLibraryPlaylistViewController alloc] initWithLibraryWindow:VLCMain.sharedInstance.libraryWindow];
        };
        self.internalLibraryViewPresenter = ^(VLCLibraryAbstractSegmentViewController * const controller) {
            [(VLCLibraryPlaylistViewController *)controller presentPlaylistsViewForPlaylistType:VLC_ML_PLAYLIST_TYPE_VIDEO_ONLY];
        };
        self.internalSaveViewModePreference = ^(const NSInteger viewMode) {
            VLCLibraryWindowPersistentPreferences.sharedInstance.videoOnlyPlaylistLibraryViewMode = viewMode;
        };
        self.internalGetViewModePreference = ^{
            return VLCLibraryWindowPersistentPreferences.sharedInstance.videoOnlyPlaylistLibraryViewMode;
        };
        self.internalToolbarDisplayFlags = standardLibraryViewToolbarDisplayFlags;
    }
    return self;
}

@end


@interface VLCLibraryPlaylistSegment : VLCLibrarySegment
@end

@implementation VLCLibraryPlaylistSegment

- (instancetype)init
{
    self = [super initWithSegmentType:VLCLibraryPlaylistsSegmentType];
    if (self) {
        self.internalDisplayString = _NS("Playlists");
        self.internalSearchFieldPlaceholder = _NS("Search your playlists");
        if (@available(macOS 11.0, *)) {
            self.internalDisplayImage = [NSImage imageWithSystemSymbolName:@"list.triangle"
                                                  accessibilityDescription:@"Playlists icon"];
        } else {
            self.internalDisplayImage = [NSImage imageNamed:NSImageNameListViewTemplate];
            self.internalDisplayImage.template = YES;
        }
        self.internalMediaLibraryRequired = YES;
        self.internalLibraryViewControllerClass = VLCLibraryPlaylistViewController.class;
        self.internalLibraryViewControllerCreator = ^{
            return [[VLCLibraryPlaylistViewController alloc] initWithLibraryWindow:VLCMain.sharedInstance.libraryWindow];
        };
        self.internalLibraryViewPresenter = ^(VLCLibraryAbstractSegmentViewController * const controller) {
            [(VLCLibraryPlaylistViewController *)controller presentPlaylistsViewForPlaylistType:VLC_ML_PLAYLIST_TYPE_ALL];
        };
        self.internalSaveViewModePreference = ^(const NSInteger viewMode) {
            VLCLibraryWindowPersistentPreferences.sharedInstance.playlistLibraryViewMode = viewMode;
        };
        self.internalGetViewModePreference = ^{
            return VLCLibraryWindowPersistentPreferences.sharedInstance.playlistLibraryViewMode;
        };
        self.internalToolbarDisplayFlags = standardLibraryViewToolbarDisplayFlags;
        self.internalChildNodes = @[
            [[VLCLibraryPlaylistMusicPlaylistSubSegment alloc] init],
            [[VLCLibraryPlaylistVideoPlaylistSubSegment alloc] init]
        ];
    }
    return self;
}

@end


// MARK: - Group library view segments

@interface VLCLibraryGroupSubSegment : VLCLibrarySegment

- (instancetype)initWithGroup:(VLCMediaLibraryGroup *)group;

@end

@implementation VLCLibraryGroupSubSegment

- (instancetype)initWithGroup:(VLCMediaLibraryGroup *)group
{
    self = [super initWithRepresentedObject:group];
    if (self) {
        self.internalDisplayString = group.displayString;
        self.internalSearchFieldPlaceholder = _NS("Search this group");
        if (@available(macOS 11.0, *)) {
            self.internalDisplayImage = [NSImage imageWithSystemSymbolName:@"play.rectangle"
                                                  accessibilityDescription:@"Group icon"];
        } else {
            self.internalDisplayImage = [NSImage imageNamed:NSImageNameTouchBarTagIconTemplate];
            self.internalDisplayImage.template = YES;
        }
        self.internalMediaLibraryRequired = YES;
        self.internalLibraryViewControllerClass = VLCLibraryGroupsViewController.class;
        self.internalLibraryViewControllerCreator = ^{
            return [[VLCLibraryGroupsViewController alloc] initWithLibraryWindow:VLCMain.sharedInstance.libraryWindow];
        };
        self.internalLibraryViewPresenter = ^(VLCLibraryAbstractSegmentViewController * const controller) {
            [(VLCLibraryGroupsViewController *)controller presentGroupsView];
        };
        self.internalSaveViewModePreference = ^(const NSInteger viewMode) {
            VLCLibraryWindowPersistentPreferences.sharedInstance.groupsLibraryViewMode = viewMode;
        };
        self.internalGetViewModePreference = ^{
            return VLCLibraryWindowPersistentPreferences.sharedInstance.groupsLibraryViewMode;
        };
        self.internalToolbarDisplayFlags = standardLibraryViewToolbarDisplayFlags;
    }
    return self;
}

@end


@interface VLCLibraryGroupSegment : VLCLibrarySegment
@end

@implementation VLCLibraryGroupSegment

- (instancetype)init
{
    self = [super initWithSegmentType:VLCLibraryGroupsSegmentType];
    if (self) {
        self.internalDisplayString = _NS("Groups");
        self.internalSearchFieldPlaceholder = _NS("Search your groups");
        if (@available(macOS 11.0, *)) {
            self.internalDisplayImage = [NSImage imageWithSystemSymbolName:@"rectangle.3.group"
                                                  accessibilityDescription:@"Groups icon"];
        } else {
            self.internalDisplayImage = [NSImage imageNamed:NSImageNameTouchBarTagIconTemplate];
            self.internalDisplayImage.template = YES;
        }
        self.internalMediaLibraryRequired = YES;
        self.internalLibraryViewControllerClass = VLCLibraryGroupsViewController.class;
        self.internalLibraryViewControllerCreator = ^{
            return [[VLCLibraryGroupsViewController alloc] initWithLibraryWindow:VLCMain.sharedInstance.libraryWindow];
        };
        self.internalLibraryViewPresenter = ^(VLCLibraryAbstractSegmentViewController * const controller) {
            [(VLCLibraryGroupsViewController *)controller presentGroupsView];
        };
        self.internalSaveViewModePreference = ^(const NSInteger viewMode) {
            VLCLibraryWindowPersistentPreferences.sharedInstance.groupsLibraryViewMode = viewMode;
        };
        self.internalGetViewModePreference = ^{
            return VLCLibraryWindowPersistentPreferences.sharedInstance.groupsLibraryViewMode;
        };
        self.internalToolbarDisplayFlags = standardLibraryViewToolbarDisplayFlags;

        VLCLibraryModel * const libraryModel =
            VLCMain.sharedInstance.libraryController.libraryModel;
        const NSUInteger groupCount = libraryModel.numberOfGroups;

        if (groupCount > 0) {
            NSArray<VLCMediaLibraryGroup *> * const groups = libraryModel.listOfGroups;
            NSMutableArray<VLCLibrarySegment *> * const groupNodes =
                [NSMutableArray arrayWithCapacity:groupCount];

            for (VLCMediaLibraryGroup * const group in groups) {
                [groupNodes addObject:[[VLCLibraryGroupSubSegment alloc] initWithGroup:group]];
            }

            self.internalChildNodes = groupNodes.copy;
        }
    }
    return self;
}

@end


// MARK: - Media source-based library view segments

@interface VLCLibraryBrowseBookmarkedLocationSubSegment : VLCLibrarySegment

- (instancetype)initWithBookmarkedLocation:(VLCLibrarySegmentBookmarkedLocation *)descriptor;

@end

@implementation VLCLibraryBrowseBookmarkedLocationSubSegment

- (instancetype)initWithBookmarkedLocation:(VLCLibrarySegmentBookmarkedLocation *)descriptor
{
    self = [super initWithRepresentedObject:descriptor];
    if (self) {
        self.internalDisplayString = descriptor.name;
        self.internalSearchFieldPlaceholder = _NS("Search this location");
        if (@available(macOS 11.0, *)) {
            self.internalDisplayImage =
                [NSImage imageWithSystemSymbolName:@"folder"
                          accessibilityDescription:@"Bookmarked location icon"];
        } else {
            self.internalDisplayImage = [NSImage imageNamed:NSImageNameFolder];
            self.internalDisplayImage.template = YES;
        }
        self.internalLibraryViewControllerClass = VLCLibraryGroupsViewController.class;
        self.internalLibraryViewControllerCreator = ^{
            return [[VLCLibraryMediaSourceViewController alloc] initWithLibraryWindow:VLCMain.sharedInstance.libraryWindow];
        };
        self.internalLibraryViewPresenter = ^(VLCLibraryAbstractSegmentViewController * const controller) {
            [(VLCLibraryMediaSourceViewController *)controller presentBrowseView];
        };
        self.internalSaveViewModePreference = ^(const NSInteger viewMode) {
            VLCLibraryWindowPersistentPreferences.sharedInstance.browseLibraryViewMode = viewMode;
        };
        self.internalGetViewModePreference = ^{
            return VLCLibraryWindowPersistentPreferences.sharedInstance.browseLibraryViewMode;
        };
        self.internalToolbarDisplayFlags = mediaSourceViewToolbarDisplayFlags;
    }
    return self;
}

@end


@interface VLCLibraryBrowseSegment : VLCLibrarySegment
@end

@implementation VLCLibraryBrowseSegment

- (instancetype)init
{
    self = [super initWithSegmentType:VLCLibraryBrowseSegmentType];
    if (self) {
        self.internalDisplayString = _NS("Browse");
        self.internalSearchFieldPlaceholder = _NS("Search this location");
        if (@available(macOS 11.0, *)) {
            self.internalDisplayImage = [NSImage imageWithSystemSymbolName:@"folder"
                                                  accessibilityDescription:@"Browse icon"];
        } else {
            self.internalDisplayImage = [NSImage imageNamed:NSImageNameFolder];
            self.internalDisplayImage.template = YES;
        }
        self.internalLibraryViewControllerClass = VLCLibraryMediaSourceViewController.class;
        self.internalLibraryViewControllerCreator = ^{
            return [[VLCLibraryMediaSourceViewController alloc] initWithLibraryWindow:VLCMain.sharedInstance.libraryWindow];
        };
        self.internalLibraryViewPresenter = ^(VLCLibraryAbstractSegmentViewController * const controller) {
            [(VLCLibraryMediaSourceViewController *)controller presentBrowseView];
        };
        self.internalSaveViewModePreference = ^(const NSInteger viewMode) {
            VLCLibraryWindowPersistentPreferences.sharedInstance.browseLibraryViewMode = viewMode;
        };
        self.internalGetViewModePreference = ^{
            return VLCLibraryWindowPersistentPreferences.sharedInstance.browseLibraryViewMode;
        };
        self.internalToolbarDisplayFlags = mediaSourceViewToolbarDisplayFlags;

        NSUserDefaults * const defaults = NSUserDefaults.standardUserDefaults;
        NSArray<NSString *> *bookmarkedLocations =
            [defaults stringArrayForKey:VLCLibraryBookmarkedLocationsKey];
        if (bookmarkedLocations == nil) {
            bookmarkedLocations = defaultBookmarkedLocations();
            [defaults setObject:bookmarkedLocations forKey:VLCLibraryBookmarkedLocationsKey];
        }

        const VLCLibrarySegmentType segmentType = VLCLibraryBrowseBookmarkedLocationSubSegmentType;
        NSMutableArray<NSTreeNode *> * const bookmarkedLocationNodes = NSMutableArray.array;
        NSMutableArray<NSString *> * const remainingBookmarkedLocations = bookmarkedLocations.mutableCopy;

        for (NSString * const locationMrl in bookmarkedLocations) {
            if (![NSFileManager.defaultManager fileExistsAtPath:[NSURL URLWithString:locationMrl].path]) {
                [remainingBookmarkedLocations removeObject:locationMrl];
                continue;
            }
            NSString * const locationName = [locationMrl.lastPathComponent stringByRemovingPercentEncoding];
            VLCLibrarySegmentBookmarkedLocation * const descriptor =
                [[VLCLibrarySegmentBookmarkedLocation alloc] initWithSegmentType:segmentType
                                                                            name:locationName
                                                                             mrl:locationMrl];
            VLCLibraryBrowseBookmarkedLocationSubSegment * const node =
                [[VLCLibraryBrowseBookmarkedLocationSubSegment alloc] initWithBookmarkedLocation:descriptor];
            [bookmarkedLocationNodes addObject:node];
        }

        self.internalChildNodes = bookmarkedLocationNodes.copy;

        if (bookmarkedLocations.count != remainingBookmarkedLocations.count) {
            [defaults setObject:remainingBookmarkedLocations forKey:VLCLibraryBookmarkedLocationsKey];
        }
    }
    return self;
}

@end


@interface VLCLibraryStreamsSegment : VLCLibrarySegment
@end

@implementation VLCLibraryStreamsSegment

- (instancetype)init
{
    self = [super initWithSegmentType:VLCLibraryStreamsSegmentType];
    if (self) {
        self.internalDisplayString = _NS("Streams");
        self.internalSearchFieldPlaceholder = _NS("Search your streams");
        if (@available(macOS 11.0, *)) {
            self.internalDisplayImage =
                [NSImage imageWithSystemSymbolName:@"antenna.radiowaves.left.and.right"
                          accessibilityDescription:@"Streams icon"];
        } else {
            self.internalDisplayImage = [NSImage imageNamed:NSImageNameActionTemplate];
            self.internalDisplayImage.template = YES;
        }
        self.internalLibraryViewControllerClass = VLCLibraryMediaSourceViewController.class;
        self.internalLibraryViewControllerCreator = ^{
            return [[VLCLibraryMediaSourceViewController alloc] initWithLibraryWindow:VLCMain.sharedInstance.libraryWindow];
        };
        self.internalLibraryViewPresenter = ^(VLCLibraryAbstractSegmentViewController * const controller) {
            [(VLCLibraryMediaSourceViewController *)controller presentStreamsView];
        };
        self.internalSaveViewModePreference = ^(const NSInteger viewMode) {
            VLCLibraryWindowPersistentPreferences.sharedInstance.streamLibraryViewMode = viewMode;
        };
        self.internalGetViewModePreference = ^{
            return VLCLibraryWindowPersistentPreferences.sharedInstance.streamLibraryViewMode;
        };
        self.internalToolbarDisplayFlags = mediaSourceViewToolbarDisplayFlags;
    }
    return self;
}

@end

// MARK: - VLCLibrarySegment

@implementation VLCLibrarySegment

+ (NSArray<VLCLibrarySegment *> *)librarySegments
{
    NSMutableArray *segments = [NSMutableArray array];

    if (VLCMain.sharedInstance.libraryController.shouldUseMediaLibrary) {
        [segments addObjectsFromArray:@[
            [[VLCLibraryHomeSegment alloc] init],
            [[VLCLibraryHeaderSegment alloc] initWithDisplayString:_NS("Library")],
            [[VLCLibrarySearchSegment alloc] init],
            [[VLCLibraryVideoSegment alloc] init],
            [[VLCLibraryMusicSegment alloc] init],
            [[VLCLibraryPlaylistSegment alloc] init],
            [[VLCLibraryFavoritesSegment alloc] init],
            [[VLCLibraryHistorySegment alloc] init],
            [[VLCLibraryGroupSegment alloc] init]
        ]];
    }

    [segments addObjectsFromArray:@[
        [[VLCLibraryHeaderSegment alloc] initWithDisplayString:_NS("Explore")],
        [[VLCLibraryBrowseSegment alloc] init],
        [[VLCLibraryStreamsSegment alloc] init],
    ]];

    return segments.copy;
}

+ (instancetype)segmentWithSegmentType:(VLCLibrarySegmentType)segmentType
{
    switch (segmentType) {
        case VLCLibraryHomeSegmentType:
            return [[VLCLibraryHomeSegment alloc] init];
        case VLCLibrarySearchSegmentType:
            return [[VLCLibrarySearchSegment alloc] init];
        case VLCLibraryFavoritesSegmentType:
            return [[VLCLibraryFavoritesSegment alloc] init];
        case VLCLibraryHistorySegmentType:
            return [[VLCLibraryHistorySegment alloc] init];
        case VLCLibraryVideoSegmentType:
            return [[VLCLibraryVideoSegment alloc] init];
        case VLCLibraryShowsVideoSubSegmentType:
            return [[VLCLibraryVideoShowsSubSegment alloc] init];
        case VLCLibraryMoviesVideoSubSegmentType:
            return [[VLCLibraryVideoMoviesSubSegment alloc] init];
        case VLCLibraryMusicSegmentType:
            return [[VLCLibraryMusicSegment alloc] init];
        case VLCLibraryArtistsMusicSubSegmentType:
            return [[VLCLibraryMusicArtistSubSegment alloc] init];
        case VLCLibraryAlbumsMusicSubSegmentType:
            return [[VLCLibraryMusicAlbumSubSegment alloc] init];
        case VLCLibrarySongsMusicSubSegmentType:
            return [[VLCLibraryMusicSongSubSegment alloc] init];
        case VLCLibraryGenresMusicSubSegmentType:
            return [[VLCLibraryMusicGenreSubSegment alloc] init];
        case VLCLibraryPlaylistsSegmentType:
            return [[VLCLibraryPlaylistSegment alloc] init];
        case VLCLibraryPlaylistsMusicOnlyPlaylistsSubSegmentType:
            return [[VLCLibraryPlaylistMusicPlaylistSubSegment alloc] init];
        case VLCLibraryPlaylistsVideoOnlyPlaylistsSubSegmentType:
            return [[VLCLibraryPlaylistVideoPlaylistSubSegment alloc] init];
        case VLCLibraryGroupsSegmentType:
            return [[VLCLibraryGroupSegment alloc] init];
        case VLCLibraryBrowseSegmentType:
            return [[VLCLibraryBrowseSegment alloc] init];
        case VLCLibraryStreamsSegmentType:
            return [[VLCLibraryStreamsSegment alloc] init];
        default:
            return nil;
    }
}

+ (instancetype)segmentForLibraryItem:(id<VLCMediaLibraryItemProtocol>)libraryItem
{
    if ([libraryItem isKindOfClass:VLCMediaLibraryAlbum.class]) {
        return [VLCLibrarySegment segmentWithSegmentType:VLCLibraryAlbumsMusicSubSegmentType];
    } else if ([libraryItem isKindOfClass:VLCMediaLibraryArtist.class]) {
        return [VLCLibrarySegment segmentWithSegmentType:VLCLibraryArtistsMusicSubSegmentType];
    } else if ([libraryItem isKindOfClass:VLCMediaLibraryGenre.class]) {
        return [VLCLibrarySegment segmentWithSegmentType:VLCLibraryGenresMusicSubSegmentType];
    } else if ([libraryItem isKindOfClass:VLCMediaLibraryGroup.class]) {
        return [VLCLibrarySegment segmentWithSegmentType:VLCLibraryGroupsSegmentType];
    }

    VLCMediaLibraryMediaItem * const mediaItem = (VLCMediaLibraryMediaItem *)libraryItem;
    const BOOL validMediaItem = mediaItem != nil;
    if (validMediaItem && mediaItem.mediaType == VLC_ML_MEDIA_TYPE_AUDIO) {
        return [VLCLibrarySegment segmentWithSegmentType:VLCLibrarySongsMusicSubSegmentType];
    } else if (validMediaItem && mediaItem.mediaType == VLC_ML_MEDIA_TYPE_VIDEO) {
        if (mediaItem.mediaSubType == VLC_ML_MEDIA_SUBTYPE_SHOW_EPISODE) {
            return [VLCLibrarySegment segmentWithSegmentType:VLCLibraryShowsVideoSubSegmentType];
        } else if (mediaItem.mediaSubType == VLC_ML_MEDIA_SUBTYPE_MOVIE) {
            return [VLCLibrarySegment segmentWithSegmentType:VLCLibraryMoviesVideoSubSegmentType];
        }
        return [VLCLibrarySegment segmentWithSegmentType:VLCLibraryVideoSegmentType];
    }

    NSLog(@"Unknown library item type provided, cannot find segment for it: %@", libraryItem.displayString);
    return nil;
}

- (instancetype)initWithSegmentType:(VLCLibrarySegmentType)segmentType
{
    return [VLCLibrarySegment treeNodeWithRepresentedObject:@(segmentType)];
}

- (instancetype)initWithRepresentedObject:(id)modelObject
{
    NSInteger segmentValue = VLCLibraryLowSentinelSegment;

    if ([modelObject isKindOfClass:NSNumber.class]) {
        NSNumber * const segmentNumber = (NSNumber *)modelObject;
        segmentValue = segmentNumber.integerValue;
    } else if ([modelObject isKindOfClass:VLCLibrarySegmentBookmarkedLocation.class]) {
        VLCLibrarySegmentBookmarkedLocation * const descriptor =
            (VLCLibrarySegmentBookmarkedLocation *)modelObject;
        segmentValue = descriptor.segmentType;
    } else if ([modelObject isKindOfClass:VLCMediaLibraryGroup.class]) {
        segmentValue = VLCLibraryGroupsGroupSubSegmentType;
    }

    NSAssert(segmentValue > VLCLibraryLowSentinelSegment &&
             segmentValue < VLCLibraryHighSentinelSegment,
             @"VLCLibrarySegment represented object must be a library segment type value!");

    self = [super initWithRepresentedObject:modelObject];
    if (self) {
        _segmentType = segmentValue;
    }
    return self;
}

- (NSArray<NSTreeNode *> *)childNodes
{
    return self.internalChildNodes;
}

- (NSInteger)childCount
{
    return [self childNodes].count;
}

- (NSString *)displayString
{
    return self.internalDisplayString;
}

- (nullable NSString *)searchFieldPlaceholder
{
    return self.internalSearchFieldPlaceholder;
}

- (NSImage *)displayImage
{
    return self.internalDisplayImage;
}

- (nullable Class)libraryViewControllerClass
{
    return self.internalLibraryViewControllerClass;
}

- (nullable VLCLibraryAbstractSegmentViewController *)newLibraryViewController
{
    return self.internalLibraryViewControllerCreator();
}

- (void)presentLibraryViewUsingController:(VLCLibraryAbstractSegmentViewController *)controller
{
    self.internalLibraryViewPresenter(controller);
}

- (NSInteger)viewMode
{
    return self.internalGetViewModePreference != nil
        ? self.internalGetViewModePreference()
        : VLCLibrarySmallestSentinelViewModeSegment;
}

- (void)setViewMode:(NSInteger)viewMode
{
    if (self.internalSaveViewModePreference != nil) {
        self.internalSaveViewModePreference(viewMode);
    }
}

- (NSUInteger)toolbarDisplayFlags
{
    return self.internalToolbarDisplayFlags;
}

- (BOOL)mediaLibraryRequired
{
    return self.internalMediaLibraryRequired;
}

@end
