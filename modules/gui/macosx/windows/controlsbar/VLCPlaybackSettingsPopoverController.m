/*****************************************************************************
 * VLCPlaybackSettingsPopoverController.m: MacOS X interface module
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

#import "VLCPlaybackSettingsPopoverController.h"

#import "extensions/NSString+Helpers.h"
#import "main/VLCMain.h"
#import "menus/VLCMainMenu.h"
#import "playqueue/VLCPlayerController.h"
#import "views/VLCUIUnits.h"
#import "windows/video/VLCMainVideoViewController.h"
#import "windows/video/VLCVideoWindowCommon.h"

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

static NSMenuItem *AddTrackPopUpItem(NSPopUpButton *popup, VLCTrackMetaData *track, enum es_format_category_e category)
{
    NSMenuItem * const item = AddPopUpItem(popup, track.name, track);
    NSString * const codec = toNSStr(vlc_fourcc_GetDescription(category, track.codec));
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
    return item;
}

static NSNumberFormatter *AdjustmentFormatter(double minimum, double maximum, NSUInteger fractionDigits)
{
    NSNumberFormatter * const formatter = [[NSNumberFormatter alloc] init];
    formatter.numberStyle = NSNumberFormatterDecimalStyle;
    formatter.usesGroupingSeparator = NO;
    formatter.allowsFloats = fractionDigits > 0;
    formatter.maximumFractionDigits = fractionDigits;
    formatter.minimum = @(minimum);
    formatter.maximum = @(maximum);
    return formatter;
}

@interface VLCPlaybackAdjustmentControl : NSStackView

- (instancetype)initWithLabel:(NSString *)label
                         unit:(NSString *)unit
                   resetLabel:(NSString *)resetLabel
                    formatter:(NSNumberFormatter *)formatter
                    increment:(double)increment
                       change:(void (^)(double value))change;

- (void)updateValue:(double)value enabled:(BOOL)enabled preservingEdit:(BOOL)preservingEdit;

@end

@implementation VLCPlaybackAdjustmentControl
{
    NSTextField *_value;
    NSStepper *_stepper;
    NSButton *_reset;
    void (^_change)(double);
}

- (instancetype)initWithLabel:(NSString *)label
                         unit:(NSString *)unit
                   resetLabel:(NSString *)resetLabel
                    formatter:(NSNumberFormatter *)formatter
                    increment:(double)increment
                       change:(void (^)(double value))change
{
    self = [super initWithFrame:NSZeroRect];
    if (self) {
        _change = [change copy];

        _value = [NSTextField textFieldWithString:@""];
        _value.formatter = formatter;
        _value.target = self;
        _value.action = @selector(adjust:);
        _value.cell.sendsActionOnEndEditing = YES;
        _value.accessibilityLabel = label;
        _value.font = [NSFont monospacedDigitSystemFontOfSize:NSFont.systemFontSize weight:NSFontWeightRegular];
        _value.alignment = NSTextAlignmentRight;
        [_value setContentHuggingPriority:NSLayoutPriorityFittingSizeCompression
                           forOrientation:NSLayoutConstraintOrientationHorizontal];

        _stepper = [[NSStepper alloc] initWithFrame:NSZeroRect];
        _stepper.target = self;
        _stepper.action = @selector(adjust:);
        _stepper.accessibilityLabel = label;
        _stepper.minValue = formatter.minimum.doubleValue;
        _stepper.maxValue = formatter.maximum.doubleValue;
        _stepper.increment = increment;
        _stepper.valueWraps = NO;
        _stepper.continuous = YES;

        NSImage *resetImage = nil;
        if (@available(macOS 11.0, *)) {
            resetImage = [NSImage imageWithSystemSymbolName:@"arrow.counterclockwise" accessibilityDescription:nil];
        }
        resetImage = resetImage ?: [NSImage imageNamed:NSImageNameRefreshTemplate];
        _reset = [NSButton buttonWithImage:resetImage target:self action:@selector(reset:)];
        _reset.toolTip = resetLabel;
        _reset.accessibilityLabel = resetLabel;

        self.orientation = NSUserInterfaceLayoutOrientationHorizontal;
        self.alignment = NSLayoutAttributeCenterY;
        self.spacing = VLCUIUnits.smallSpacing;
        self.distribution = NSStackViewDistributionFill;
        NSArray<NSView *> * const views = @[
            _value,
            [NSTextField labelWithString:unit],
            _stepper,
            _reset,
        ];
        for (NSView *view in views) {
            [self addArrangedSubview:view];
        }
    }
    return self;
}

- (void)updateValue:(double)value enabled:(BOOL)enabled preservingEdit:(BOOL)preservingEdit
{
    _value.enabled = enabled;
    if (!preservingEdit || _value.currentEditor == nil) {
        _value.doubleValue = value;
    }
    _stepper.doubleValue = value;
    _stepper.enabled = enabled;
    _reset.enabled = enabled && value != 0.;
}

- (void)adjust:(NSControl *)sender
{
    if (!sender.enabled || sender.objectValue == nil) {
        _value.doubleValue = _stepper.doubleValue;
        return;
    }
    _change(sender.doubleValue);
}

- (void)reset:(NSButton *)sender
{
    _change(0.);
}

@end

@interface VLCPlaybackSettingsPopoverController ()
{
    enum es_format_category_e _delayCategory;
    VLCPlaybackAdjustmentControl *_delayControl;
}

@property (nonatomic, readonly) VLCPlayerController *playerController;
@property (nonatomic, weak) NSPopover *popover;
@property (nonatomic, weak) NSView *anchor;

@end

@implementation VLCPlaybackSettingsPopoverController

- (instancetype)initWithPlayerController:(VLCPlayerController *)playerController
{
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        const BOOL audio = [self isKindOfClass:VLCAudioPopoverController.class];
        _playerController = playerController;
        _delayCategory = audio ? AUDIO_ES : SPU_ES;
        NSNotificationCenter * const center = NSNotificationCenter.defaultCenter;
        NSArray<NSNotificationName> * const notifications = @[
            VLCPlayerTrackListChanged,
            VLCPlayerTrackSelectionChanged,
            VLCPlayerStateChanged,
            VLCPlayerCurrentMediaItemChanged,
            audio ? VLCPlayerAudioOutputDeviceChanged : VLCPlayerListOfVideoOutputThreadsChanged,
        ];
        for (NSNotificationName name in notifications) {
            [center addObserver:self
                       selector:@selector(playbackChanged:)
                           name:name
                         object:playerController];
        }
        [center addObserver:self
                   selector:@selector(delayChanged:)
                       name:audio ? VLCPlayerAudioDelayChanged : VLCPlayerSubtitlesDelayChanged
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

- (NSView *)delayControlWithLabel:(NSString *)label resetLabel:(NSString *)resetLabel
{
    const double limit = MS_FROM_VLC_TICK(INT64_MAX) - 1;
    __weak VLCPlaybackSettingsPopoverController *weakSelf = self;
    _delayControl = [[VLCPlaybackAdjustmentControl alloc] initWithLabel:label
                                                                   unit:_NS("ms")
                                                             resetLabel:resetLabel
                                                              formatter:AdjustmentFormatter(-limit, limit, PlaybackDelayFractionDigits)
                                                              increment:PlaybackDelayStepMilliseconds
                                                                 change:^(double value) {
        [weakSelf applyDelay:llround(VLC_TICK_FROM_MS(value))];
    }];
    return _delayControl;
}

- (void)applyDelay:(vlc_tick_t)delay
{
    if (_delayCategory == AUDIO_ES) {
        if (delay != _playerController.audioDelay) {
            _playerController.audioDelay = delay;
        }
    } else if (delay != _playerController.subtitlesDelay) {
        _playerController.subtitlesDelay = delay;
    }
}

- (void)setUpRows:(NSArray<NSArray<NSView *> *> *)rows footerButton:(NSButton *)footerButton
{
    NSGridView * const grid = [NSGridView gridViewWithViews:rows];
    [grid columnAtIndex:0].xPlacement = NSGridCellPlacementTrailing;
    [grid columnAtIndex:1].xPlacement = NSGridCellPlacementFill;
    [grid columnAtIndex:1].width = VLCUIUnits.playbackSettingsPopoverControlColumnWidth;

    NSView *content = grid;
    if (footerButton != nil) {
        NSView * const footer = [[NSView alloc] initWithFrame:NSZeroRect];
        footerButton.translatesAutoresizingMaskIntoConstraints = NO;
        [footer addSubview:footerButton];

        NSBox * const separator = [[NSBox alloc] initWithFrame:NSZeroRect];
        separator.boxType = NSBoxSeparator;
        NSStackView * const stack = [NSStackView stackViewWithViews:@[
            grid,
            separator,
            footer,
        ]];
        stack.orientation = NSUserInterfaceLayoutOrientationVertical;
        stack.spacing = VLCUIUnits.mediumSpacing;

        [NSLayoutConstraint activateConstraints:@[
            [separator.widthAnchor constraintEqualToAnchor:grid.widthAnchor],
            [footer.widthAnchor constraintEqualToAnchor:grid.widthAnchor],
            [footerButton.trailingAnchor constraintEqualToAnchor:footer.trailingAnchor],
            [footerButton.topAnchor constraintEqualToAnchor:footer.topAnchor],
            [footerButton.bottomAnchor constraintEqualToAnchor:footer.bottomAnchor],
        ]];
        content = stack;
    }
    self.view = [[NSView alloc] initWithFrame:NSZeroRect];
    content.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:content];

    const CGFloat inset = VLCUIUnits.largeSpacing;
    [NSLayoutConstraint activateConstraints:@[
        [content.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:inset],
        [content.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-inset],
        [content.topAnchor constraintEqualToAnchor:self.view.topAnchor constant:inset],
        [content.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor constant:-inset],
    ]];
}

- (void)showPopover:(NSPopover *)popover relativeToView:(NSView *)anchor
{
    NSView * const contentView = self.view;
    self.popover = popover;
    self.anchor = anchor;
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

- (void)refresh
{
    [self delayChanged:nil];
}

- (void)delayChanged:(NSNotification *)notification
{
    const BOOL audio = _delayCategory == AUDIO_ES;
    const vlc_tick_t delay = audio ? _playerController.audioDelay : _playerController.subtitlesDelay;
    const BOOL enabled = _playerController.currentMedia != nil && (audio || _playerController.activeVideoPlayback);
    [_delayControl updateValue:(double)delay / VLC_TICK_FROM_MS(1)
                       enabled:enabled
                preservingEdit:notification == nil];
}

@end

@implementation VLCAudioPopoverController
{
    NSPopUpButton *_trackPopup;
    NSPopUpButton *_outputPopup;
    NSPopUpButton *_stereoPopup;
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
    NSView * const delayControl = [self delayControlWithLabel:delayLabel.stringValue resetLabel:_NS("Reset Audio Delay")];

    NSArray<NSArray<NSView *> *> * const rows = @[
        @[trackLabel, _trackPopup],
        @[outputLabel, _outputPopup],
        @[stereoLabel, _stereoPopup],
        @[delayLabel, delayControl],
    ];
    [self setUpRows:rows footerButton:nil];
}

- (void)refreshTracks
{
    NSArray<VLCTrackMetaData *> * const tracks = self.playerController.audioTracks;
    [_trackPopup removeAllItems];
    _trackPopup.enabled = tracks.count > 0;
    if (!_trackPopup.enabled) {
        [_trackPopup addItemWithTitle:_NS("No audio tracks")];
        return;
    }

    NSMenuItem *selected = nil;
    for (VLCTrackMetaData *track in tracks) {
        NSMenuItem * const item = AddTrackPopUpItem(_trackPopup, track, AUDIO_ES);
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
    [super refresh];
    [self refreshTracks];
    [self refreshOptions:self.playerController.audioOutputDevices popUp:_outputPopup];
    [self refreshOptions:self.playerController.stereoModes popUp:_stereoPopup];
}

- (void)selectTrack:(NSPopUpButton *)sender
{
    VLCTrackMetaData * const track = sender.selectedItem.representedObject;
    if (track != nil) {
        [self.playerController selectTrack:track exclusively:YES];
    } else {
        [self.playerController unselectTracksFromCategory:AUDIO_ES];
    }
}

- (void)selectDevice:(NSPopUpButton *)sender
{
    [self.playerController selectAudioOutputDevice:sender.selectedItem.representedObject];
    [self refresh];
}

- (void)selectStereoMode:(NSPopUpButton *)sender
{
    [self.playerController selectStereoMode:sender.selectedItem.representedObject];
    [self refresh];
}

@end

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
                                                                 formatter:AdjustmentFormatter(-SubtitlePositionLimitPixels, SubtitlePositionLimitPixels, 0)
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

    NSMenuItem * const off = AddPopUpItem(popup, _NS("Off"), nil);
    NSMenuItem *selection = off;
    for (VLCTrackMetaData *track in tracks) {
        if (track == other) {
            continue;
        }
        NSMenuItem * const item = AddTrackPopUpItem(popup, track, SPU_ES);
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

- (vout_thread_t *)subtitleVideoOutput
{
    NSWindow * const window = self.anchor.window;
    if ([window isKindOfClass:VLCVideoWindowCommon.class]) {
        VLCVideoWindowCommon * const videoWindow = (VLCVideoWindowCommon *)window;
        vout_thread_t * const vout = videoWindow.videoViewController.voutView.voutThread;
        if (vout != NULL) {
            return vout;
        }
    }
    return self.playerController.mainVideoOutputThread;
}

- (void)updatePositionPreservingEdit:(BOOL)preservingEdit
{
    vout_thread_t * const vout = [self subtitleVideoOutput];
    const BOOL enabled = vout != NULL && self.playerController.activeVideoPlayback;
    const int64_t position = enabled ? var_GetInteger(vout, "sub-margin") : 0;
    [_positionControl updateValue:position enabled:enabled preservingEdit:preservingEdit];
    if (vout != NULL) {
        vout_Release(vout);
    }
}

- (void)setPosition:(long)position
{
    vout_thread_t * const vout = [self subtitleVideoOutput];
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
