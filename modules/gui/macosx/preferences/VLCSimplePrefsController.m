/*****************************************************************************
 * VLCSimplePrefsController.m: Simple Preferences for Mac OS X
 *****************************************************************************
 * Copyright (C) 2008-2019 VLC authors and VideoLAN
 *
 * Authors: Felix Paul Kühne <fkuehne # videolan dot org>
 *          David Fuhrmann <dfuhrmann # videolan dot org>
 *          Serhii Bykov <esphynox@gmail.com>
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

#ifdef HAVE_CONFIG_H
# include "config.h"
#endif

#import "VLCSimplePrefsController.h"
#import "VLCMediaLibraryFolderManagementController.h"
#import "VLCHotkeyPreferencesController.h"
#import "VLCAudioPreferencesController.h"
#import "VLCVideoPreferencesController.h"
#import "VLCInputPreferencesController.h"
#import "VLCSubtitlesPreferencesController.h"
#import "VLCInterfacePreferencesController.h"

#import <vlc_configuration.h>
#import <vlc_interface.h>
#import <vlc_config_cat.h>

#import "extensions/NSString+Helpers.h"
#import "main/VLCMain.h"
#import "main/VLCMain+OldPrefs.h"
#import "preferences/prefs.h"
#import "library/VLCLibraryController.h"

static NSString* VLCSPrefsToolbarIdentifier = @"Our Simple Preferences Toolbar Identifier";
static NSString* VLCIntfSettingToolbarIdentifier = @"Intf Settings Item Identifier";
static NSString* VLCAudioSettingToolbarIdentifier = @"Audio Settings Item Identifier";
static NSString* VLCVideoSettingToolbarIdentifier = @"Video Settings Item Identifier";
static NSString* VLCOSDSettingToolbarIdentifier = @"Subtitles Settings Item Identifier";
static NSString* VLCInputSettingToolbarIdentifier = @"Input Settings Item Identifier";
static NSString* VLCMediaLibrarySettingToolbarIdentifier = @"Media Library Settings Item Identifier";
static NSString* VLCHotkeysSettingToolbarIdentifier = @"Hotkeys Settings Item Identifier";

@interface VLCSimplePrefsController() <NSToolbarDelegate, NSWindowDelegate>
{
    intf_thread_t *p_intf;
}
@property (nonatomic, strong) IBOutlet VLCHotkeyPreferencesController *hotkeyPreferencesController;
@property (nonatomic, strong) IBOutlet VLCAudioPreferencesController *audioPreferencesController;
@property (nonatomic, strong) IBOutlet VLCVideoPreferencesController *videoPreferencesController;
@property (nonatomic, strong) IBOutlet VLCInputPreferencesController *inputPreferencesController;
@property (nonatomic, strong) IBOutlet VLCSubtitlesPreferencesController *subtitlesPreferencesController;
@property (nonatomic, strong) IBOutlet VLCInterfacePreferencesController *interfacePreferencesController;
@property (nonatomic, strong) IBOutlet VLCMediaLibraryFolderManagementController *mediaLibraryManagementController;
@end

@implementation VLCSimplePrefsController

#pragma mark Initialisation

- (id)init
{
    self = [super initWithWindowNibName:@"SimplePreferences"];
    if (self) {
        p_intf = getIntf();
    }

    return self;
}

- (void)windowDidLoad
{
    [self initStrings];

    /* setup the toolbar */
    NSToolbar * toolbar = [[NSToolbar alloc] initWithIdentifier: VLCSPrefsToolbarIdentifier];
    [toolbar setAllowsUserCustomization: NO];
    [toolbar setAutosavesConfiguration: NO];
    [toolbar setDisplayMode: NSToolbarDisplayModeIconAndLabel];
    [toolbar setSizeMode: NSToolbarSizeModeRegular];
    [toolbar setDelegate: self];
    if (@available(macOS 11.0, *)) {
        self.window.toolbarStyle = NSWindowToolbarStylePreference;
    }
    [self.window setToolbar:toolbar];

    [self.window setCollectionBehavior: NSWindowCollectionBehaviorFullScreenAuxiliary];
    [self.window setHidesOnDeactivate:YES];

    for (id<VLCSimplePreferencesPane> pane in self.preferencePanes)
        [pane setupControls];

    // Workaround for Mac OS X Lion, which does not apply the same constraints when set in IB
    NSView *clipView = _contentView.superview;

    NSDictionary *views = @{ @"view": _contentView };
    NSArray *constraints = [NSLayoutConstraint constraintsWithVisualFormat:@"|[view]|" options:0 metrics:nil views:views];
    [clipView addConstraints:constraints];

    [_mediaLibraryManagementController setupControls];
}

