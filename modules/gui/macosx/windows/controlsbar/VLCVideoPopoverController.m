/*****************************************************************************
 * VLCVideoPopoverController.m: MacOS X interface module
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

#import "VLCVideoPopoverController.h"

#import "extensions/NSString+Helpers.h"
#import "main/VLCMain.h"
#import "menus/VLCMainMenu.h"
#import "playqueue/VLCPlayerController.h"
#import "views/VLCUIUnits.h"

static const float WindowSizeScales[] = { 0.5, 1., 2. };
static const NSInteger WindowSizeFitSegment = ARRAY_SIZE(WindowSizeScales);

@implementation VLCVideoPopoverController
{
    NSPopUpButton *_trackPopup;
    NSSegmentedControl *_windowSize;
    NSPopUpButton *_aspectRatio;
    NSPopUpButton *_crop;
    NSButton *_advanced;
    NSButton *_lockAspectRatio;
    NSPopUpButton *_deinterlace;
    NSPopUpButton *_deinterlaceMode;
    NSPopUpButton *_postProcessing;
    NSPopUpButton *_fullscreenDisplay;
    NSButton *_snapshot;
    NSGridView *_grid;
    NSInteger _advancedRow;
}

- (void)loadView
{
    NSTextField * const trackLabel = [NSTextField labelWithString:_NS("Video Track")];
    NSTextField * const sizeLabel = [NSTextField labelWithString:_NS("Window Size")];
    NSTextField * const aspectLabel = [NSTextField labelWithString:_NS("Aspect Ratio")];
    NSTextField * const cropLabel = [NSTextField labelWithString:_NS("Crop")];
    NSTextField * const advancedLabel = [NSTextField labelWithString:_NS("Advanced Options")];
    NSTextField * const deinterlaceLabel = [NSTextField labelWithString:_NS("Deinterlace")];
    NSTextField * const modeLabel = [NSTextField labelWithString:_NS("Deinterlace Mode")];
    NSTextField * const processingLabel = [NSTextField labelWithString:_NS("Post-Processing")];
    NSTextField * const displayLabel = [NSTextField labelWithString:_NS("Fullscreen Display")];

    _trackPopup = [self popUpWithLabel:trackLabel action:@selector(selectTrack:)];
    NSArray<NSString *> * const sizes = @[
        _NS("Half"),
        _NS("Normal"),
        _NS("Double"),
        _NS("Fit"),
    ];
    _windowSize = [NSSegmentedControl segmentedControlWithLabels:sizes
                                                    trackingMode:NSSegmentSwitchTrackingMomentary
                                                          target:self
                                                          action:@selector(resizeWindow:)];
    _windowSize.accessibilityLabel = sizeLabel.stringValue;
    _windowSize.segmentDistribution = NSSegmentDistributionFillEqually;
    [_windowSize setToolTip:_NS("Fit to Screen") forSegment:WindowSizeFitSegment];

    _aspectRatio = [self popUpWithLabel:aspectLabel action:@selector(selectGeometry:)];
    _crop = [self popUpWithLabel:cropLabel action:@selector(selectGeometry:)];

    _advanced = [NSButton buttonWithTitle:@"" target:self action:@selector(toggleAdvanced:)];
    _advanced.bezelStyle = NSBezelStyleDisclosure;
    [_advanced setButtonType:NSButtonTypeOnOff];
    _advanced.accessibilityLabel = advancedLabel.stringValue;
    NSStackView * const disclosure = [NSStackView stackViewWithViews:@[_advanced, advancedLabel]];
    disclosure.alignment = NSLayoutAttributeCenterY;
    disclosure.spacing = VLCUIUnits.smallSpacing;

    _lockAspectRatio = [NSButton checkboxWithTitle:_NS("Lock Aspect Ratio") target:self action:@selector(lockAspectRatio:)];
    _deinterlace = [self popUpWithLabel:deinterlaceLabel action:@selector(selectOption:)];
    _deinterlaceMode = [self popUpWithLabel:modeLabel action:@selector(selectOption:)];
    _postProcessing = [self popUpWithLabel:processingLabel action:@selector(selectOption:)];
    _fullscreenDisplay = [self popUpWithLabel:displayLabel action:@selector(selectOption:)];
    _snapshot = [NSButton buttonWithTitle:_NS("Take Snapshot") target:self action:@selector(takeSnapshot:)];

    NSArray<NSArray<NSView *> *> * const rows = @[
        @[trackLabel, _trackPopup],
        @[sizeLabel, _windowSize],
        @[aspectLabel, _aspectRatio],
        @[cropLabel, _crop],
        @[disclosure, NSGridCell.emptyContentView],
        @[NSGridCell.emptyContentView, _lockAspectRatio],
        @[deinterlaceLabel, _deinterlace],
        @[modeLabel, _deinterlaceMode],
        @[processingLabel, _postProcessing],
        @[displayLabel, _fullscreenDisplay],
    ];
    _grid = [self setUpRows:rows footerButton:_snapshot];
    CGFloat labelWidth = 0.;
    for (NSArray<NSView *> *row in rows) {
        NSView * const label = row.firstObject;
        if ([label isKindOfClass:NSTextField.class]) {
            labelWidth = MAX(labelWidth, label.fittingSize.width);
        }
    }
    [_grid columnAtIndex:0].width = labelWidth;
    _advancedRow = [_grid indexOfRow:[_grid cellForView:disclosure].row];
    [[_grid rowAtIndex:_advancedRow] mergeCellsInRange:NSMakeRange(0, _grid.numberOfColumns)];
    [_grid cellForView:disclosure].xPlacement = NSGridCellPlacementLeading;
    [_grid cellForView:_lockAspectRatio].xPlacement = NSGridCellPlacementLeading;
    [self updateAdvancedRows];
}

- (void)viewDidDisappear
{
    [super viewDidDisappear];
    // Video option items retain their video output.
    NSArray<NSPopUpButton *> * const options = @[
        _aspectRatio,
        _crop,
        _deinterlace,
        _deinterlaceMode,
    ];
    for (NSPopUpButton *popup in options) {
        [popup removeAllItems];
    }
}

- (BOOL)canChooseFullscreenDisplay
{
    return !var_InheritBool(getIntf(), "macosx-nativefullscreenmode");
}

- (void)updateAdvancedRows
{
    const BOOL expanded = _advanced.state == NSControlStateValueOn;
    for (NSInteger index = _advancedRow + 1; index < _grid.numberOfRows; ++index) {
        [_grid rowAtIndex:index].hidden = !expanded;
    }
    if (expanded && !self.canChooseFullscreenDisplay) {
        [_grid cellForView:_fullscreenDisplay].row.hidden = YES;
    }
    _advanced.accessibilityExpanded = expanded;
}

- (void)toggleAdvanced:(NSButton *)sender
{
    [self updateAdvancedRows];
    if (self.isPopoverVisible) {
        self.popover.contentSize = self.view.fittingSize;
    }
}

- (void)refreshVideoTracksWithVideo:(BOOL)hasVideo
{
    NSArray<VLCTrackMetaData *> * const tracks = self.playerController.videoTracks;
    [_trackPopup removeAllItems];
    _trackPopup.enabled = hasVideo && tracks.count > 0;
    if (tracks.count == 0) {
        [_trackPopup addItemWithTitle:_NS("No video tracks")];
        return;
    }

    NSMenuItem * const off = [self addItemToPopUp:_trackPopup title:_NS("Off") representedObject:nil];
    NSMenuItem *selected = off;
    for (VLCTrackMetaData *track in tracks) {
        NSMenuItem * const item = [self addTrack:track category:VIDEO_ES toPopUp:_trackPopup];
        if (track.selected && selected == off) {
            selected = item;
        }
    }
    [_trackPopup selectItem:selected];
}

- (void)refreshOptions:(NSArray<NSMenuItem *> *)options
                 popUp:(NSPopUpButton *)popup
          currentTitle:(NSString *)currentTitle
                custom:(BOOL)custom
{
    [popup removeAllItems];
    popup.enabled = options.count > 0;

    NSMenuItem *selected = nil;
    for (NSMenuItem *option in options) {
        NSMenuItem * const item = [self addItemToPopUp:popup title:option.title representedObject:option];
        item.enabled = option.enabled;
        if (option.state == NSControlStateValueOn) {
            selected = item;
        }
    }
    if (custom && popup.enabled) {
        [popup.menu addItem:NSMenuItem.separatorItem];
        [self addItemToPopUp:popup title:_NS("Custom…") representedObject:nil];
    }
    if (selected == nil) {
        selected = [self addItemToPopUp:popup title:currentTitle ?: _NS("Unavailable") representedObject:nil];
        selected.hidden = popup.enabled;
    }
    [popup selectItem:selected];
}

- (void)refreshVideoOptions:(NSPopUpButton *)popup
                   variable:(const char *)variable
                     output:(vout_thread_t *)vout
                     custom:(BOOL)custom
{
    VLCMainMenu * const menu = VLCMain.sharedInstance.mainMenu;
    NSArray<NSMenuItem *> * const options = vout != NULL ? [menu choicesForVideoOutput:vout variable:variable] : nil;
    char * const value = vout != NULL && custom ? var_GetNonEmptyString(vout, variable) : NULL;
    NSString * const title = value != NULL ? toNSStr(value) : nil;
    free(value);
    [self refreshOptions:options popUp:popup currentTitle:title custom:custom];
}

- (void)refresh
{
    VLCMainMenu * const menu = VLCMain.sharedInstance.mainMenu;
    vout_thread_t * const vout = [self videoOutput];
    const BOOL active = self.playerController.currentMedia != nil && self.playerController.activeVideoPlayback;
    vout_thread_t * const activeVout = active ? vout : NULL;
    const BOOL enabled = activeVout != NULL;

    [self refreshVideoTracksWithVideo:enabled];
    _windowSize.enabled = enabled;
    _lockAspectRatio.enabled = enabled;
    _lockAspectRatio.state = self.playerController.aspectRatioIsLocked ? NSControlStateValueOn : NSControlStateValueOff;
    _snapshot.enabled = enabled;

    [self refreshVideoOptions:_aspectRatio variable:"aspect-ratio" output:activeVout custom:YES];
    [self refreshVideoOptions:_crop variable:"crop" output:activeVout custom:YES];
    [self refreshVideoOptions:_deinterlace variable:"deinterlace" output:activeVout custom:NO];
    [self refreshVideoOptions:_deinterlaceMode variable:"deinterlace-mode" output:activeVout custom:NO];
    [self refreshOptions:enabled ? menu.postprocessingMenu.itemArray : nil
                   popUp:_postProcessing
            currentTitle:nil
                  custom:NO];
    [self refreshOptions:enabled && self.canChooseFullscreenDisplay ? [menu fullscreenDisplayChoices] : nil
                   popUp:_fullscreenDisplay
            currentTitle:nil
                  custom:NO];
    [self updateAdvancedRows];
    if (vout != NULL) {
        vout_Release(vout);
    }
}

- (void)selectTrack:(NSPopUpButton *)sender
{
    VLCTrackMetaData * const track = sender.selectedItem.representedObject;
    if (track != nil) {
        [self.playerController selectTrack:track exclusively:YES];
    } else {
        [self.playerController unselectTracksFromCategory:VIDEO_ES];
    }
}

- (void)resizeWindow:(NSSegmentedControl *)sender
{
    const NSInteger segment = sender.selectedSegment;
    NSWindow * const window = self.anchor.window;
    if (window == nil || segment < 0 || segment > WindowSizeFitSegment) {
        return;
    }

    [self.popover close];
    if (segment == WindowSizeFitSegment) {
        [window performZoom:sender];
        return;
    }

    vout_thread_t * const vout = [self videoOutput];
    if (vout != NULL) {
        var_SetFloat(vout, "zoom", WindowSizeScales[segment]);
        vout_Release(vout);
    }
}

- (void)lockAspectRatio:(NSButton *)sender
{
    self.playerController.aspectRatioIsLocked = sender.state == NSControlStateValueOn;
}

- (void)selectOption:(NSPopUpButton *)sender
{
    NSMenuItem * const option = sender.selectedItem.representedObject;
    if (option.action != NULL) {
        [NSApp sendAction:option.action to:option.target from:option];
    }
}

- (void)selectGeometry:(NSPopUpButton *)sender
{
    NSMenuItem * const choice = sender.selectedItem;
    if (choice.representedObject != nil) {
        [self selectOption:sender];
        return;
    }
    NSWindow * const window = self.anchor.window;
    if (choice == nil || choice.hidden || window == nil) {
        return;
    }
    [self.popover close];
    [VLCMain.sharedInstance.mainMenu showCustomVideoGeometryForVariable:sender == _aspectRatio ? "aspect-ratio" : "crop"
                                                               inWindow:window];
}

- (void)takeSnapshot:(NSButton *)sender
{
    [self.popover close];
    [self.playerController takeSnapshot];
}

@end
