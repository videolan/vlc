/*****************************************************************************
 * VLCBookmarksTableViewDataSource.m: MacOS X interface module bookmarking functionality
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

#import "VLCBookmarksTableViewDataSource.h"

#import "VLCBookmark.h"

#import "extensions/NSString+Helpers.h"

#import "library/VLCInputItem.h"
#import "library/VLCLibraryController.h"
#import "library/VLCLibraryDataTypes.h"
#import "library/VLCLibraryModel.h"

#import "main/VLCMain.h"

#import "playqueue/VLCPlayerController.h"
#import "playqueue/VLCPlayQueueController.h"

#import "views/VLCTimeFormatter.h"

#import <vlc_media_library.h>

NSNotificationName const VLCBookmarksDidChangeNotification = @"VLCBookmarksDidChangeNotification";

NSString * const VLCBookmarksTableViewCellIdentifier = @"VLCBookmarksTableViewCellIdentifier";

NSString * const VLCBookmarksTableViewNameTableColumnIdentifier = @"name";
NSString * const VLCBookmarksTableViewDescriptionTableColumnIdentifier = @"description";
NSString * const VLCBookmarksTableViewTimeTableColumnIdentifier = @"time_offset";

static void bookmarksLibraryCallback(void *p_data, const vlc_ml_event_t *p_event)
{
    switch (p_event->i_type)
    {
        case VLC_ML_EVENT_BOOKMARKS_ADDED:
        case VLC_ML_EVENT_BOOKMARKS_DELETED:
        case VLC_ML_EVENT_BOOKMARKS_UPDATED:
        {
            // Need to reload data on main queue
            VLCBookmarksTableViewDataSource * const dataSource = (__bridge VLCBookmarksTableViewDataSource *)p_data;
            dispatch_async(dispatch_get_main_queue(), ^{
                [dataSource updateBookmarks];
            });
        }
        break;
        default:
            break;
    }
}

@interface VLCBookmarksTableViewDataSource ()
{
    vlc_medialibrary_t *_mediaLibrary;
    VLCPlayerController *_playerController;
    vlc_ml_event_callback_t *_eventCallback;
}

@property (readwrite, copy) NSArray<VLCBookmark *> *bookmarks;

@end

@implementation VLCBookmarksTableViewDataSource

- (instancetype)init
{
    self = [super init];
    if (self) {
        [self setup];
    }
    return self;
}

- (void)setup
{
    _playerController = VLCMain.sharedInstance.playQueueController.playerController;
    _mediaLibrary = vlc_ml_instance_get(getIntf());
    [self updateLibraryItemId];

    [NSNotificationCenter.defaultCenter addObserver:self
                                           selector:@selector(currentMediaItemChanged:)
                                               name:VLCPlayerCurrentMediaItemChanged
                                             object:nil];

    if (_mediaLibrary != NULL) {
        _eventCallback = vlc_ml_event_register_callback(_mediaLibrary, bookmarksLibraryCallback, (__bridge void *)self);
        [NSNotificationCenter.defaultCenter addObserver:self
                                               selector:@selector(applicationWillTerminate:)
                                                   name:NSApplicationWillTerminateNotification
                                                 object:nil];
    }
}

- (void)applicationWillTerminate:(NSNotification *)notification
{
    if (_eventCallback != NULL) {
        vlc_ml_event_unregister_callback(_mediaLibrary, _eventCallback);
        _eventCallback = NULL;
    }
    _mediaLibrary = NULL;
}

- (void)updateLibraryItemId
{
    VLCMediaLibraryMediaItem * const currentMediaItem =
        _mediaLibrary != NULL ? [VLCMediaLibraryMediaItem mediaItemForURL:_playerController.URLOfCurrentMediaItem] : nil;
    _libraryItemId = currentMediaItem != nil ? currentMediaItem.libraryID : -1;
    [self updateBookmarks];
}

- (void)updateBookmarks
{
    vlc_ml_bookmark_list_t * const vlcBookmarks = _mediaLibrary != NULL && _libraryItemId > 0
        ? vlc_ml_list_media_bookmarks(_mediaLibrary, NULL, _libraryItemId)
        : NULL;

    if (vlcBookmarks == NULL) {
        self.bookmarks = @[];
    } else {
        NSMutableArray<VLCBookmark *> * const tempBookmarks = [NSMutableArray arrayWithCapacity:vlcBookmarks->i_nb_items];
        for (size_t i = 0; i < vlcBookmarks->i_nb_items; i++) {
            VLCBookmark * const bookmark = [VLCBookmark bookmarkWithVlcBookmark:vlcBookmarks->p_items[i]];
            [tempBookmarks addObject:bookmark];
        }
        self.bookmarks = tempBookmarks;
        vlc_ml_bookmark_list_release(vlcBookmarks);
    }

    [_tableView reloadData];
    [NSNotificationCenter.defaultCenter postNotificationName:VLCBookmarksDidChangeNotification object:self];
}

- (void)currentMediaItemChanged:(NSNotification * const)notification
{
    [self updateLibraryItemId];
}

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView
{
    if (_bookmarks == nil) {
        return 0;
    }

    return _bookmarks.count;
}

- (nullable VLCBookmark *)bookmarkForRow:(NSInteger)row
{
    if (row < 0 || (NSUInteger)row >= _bookmarks.count) {
        return nil;
    }

    return _bookmarks[(NSUInteger)row];
}

- (id)tableView:(NSTableView *)tableView objectValueForTableColumn:(NSTableColumn *)tableColumn row:(NSInteger)row
{
    if (_bookmarks == nil || _bookmarks.count == 0) {
        return @"";
    }

    VLCBookmark * const bookmark = [self bookmarkForRow:row];
    if (bookmark == nil) {
        return @"";
    }

    NSString * const identifier = [tableColumn identifier];

    if ([identifier isEqualToString:VLCBookmarksTableViewNameTableColumnIdentifier]) {
        return bookmark.bookmarkName;
    } else if ([identifier isEqualToString:VLCBookmarksTableViewDescriptionTableColumnIdentifier]) {
        return bookmark.bookmarkDescription;
    } else if ([identifier isEqualToString:VLCBookmarksTableViewTimeTableColumnIdentifier]) {
        return [NSString stringWithTime:bookmark.bookmarkTime / 1000];
    }

    return @"";
}

- (void)tableView:(NSTableView *)tableView
   setObjectValue:(id)object
   forTableColumn:(NSTableColumn *)tableColumn
              row:(NSInteger)row
{
    VLCBookmark * const bookmark = [self bookmarkForRow:row];
    if (bookmark == nil) {
        return;
    }

    VLCBookmark * const originalBookmark = [bookmark copy];

    NSString * const columnIdentifier = tableColumn.identifier;

    if ([columnIdentifier isEqualToString:VLCBookmarksTableViewNameTableColumnIdentifier]) {
        NSString * const newName = (NSString *)object;
        bookmark.bookmarkName = newName;
    } else if ([columnIdentifier isEqualToString:VLCBookmarksTableViewDescriptionTableColumnIdentifier]) {
        NSString * const newDescription = (NSString *)object;
        bookmark.bookmarkDescription = newDescription;
    } else if ([columnIdentifier isEqualToString:VLCBookmarksTableViewTimeTableColumnIdentifier]) {
        NSString * const timeString = (NSString *)object;
        VLCTimeFormatter * const formatter = [[VLCTimeFormatter alloc] init];
        NSString *error = nil;
        NSNumber *time = nil;
        [formatter getObjectValue:&time forString:timeString errorDescription:&error];

        if (error == nil) {
            bookmark.bookmarkTime = time.longLongValue;
        } else {
            msg_Err(getIntf(), "Cannot set bookmark time as invalid string format for time was received");
        }
    }

    [self editBookmark:bookmark originalBookmark:originalBookmark];
    [tableView reloadData];
}

- (BOOL)canAddBookmark
{
    return _mediaLibrary != NULL && _libraryItemId > 0 && _playerController.time >= 0;
}

- (void)addBookmark
{
    const vlc_tick_t time = _playerController.time;
    if (_mediaLibrary == NULL || _libraryItemId <= 0 || time < 0) {
        return;
    }

    const int64_t bookmarkTime = MS_FROM_VLC_TICK(time);
    if (vlc_ml_media_add_bookmark(_mediaLibrary, _libraryItemId, bookmarkTime) != VLC_SUCCESS) {
        return;
    }
    vlc_ml_media_update_bookmark(_mediaLibrary,
                                 _libraryItemId,
                                 bookmarkTime,
                                 [_NS("New bookmark") UTF8String],
                                 [_NS("Description of new bookmark.") UTF8String]);

    [self updateBookmarks];
}

- (void)editBookmark:(VLCBookmark *)bookmark originalBookmark:(VLCBookmark *)originalBookmark
{
    if (_mediaLibrary == NULL || _libraryItemId <= 0) {
        return;
    }

    if (originalBookmark.bookmarkTime != bookmark.bookmarkTime) {
        [self removeBookmark:originalBookmark];
        vlc_ml_media_add_bookmark(_mediaLibrary, _libraryItemId, bookmark.bookmarkTime);
    }

    vlc_ml_media_update_bookmark(_mediaLibrary,
                                 _libraryItemId,
                                 bookmark.bookmarkTime,
                                 bookmark.bookmarkName.UTF8String,
                                 bookmark.bookmarkDescription.UTF8String);

    [self updateBookmarks];
}

- (void)removeBookmarkWithTime:(const int64_t)bookmarkTime
{
    if (_mediaLibrary == NULL || _libraryItemId <= 0) {
        return;
    }

    vlc_ml_media_remove_bookmark(_mediaLibrary, _libraryItemId, bookmarkTime);
    [self updateBookmarks];
}

- (void)removeBookmark:(VLCBookmark *)bookmark
{
    [self removeBookmarkWithTime:bookmark.bookmarkTime];
}

- (void)clearBookmarks
{
    if (_mediaLibrary == NULL || _libraryItemId <= 0) {
        return;
    }

    vlc_ml_media_remove_all_bookmarks(_mediaLibrary, _libraryItemId);
    [self updateBookmarks];
}

@end