#define CreateToolbarItem(name, desc, symbol, fallback, sel) \
    toolbarItem = create_toolbar_item(itemIdent, NSTR(name), NSTR(desc), symbol, fallback, self, @selector(sel))
static inline NSToolbarItem *
create_toolbar_item(
    NSString *itemIdent,
    NSString *name,
    NSString *desc,
    NSString *symbol,
    NSImageName fallback,
    id target,
    SEL selector
)
{
    NSToolbarItem *toolbarItem = [[NSToolbarItem alloc] initWithItemIdentifier: itemIdent];

    [toolbarItem setLabel:name];
    [toolbarItem setPaletteLabel:desc];

    [toolbarItem setToolTip:desc];
    NSImage *image = nil;
    if (@available(macOS 11.0, *)) {
        image = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:name];
    }
    if (image == nil) {
        image = [[NSImage imageNamed:fallback] copy];
        image.accessibilityDescription = name;
    }
    [toolbarItem setImage:image];

    [toolbarItem setTarget:target];
    [toolbarItem setAction:selector];

    [toolbarItem setEnabled:YES];
    [toolbarItem setAutovalidates:YES];

    return toolbarItem;
}

- (NSToolbarItem *) toolbar:(NSToolbar *)toolbar
      itemForItemIdentifier:(NSString *)itemIdent
  willBeInsertedIntoToolbar:(BOOL)willBeInserted
{
    NSToolbarItem *toolbarItem = nil;

    if ([itemIdent isEqual: VLCIntfSettingToolbarIdentifier]) {
        CreateToolbarItem(INTF_TITLE, INTF_TOOLTIP, @"macwindow", @"VLCInterfaceCone", showInterfaceSettings);
    } else if ([itemIdent isEqual: VLCAudioSettingToolbarIdentifier]) {
        CreateToolbarItem(AUDIO_TITLE, AUDIO_TOOLTIP, @"speaker.wave.2", @"VLCAudioCone", showAudioSettings);
    } else if ([itemIdent isEqual: VLCVideoSettingToolbarIdentifier]) {
        CreateToolbarItem(VIDEO_TITLE, VIDEO_TOOLTIP, @"film", @"VLCVideoCone", showVideoSettings);
    } else if ([itemIdent isEqual: VLCOSDSettingToolbarIdentifier]) {
        CreateToolbarItem(SUBPIC_TITLE, SUBPIC_TOOLTIP, @"captions.bubble", @"VLCSubtitleCone", showOSDSettings);
    } else if ([itemIdent isEqual: VLCInputSettingToolbarIdentifier]) {
        CreateToolbarItem(INPUT_TITLE, INPUT_TOOLTIP, @"cable.connector", @"VLCInputCone", showInputSettings);
    } else if ([itemIdent isEqual: VLCMediaLibrarySettingToolbarIdentifier]) {
        CreateToolbarItem(ML_TITLE, ML_TOOLTIP, @"books.vertical", NSImageNameFolderSmart, showMediaLibrarySettings);
    } else if ([itemIdent isEqual: VLCHotkeysSettingToolbarIdentifier]) {
        CreateToolbarItem(HOTKEYS_TITLE, HOTKEYS_TOOLTIP, @"keyboard", @"VLCHotkeysCone", showHotkeySettings);
    }

    return toolbarItem;
}

