/*****************************************************************************
 * VLCAudioPopoverController.m: MacOS X interface module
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

#import "VLCAudioPopoverController.h"

#import "extensions/NSString+Helpers.h"
#import "playqueue/VLCPlayerController.h"
#import "views/VLCUIUnits.h"

#import <vlc_fourcc.h>

static const double PlaybackDelayStepMilliseconds = 50.;
static const NSUInteger PlaybackDelayFractionDigits = 3;

static NSMenuItem *AddPopUpItem(NSPopUpButton *popup, NSString *title, id representedObject)
{
    NSMenuItem * const item = [[NSMenuItem alloc] initWithTitle:title action:NULL keyEquivalent:@""];
    item.representedObject = representedObject;
    [popup.menu addItem:item];
    return item;
}

@interface VLCAudioPopoverController ()

@property (nonatomic, weak) NSPopover *popover;

@end

@implementation VLCAudioPopoverController
{
    VLCPlayerController *_playerController;
    NSPopUpButton *_trackPopup;
    NSPopUpButton *_outputPopup;
    NSPopUpButton *_stereoPopup;
    NSTextField *_delayValue;
    NSStepper *_delayStepper;
    NSButton *_reset;
}

- (instancetype)initWithPlayerController:(VLCPlayerController *)playerController
{
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _playerController = playerController;
        NSNotificationCenter * const center = NSNotificationCenter.defaultCenter;
        NSArray<NSNotificationName> * const notifications = @[
            VLCPlayerTrackListChanged,
            VLCPlayerTrackSelectionChanged,
            VLCPlayerStateChanged,
            VLCPlayerCurrentMediaItemChanged,
            VLCPlayerAudioOutputDeviceChanged,
        ];
        for (NSNotificationName name in notifications) {
            [center addObserver:self
                       selector:@selector(playbackChanged:)
                           name:name
                         object:playerController];
        }
        [center addObserver:self
                   selector:@selector(delayChanged:)
                       name:VLCPlayerAudioDelayChanged
                     object:playerController];
    }
    return self;
}

- (NSPopUpButton *)popUpWithLabel:(NSTextField *)label action:(SEL)action
{
    NSPopUpButton * const button = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    button.target = self;
    button.action = action;
    button.accessibilityLabel = label.stringValue;
    return button;
}

- (NSStackView *)makeDelayControls
{
    const double maxDelayInMilliseconds = MS_FROM_VLC_TICK(INT64_MAX) - 1;
    NSNumberFormatter * const formatter = [[NSNumberFormatter alloc] init];
    formatter.numberStyle = NSNumberFormatterDecimalStyle;
    formatter.usesGroupingSeparator = NO;
    formatter.maximumFractionDigits = PlaybackDelayFractionDigits;
    formatter.minimum = @(-maxDelayInMilliseconds);
    formatter.maximum = @(maxDelayInMilliseconds);

    _delayValue = [NSTextField textFieldWithString:@""];
    _delayValue.formatter = formatter;
    _delayValue.target = self;
    _delayValue.action = @selector(adjustDelay:);
    _delayValue.cell.sendsActionOnEndEditing = YES;
    _delayValue.accessibilityLabel = _NS("Audio Delay");
    _delayValue.font = [NSFont monospacedDigitSystemFontOfSize:NSFont.systemFontSize weight:NSFontWeightRegular];
    _delayValue.alignment = NSTextAlignmentRight;
    [_delayValue setContentHuggingPriority:NSLayoutPriorityFittingSizeCompression
                            forOrientation:NSLayoutConstraintOrientationHorizontal];

    NSTextField * const unitLabel = [NSTextField labelWithString:_NS("ms")];

    _delayStepper = [[NSStepper alloc] initWithFrame:NSZeroRect];
    _delayStepper.target = self;
    _delayStepper.action = @selector(adjustDelay:);
    _delayStepper.accessibilityLabel = _NS("Audio Delay");
    _delayStepper.minValue = -maxDelayInMilliseconds;
    _delayStepper.maxValue = maxDelayInMilliseconds;
    _delayStepper.increment = PlaybackDelayStepMilliseconds;
    _delayStepper.valueWraps = NO;
    _delayStepper.continuous = YES;

    NSImage *resetImage = nil;
    if (@available(macOS 11.0, *)) {
        resetImage = [NSImage imageWithSystemSymbolName:@"arrow.counterclockwise" accessibilityDescription:nil];
    }
    resetImage = resetImage ?: [NSImage imageNamed:NSImageNameRefreshTemplate];
    _reset = [NSButton buttonWithImage:resetImage target:self action:@selector(resetDelay:)];
    _reset.toolTip = _NS("Reset Audio Delay");
    _reset.accessibilityLabel = _reset.toolTip;

    NSStackView * const controls = [NSStackView stackViewWithViews:@[
        _delayValue,
        unitLabel,
        _delayStepper,
        _reset,
    ]];
    controls.alignment = NSLayoutAttributeCenterY;
    controls.spacing = VLCUIUnits.smallSpacing;
    return controls;
}

- (void)loadView
{
    NSTextField * const trackLabel = [NSTextField labelWithString:_NS("Audio Track")];
    NSTextField * const outputLabel = [NSTextField labelWithString:_NS("Output")];
    NSTextField * const stereoLabel = [NSTextField labelWithString:_NS("Stereo Mode")];
    NSTextField * const delayLabel = [NSTextField labelWithString:_NS("Audio Delay")];

    _trackPopup = [self popUpWithLabel:trackLabel action:@selector(selectTrack:)];
    _outputPopup = [self popUpWithLabel:outputLabel action:@selector(selectDevice:)];
    _stereoPopup = [self popUpWithLabel:stereoLabel action:@selector(selectStereoMode:)];
    NSStackView * const delayControls = [self makeDelayControls];

    NSGridView * const grid = [NSGridView gridViewWithViews:@[
        @[trackLabel, _trackPopup],
        @[outputLabel, _outputPopup],
        @[stereoLabel, _stereoPopup],
        @[delayLabel, delayControls],
    ]];
    [grid columnAtIndex:0].xPlacement = NSGridCellPlacementTrailing;
    [grid columnAtIndex:1].xPlacement = NSGridCellPlacementFill;
    [grid columnAtIndex:1].width = VLCUIUnits.playbackSettingsPopoverControlColumnWidth;

    self.view = [[NSView alloc] initWithFrame:NSZeroRect];
    grid.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:grid];

    const CGFloat inset = VLCUIUnits.largeSpacing;
    [NSLayoutConstraint activateConstraints:@[
        [grid.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:inset],
        [grid.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-inset],
        [grid.topAnchor constraintEqualToAnchor:self.view.topAnchor constant:inset],
        [grid.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor constant:-inset],
    ]];
}

- (void)showPopover:(NSPopover *)popover relativeToView:(NSView *)anchor
{
    NSView * const contentView = self.view;
    self.popover = popover;
    [self refresh];

    popover.contentSize = contentView.fittingSize;
    const NSRectEdge edge = anchor.isFlipped ? NSMinYEdge : NSMaxYEdge;
    [popover showRelativeToRect:anchor.bounds
                         ofView:anchor
                  preferredEdge:edge];
}

- (void)playbackChanged:(NSNotification *)notification
{
    if (self.popover.shown) {
        [self refresh];
    }
}

- (void)refreshTracks
{
    NSArray<VLCTrackMetaData *> * const tracks = _playerController.audioTracks;
    [_trackPopup removeAllItems];
    _trackPopup.enabled = tracks.count > 0;
    if (!_trackPopup.enabled) {
        [_trackPopup addItemWithTitle:_NS("No audio tracks")];
        return;
    }

    NSMenuItem *selected = nil;
    for (VLCTrackMetaData *track in tracks) {
        NSString * const codec = toNSStr(vlc_fourcc_GetDescription(AUDIO_ES, track.codec));
        NSMenuItem * const item = AddPopUpItem(_trackPopup, track.name, track);
        if (codec.length > 0) {
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 140400
            if (@available(macOS 14.4, *)) {
                item.subtitle = codec;
            } else
#endif
            {
                item.title = [NSString stringWithFormat:@"%@ (%@)", track.name, codec];
            }
        }
        if (track.selected) {
            selected = item;
        }
    }
    [_trackPopup.menu addItem:NSMenuItem.separatorItem];
    NSMenuItem * const off = AddPopUpItem(_trackPopup, _NS("Off"), nil);
    [_trackPopup selectItem:selected ?: off];
}

- (void)refreshOptions:(NSArray<VLCAudioOption *> *)options popUp:(NSPopUpButton *)popup
{
    [popup removeAllItems];
    popup.enabled = options.count > 0;
    NSMenuItem *selected = nil;
    for (VLCAudioOption *option in options) {
        NSMenuItem * const item = AddPopUpItem(popup, option.title, option);
        if (option.selected) {
            selected = item;
        }
    }
    if (selected == nil) {
        selected = AddPopUpItem(popup, _NS("Unavailable"), nil);
        selected.hidden = popup.enabled;
    }
    [popup selectItem:selected];
}

- (void)refresh
{
    [self refreshTracks];
    [self refreshOptions:_playerController.audioOutputDevices popUp:_outputPopup];
    [self refreshOptions:_playerController.stereoModes popUp:_stereoPopup];
    [self delayChanged:nil];
}

- (void)delayChanged:(NSNotification *)notification
{
    const vlc_tick_t delay = _playerController.audioDelay;
    const BOOL hasMedia = _playerController.currentMedia != nil;
    const double delayInMilliseconds = (double)delay / VLC_TICK_FROM_MS(1);
    _delayValue.enabled = hasMedia;
    if (notification != nil || _delayValue.currentEditor == nil) {
        _delayValue.doubleValue = delayInMilliseconds;
    }
    _delayStepper.doubleValue = delayInMilliseconds;
    _delayStepper.enabled = hasMedia;
    _reset.enabled = hasMedia && delay != 0;
}

- (void)selectTrack:(NSPopUpButton *)sender
{
    VLCTrackMetaData * const track = sender.selectedItem.representedObject;
    if (track != nil) {
        [_playerController selectTrack:track exclusively:YES];
    } else {
        [_playerController unselectTracksFromCategory:AUDIO_ES];
    }
}

- (void)selectDevice:(NSPopUpButton *)sender
{
    [_playerController selectAudioOutputDevice:sender.selectedItem.representedObject];
    [self refresh];
}

- (void)selectStereoMode:(NSPopUpButton *)sender
{
    [_playerController selectStereoMode:sender.selectedItem.representedObject];
    [self refresh];
}

- (void)adjustDelay:(NSControl *)sender
{
    if (!sender.enabled || sender.objectValue == nil) {
        _delayValue.doubleValue = _delayStepper.doubleValue;
        return;
    }

    const vlc_tick_t delay = llround(VLC_TICK_FROM_MS(sender.doubleValue));
    if (delay != _playerController.audioDelay) {
        _playerController.audioDelay = delay;
    }
}

- (void)resetDelay:(id)sender
{
    _playerController.audioDelay = 0;
}

@end
