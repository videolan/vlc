/*****************************************************************************
 * VLCLibraryWindowToolbarDelegate.h: MacOS X interface module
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

#import <Cocoa/Cocoa.h>

#import "library/VLCLibrarySegment.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_OPTIONS(NSUInteger, VLCLibraryWindowToolbarDisplayFlags) {
    VLCLibraryWindowToolbarDisplayFlagNavigationButtons = 1 << 0,
    VLCLibraryWindowToolbarDisplayFlagToggleViewModeSegmentButton = 1 << 1,
    VLCLibraryWindowToolbarDisplayFlagSortOrderButton = 1 << 2,
    VLCLibraryWindowToolbarDisplayFlagLibrarySearchBar = 1 << 3,
    VLCLibraryWindowToolbarDisplayFlagClearHistoryButton = 1 << 4,
    VLCLibraryWindowToolbarDisplayFlagBackButton = 1 << 5
};

extern NSString * const VLCLibraryWindowTrackingSeparatorToolbarItemIdentifier;

@class VLCLibraryPage;
@class VLCLibraryWindow;

@interface VLCLibraryWindowToolbarDelegate : NSObject<NSToolbarDelegate>

@property (readwrite, weak) IBOutlet VLCLibraryWindow *libraryWindow;
@property (readwrite, weak) IBOutlet NSToolbar *toolbar;

@property (readonly, strong) NSToolbarItem *trackingSeparatorToolbarItem;

@property (readwrite, weak) IBOutlet NSToolbarItem *vlcIconToolbarItem;
@property (readwrite, weak) IBOutlet NSToolbarItem *toggleNavSidebarToolbarItem;
@property (readwrite, weak) IBOutlet NSToolbarItem *backwardsToolbarItem;
@property (readwrite, weak) IBOutlet NSToolbarItem *forwardsToolbarItem;
@property (readwrite, weak) IBOutlet NSToolbarItem *libraryViewModeToolbarItem;
@property (readwrite, weak) IBOutlet NSToolbarItem *sortOrderToolbarItem;
@property (readwrite, weak) IBOutlet NSToolbarItem *flexibleSpaceToolbarItem;
@property (readwrite, weak) IBOutlet NSToolbarItem *librarySearchToolbarItem;
@property (readwrite, weak) IBOutlet NSToolbarItem *togglePlayQueueToolbarItem;
@property (readwrite, weak) IBOutlet NSToolbarItem *renderersToolbarItem;

- (IBAction)rendererControlAction:(id)sender;
- (void)applyVisiblityFlags:(VLCLibraryWindowToolbarDisplayFlags)flags;
- (void)updateSectionTitle:(NSString *)title page:(nullable VLCLibraryPage *)page;

@end

NS_ASSUME_NONNULL_END