- (NSArray<NSString *> *)toolbarIdentifiers {
    static dispatch_once_t onceToken;
    static NSArray<NSString *> *toolbarIdentifiers = nil;

    dispatch_once(&onceToken, ^{
        if (VLCMain.sharedInstance.libraryController.shouldUseMediaLibrary) {
            toolbarIdentifiers = @[VLCIntfSettingToolbarIdentifier,
                                   VLCAudioSettingToolbarIdentifier,
                                   VLCVideoSettingToolbarIdentifier,
                                   VLCOSDSettingToolbarIdentifier,
                                   VLCInputSettingToolbarIdentifier,
                                   VLCMediaLibrarySettingToolbarIdentifier,
                                   VLCHotkeysSettingToolbarIdentifier,
                                   NSToolbarFlexibleSpaceItemIdentifier];
        } else {
            toolbarIdentifiers = @[VLCIntfSettingToolbarIdentifier,
                                   VLCAudioSettingToolbarIdentifier,
                                   VLCVideoSettingToolbarIdentifier,
                                   VLCOSDSettingToolbarIdentifier,
                                   VLCInputSettingToolbarIdentifier,
                                   VLCHotkeysSettingToolbarIdentifier,
                                   NSToolbarFlexibleSpaceItemIdentifier];
        }
    });

    return toolbarIdentifiers;
}

- (NSArray<NSString *> *)toolbarDefaultItemIdentifiers: (NSToolbar *)toolbar
{
    return [self toolbarIdentifiers];
}

- (NSArray<NSString *> *)toolbarAllowedItemIdentifiers: (NSToolbar *)toolbar
{
    return [self toolbarIdentifiers];
}

- (NSArray<NSString *> *)toolbarSelectableItemIdentifiers:(NSToolbar *)toolbar
{
    return [self toolbarIdentifiers];
}

- (BOOL)validateToolbarItem:(NSToolbarItem *)item
{
    if ([item.itemIdentifier isEqual:VLCMediaLibrarySettingToolbarIdentifier]) {
        return VLCMain.sharedInstance.libraryController.libraryModel != nil;
    }
    return YES;
}

- (void)initStrings
{
    /* generic stuff */
    [_showAllButton setTitle: _NS("Show All")];
    [_cancelButton setTitle: _NS("Cancel")];
    [_resetButton setTitle: _NS("Reset All")];
    [_saveButton setTitle: _NS("Save")];
    [self.window setTitle: _NS("Preferences")];
}

#pragma mark -
#pragma mark Setup controls

- (NSArray<id<VLCSimplePreferencesPane>> *)preferencePanes
{
    return @[_interfacePreferencesController,
             _audioPreferencesController,
             _videoPreferencesController,
             _inputPreferencesController,
             _subtitlesPreferencesController,
             _hotkeyPreferencesController];
}

- (void)resetControls
{
    for (id<VLCSimplePreferencesPane> pane in self.preferencePanes)
        [pane resetControls];
}

#pragma mark -
#pragma mark General actions

- (void)showSimplePrefs
{
    /* we want to show the interface settings, if no category was chosen */
    if ([[self.window toolbar] selectedItemIdentifier] == nil) {
        [[self.window toolbar] setSelectedItemIdentifier: VLCIntfSettingToolbarIdentifier];
        [self showInterfaceSettings];
    }

    [self resetControls];

    [self.window makeKeyAndOrderFront: self];
}

- (void)showSimplePrefsWithLevel:(NSInteger)i_window_level
{
    [self.window setLevel: i_window_level];
    [self showSimplePrefs];
}

