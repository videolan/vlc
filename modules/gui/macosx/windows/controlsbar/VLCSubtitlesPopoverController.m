/*****************************************************************************
 * VLCSubtitlesPopoverController.m: MacOS X interface module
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

#import "VLCSubtitlesPopoverController.h"

#import "VLCPlaybackAdjustmentControl.h"
#import "extensions/NSString+Helpers.h"
#import "main/VLCMain.h"
#import "menus/VLCMainMenu.h"
#import "playqueue/VLCPlayerController.h"
#import "views/VLCUIUnits.h"

// Match VLC's sub-text-scale configuration range.
static const double SubtitleNormalScalePercent = 100.;
static const double SubtitleMinimumScalePercent = 10.;
static const double SubtitleMaximumScalePercent = 500.;

// Match the position bounds in Qt's subtitle preferences.
static const double SubtitlePositionLimitPixels = 1024.;

@implementation VLCSubtitlesPopoverController
{
    NSPopUpButton *_trackPopup;
    NSPopUpButton *_secondaryPopup;
    NSSlider *_sizeSlider;
    NSTextField *_sizeValue;
    VLCPlaybackAdjustmentControl *_positionControl;
    NSButton *_addFileButton;
}

- (enum es_format_category_e)delayCategory
{
    return SPU_ES;
}

- (void)loadView
{
    NSTextField * const trackLabel = [NSTextField labelWithString:_NS("Subtitles")];
    NSTextField * const secondaryLabel = [NSTextField labelWithString:_NS("Secondary Subtitles")];
    NSTextField * const delayLabel = [NSTextField labelWithString:_NS("Subtitle Delay")];
    NSTextField * const sizeLabel = [NSTextField labelWithString:_NS("Size")];
    NSTextField * const positionLabel = [NSTextField labelWithString:_NS("Position")];

    _trackPopup = [self popUpWithLabel:trackLabel action:@selector(selectPrimary:)];
    _secondaryPopup = [self popUpWithLabel:secondaryLabel action:@selector(selectSecondary:)];
    NSView * const delayControl = [self delayControlWithLabel:delayLabel.stringValue resetLabel:_NS("Reset Subtitle Delay")];

    _sizeSlider = [NSSlider sliderWithValue:SubtitleNormalScalePercent
                                   minValue:SubtitleMinimumScalePercent
                                   maxValue:SubtitleMaximumScalePercent
                                     target:self
                                     action:@selector(changeSize:)];
    _sizeSlider.continuous = YES;
    _sizeSlider.accessibilityLabel = _NS("Subtitle Size");
    [_sizeSlider setContentHuggingPriority:NSLayoutPriorityFittingSizeCompression
                            forOrientation:NSLayoutConstraintOrientationHorizontal];
    _sizeValue = [NSTextField labelWithString:@""];
    NSStackView * const sizeControl = [NSStackView stackViewWithViews:@[_sizeSlider, _sizeValue]];
    sizeControl.alignment = NSLayoutAttributeCenterY;
    sizeControl.spacing = VLCUIUnits.mediumSpacing;

    __weak VLCSubtitlesPopoverController *weakSelf = self;
    _positionControl = [[VLCPlaybackAdjustmentControl alloc] initWithLabel:_NS("Subtitle Position")
                                                                      unit:_NS("px")
                                                                resetLabel:_NS("Reset Subtitle Position")
                                                                     limit:SubtitlePositionLimitPixels
                                                            fractionDigits:0
                                                                 increment:1.
                                                                    change:^(double value) {
        [weakSelf setPosition:lround(value)];
    }];
    _positionControl.toolTip = _NS("Positive values move subtitles up");
    _addFileButton = [NSButton buttonWithTitle:_NS("Add Subtitle File...") target:self action:@selector(addFile:)];

    NSArray<NSArray<NSView *> *> * const rows = @[
        @[trackLabel, _trackPopup],
        @[secondaryLabel, _secondaryPopup],
        @[delayLabel, delayControl],
        @[sizeLabel, sizeControl],
        @[positionLabel, _positionControl],
    ];
    [self setUpRows:rows footerButton:_addFileButton];
}

- (void)refreshTrackPopup:(NSPopUpButton *)popup
                   tracks:(NSArray<VLCTrackMetaData *> *)tracks
                 selected:(VLCTrackMetaData *)selected
                excluding:(VLCTrackMetaData *)other
                  enabled:(BOOL)enabled
{
    [popup removeAllItems];

    NSMenuItem * const off = [self addItemToPopUp:popup title:_NS("Off") representedObject:nil];
    NSMenuItem *selection = off;
    for (VLCTrackMetaData *track in tracks) {
        if (track == other) {
            continue;
        }
        NSMenuItem * const item = [self addTrack:track category:SPU_ES toPopUp:popup];
        if (track == selected) {
            selection = item;
        }
    }
    popup.enabled = enabled && (popup.numberOfItems > 1 || selected != nil);
    [popup selectItem:selection];
}

- (void)refresh
{
    [super refresh];
    const BOOL hasVideo = self.playerController.currentMedia != nil && self.playerController.activeVideoPlayback;
    NSArray<VLCTrackMetaData *> * const tracks = self.playerController.subtitleTracks;
    VLCTrackMetaData *primary = nil;
    VLCTrackMetaData *secondary = nil;
    for (VLCTrackMetaData *track in tracks) {
        if (!track.selected) {
            continue;
        }
        if (track.voutOrder == VLC_VOUT_ORDER_SECONDARY) {
            secondary = track;
        } else if (primary == nil) {
            primary = track;
        }
    }
    [self refreshTrackPopup:_trackPopup
                     tracks:tracks
                   selected:primary
                  excluding:secondary
                    enabled:hasVideo];
    [self refreshTrackPopup:_secondaryPopup
                     tracks:tracks
                   selected:secondary
                  excluding:primary
                    enabled:hasVideo && (primary != nil || secondary != nil)];
    _sizeSlider.enabled = hasVideo;
    [self updateSize];
    [self updatePositionPreservingEdit:YES];
    _addFileButton.enabled = hasVideo;
}

- (void)updatePositionPreservingEdit:(BOOL)preservingEdit
{
    vout_thread_t * const vout = [self videoOutput];
    const BOOL enabled = vout != NULL && self.playerController.activeVideoPlayback;
    const int64_t position = enabled ? var_GetInteger(vout, "sub-margin") : 0;
    [_positionControl updateValue:position enabled:enabled preservingEdit:preservingEdit];
    if (vout != NULL) {
        vout_Release(vout);
    }
}

- (void)setPosition:(long)position
{
    vout_thread_t * const vout = [self videoOutput];
    if (vout != NULL) {
        if (self.playerController.activeVideoPlayback) {
            var_SetInteger(vout, "sub-margin", position);
        }
        vout_Release(vout);
    }
    [self updatePositionPreservingEdit:NO];
}

- (void)selectPrimary:(NSPopUpButton *)sender
{
    [self.playerController selectSubtitleTrack:sender.selectedItem.representedObject secondary:NO];
}

- (void)selectSecondary:(NSPopUpButton *)sender
{
    [self.playerController selectSubtitleTrack:sender.selectedItem.representedObject secondary:YES];
}

- (void)updateSize
{
    const unsigned int size = self.playerController.subtitleTextScalingFactor;
    _sizeSlider.integerValue = size;
    _sizeValue.stringValue = [NSString localizedStringWithFormat:@"%.2f×", size / SubtitleNormalScalePercent];
}

- (void)changeSize:(NSSlider *)sender
{
    self.playerController.subtitleTextScalingFactor = (unsigned int)sender.integerValue;
    [self updateSize];
}

- (void)addFile:(NSButton *)sender
{
    if (!self.playerController.activeVideoPlayback || self.playerController.currentMedia == nil) {
        return;
    }
    [self.popover close];
    [VLCMain.sharedInstance.mainMenu addSubtitleFile:sender];
}

@end