- (IBAction)buttonAction:(id)sender
{
    if (sender == _cancelButton) {
        [_subtitlesPreferencesController closeFontPanel];
        [self.window orderOut: sender];
    } else if (sender == _saveButton) {
        [self saveChangedSettings];
        [_subtitlesPreferencesController closeFontPanel];
        [self.window orderOut: sender];
    } else if (sender == _showAllButton) {
        [self.window orderOut: self];
        [VLCMain.sharedInstance.preferences showPrefsWithLevel:[self.window level]];
    } else
        msg_Warn(p_intf, "unknown buttonAction sender");
}

- (IBAction)resetPreferences:(NSControl *)sender
{
    NSAlert *alert = [[NSAlert alloc] init];
    [alert setAlertStyle:NSAlertStyleInformational];
    [alert setMessageText:_NS("Reset Preferences")];
    [alert setInformativeText:_NS("This will reset VLC media player's preferences.\n\n"
                                  "Note that VLC will restart during the process, so your current "
                                  "play queue will be emptied and eventual playback, streaming or "
                                  "transcoding activities will stop immediately.\n\n"
                                  "The Media Library will not be affected.\n\n"
                                  "Are you sure you want to continue?")];
    [alert addButtonWithTitle:_NS("Cancel")];
    [alert addButtonWithTitle:_NS("Continue")];
    [alert beginSheetModalForWindow:[sender window] completionHandler:^(NSModalResponse returnCode) {
        if (returnCode == NSAlertSecondButtonReturn) {
            [VLCMain.sharedInstance resetPreferences];
        }
    }];
}

+ (BOOL)updateRightToLeftSettings
{
    return [VLCInterfacePreferencesController updateRightToLeftSettings];
}

- (void)saveChangedSettings
{
    for (id<VLCSimplePreferencesPane> pane in self.preferencePanes)
        [pane saveChangedSettings];

    fixIntfSettings();

    /* okay, let's save our changes to vlcrc */
    config_SaveConfigFile(p_intf);
    [NSNotificationCenter.defaultCenter postNotificationName:VLCConfigurationChangedNotification object:nil];
}

- (void)showSettingsForCategory:(NSView *)categoryView title:(NSString *)title
{
    self.window.title = title;
    [_contentView setSubviews:[NSArray array]];
    [_contentView addSubview:categoryView];

    NSDictionary *views = @{ @"view": categoryView };
    NSArray *constraints = [NSLayoutConstraint constraintsWithVisualFormat:@"|[view]|" options:0 metrics:nil views:views];
    [_contentView addConstraints:constraints];
    constraints = [NSLayoutConstraint constraintsWithVisualFormat:@"V:|[view]|" options:0 metrics:nil views:views];
    [_contentView addConstraints:constraints];

    [_scrollView layoutSubtreeIfNeeded];
    [_scrollView flashScrollers];
}

#pragma mark -
#pragma mark Specific actions

- (void)showInterfaceSettings
{
    [self showSettingsForCategory:_interfacePreferencesController.view title:NSTR(INTF_TITLE)];
}

- (void)showAudioSettings
{
    [self showSettingsForCategory:_audioPreferencesController.view title:NSTR(AUDIO_TITLE)];
}

- (void)showVideoSettings
{
    [self showSettingsForCategory:_videoPreferencesController.view title:NSTR(VIDEO_TITLE)];
}

- (void)showOSDSettings
{
    [self showSettingsForCategory:_subtitlesPreferencesController.view title:NSTR(SUBPIC_TITLE)];
}

- (void)showInputSettings
{
    [self showSettingsForCategory:_inputPreferencesController.view title:NSTR(INPUT_TITLE)];
}

- (void)showHotkeySettings
{
    [self showSettingsForCategory:_hotkeyPreferencesController.view title:NSTR(HOTKEYS_TITLE)];
}

- (void)showMediaLibrarySettings
{
    [self showSettingsForCategory:_mediaLibraryManagementController.view title:NSTR(ML_TITLE)];
}


@end
