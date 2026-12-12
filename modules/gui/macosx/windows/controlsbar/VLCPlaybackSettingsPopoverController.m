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
#import "panels/VLCBookmarksWindowController.h"
#import "panels/bookmarks/VLCBookmark.h"
#import "panels/bookmarks/VLCBookmarksTableViewDataSource.h"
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
        const enum es_format_category_e delayCategory = self.delayCategory;
        const BOOL audio = delayCategory == AUDIO_ES;
        _playerController = playerController;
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
        if (delayCategory != UNKNOWN_ES) {
            [center addObserver:self
                       selector:@selector(delayChanged:)
                           name:audio ? VLCPlayerAudioDelayChanged : VLCPlayerSubtitlesDelayChanged
                         object:playerController];
        }
    }
    return self;
}

- (enum es_format_category_e)delayCategory
{
    return UNKNOWN_ES;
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
    if (self.delayCategory == AUDIO_ES) {
        if (delay != _playerController.audioDelay) {
            _playerController.audioDelay = delay;
        }
    } else if (delay != _playerController.subtitlesDelay) {
        _playerController.subtitlesDelay = delay;
    }
}

- (NSGridView *)setUpRows:(NSArray<NSArray<NSView *> *> *)rows footerButton:(NSButton *)footerButton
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
    return grid;
}

- (void)prepareForPopover:(NSPopover *)popover relativeToView:(NSView *)anchor
{
    self.popover = popover;
    self.anchor = anchor;
    [self refresh];
}

- (void)showPopover:(NSPopover *)popover relativeToView:(NSView *)anchor
{
    NSView * const contentView = self.view;
    [self prepareForPopover:popover relativeToView:anchor];
    popover.contentSize = contentView.fittingSize;
    const NSRectEdge edge = anchor.isFlipped ? NSMinYEdge : NSMaxYEdge;
    [popover showRelativeToRect:anchor.bounds
                         ofView:anchor
                  preferredEdge:edge];
}

- (void)playbackChanged:(NSNotification *)notification
{
    if (self.isPopoverVisible) {
        [self refresh];
    }
}

- (BOOL)isPopoverVisible
{
    return self.popover.shown && self.popover.contentViewController == self;
}

- (vout_thread_t *)videoOutput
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

- (void)refresh
{
    [self delayChanged:nil];
}

- (void)delayChanged:(NSNotification *)notification
{
    if (_delayControl == nil) {
        return;
    }
    const BOOL audio = self.delayCategory == AUDIO_ES;
    const vlc_tick_t delay = audio ? _playerController.audioDelay : _playerController.subtitlesDelay;
    const BOOL enabled = _playerController.currentMedia != nil && (audio || _playerController.activeVideoPlayback);
    [_delayControl updateValue:(double)delay / VLC_TICK_FROM_MS(1)
                       enabled:enabled
                preservingEdit:notification == nil];
}

@end

@implementation VLCPlaybackRatePopoverController
{
    NSTextField *_rateValue;
    NSSlider *_rateSlider;
    NSSegmentedControl *_ratePresets;
    NSArray<NSNumber *> *_presetRates;
}

static const double PlaybackRateStepsPerOctave = 17.;
static const double PlaybackRateSliderOctaveLimit = 2.;

+ (NSString *)displayStringForRate:(float)rate
{
    const double hundredthsPerUnit = 100.;
    return [NSString localizedStringWithFormat:@"%g×", round(rate * hundredthsPerUnit) / hundredthsPerUnit];
}

- (instancetype)initWithPlayerController:(VLCPlayerController *)playerController
{
    self = [super initWithPlayerController:playerController];
    if (self) {
        NSNotificationCenter * const center = NSNotificationCenter.defaultCenter;
        [center addObserver:self
                   selector:@selector(playbackChanged:)
                       name:VLCPlayerRateChanged
                     object:playerController];
        [center addObserver:self
                   selector:@selector(playbackChanged:)
                       name:VLCPlayerCapabilitiesChanged
                     object:playerController];
    }
    return self;
}

- (void)loadView
{
    NSTextField * const title = [NSTextField labelWithString:_NS("Playback Speed")];
    title.textColor = NSColor.secondaryLabelColor;
    _rateValue = [NSTextField labelWithString:@""];
    _rateValue.font = [NSFont monospacedDigitSystemFontOfSize:NSFont.systemFontSize weight:NSFontWeightMedium];

    NSView * const spacer = [[NSView alloc] initWithFrame:NSZeroRect];
    NSStackView * const header = [NSStackView stackViewWithViews:@[
        title,
        spacer,
        _rateValue,
    ]];
    header.alignment = NSLayoutAttributeCenterY;
    header.spacing = VLCUIUnits.mediumSpacing;

    _rateSlider = [NSSlider sliderWithValue:0.
                                   minValue:-PlaybackRateSliderOctaveLimit * PlaybackRateStepsPerOctave
                                   maxValue:PlaybackRateSliderOctaveLimit * PlaybackRateStepsPerOctave
                                     target:self
                                     action:@selector(changeRate:)];
    _rateSlider.cell.accessibilityLabel = title.stringValue;

    _presetRates = @[@0.5f, @1.f, @1.25f, @1.5f, @2.f];
    NSMutableArray<NSString *> * const labels = [NSMutableArray arrayWithCapacity:_presetRates.count];
    for (NSNumber *rate in _presetRates) {
        [labels addObject:[VLCPlaybackRatePopoverController displayStringForRate:rate.floatValue]];
    }
    _ratePresets = [NSSegmentedControl segmentedControlWithLabels:labels
                                                     trackingMode:NSSegmentSwitchTrackingSelectOne
                                                           target:self
                                                           action:@selector(selectPreset:)];
    _ratePresets.segmentDistribution = NSSegmentDistributionFillEqually;

    NSStackView * const stack = [NSStackView stackViewWithViews:@[
        header,
        _rateSlider,
        _ratePresets,
    ]];
    stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    stack.alignment = NSLayoutAttributeLeading;
    stack.spacing = VLCUIUnits.mediumSpacing;

    self.view = [[NSView alloc] initWithFrame:NSZeroRect];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:stack];

    const CGFloat inset = VLCUIUnits.largeSpacing;
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:inset],
        [stack.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-inset],
        [stack.topAnchor constraintEqualToAnchor:self.view.topAnchor constant:inset],
        [stack.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor constant:-inset],
        [stack.widthAnchor constraintGreaterThanOrEqualToConstant:VLCUIUnits.playbackSettingsPopoverMinimumContentWidth],
        [header.widthAnchor constraintEqualToAnchor:stack.widthAnchor],
        [_rateSlider.widthAnchor constraintEqualToAnchor:stack.widthAnchor],
        [_ratePresets.widthAnchor constraintEqualToAnchor:stack.widthAnchor],
    ]];
}

- (void)refresh
{
    const float rate = self.playerController.playbackRate;
    const BOOL enabled = self.playerController.rateChangable;
    _rateValue.stringValue = [VLCPlaybackRatePopoverController displayStringForRate:rate];
    _rateSlider.doubleValue = rate > 0. && isfinite(rate) ? log2(rate) * PlaybackRateStepsPerOctave : 0.;
    _rateSlider.cell.accessibilityValueDescription = _rateValue.stringValue;
    _rateSlider.enabled = enabled;
    _ratePresets.enabled = enabled;

    const NSUInteger selectedPreset = [_presetRates indexOfObject:@(rate)];
    _ratePresets.selectedSegment = selectedPreset == NSNotFound ? -1 : (NSInteger)selectedPreset;
}

- (void)changeRate:(NSSlider *)sender
{
    self.playerController.playbackRate = exp2(lround(sender.doubleValue) / PlaybackRateStepsPerOctave);
}

- (void)selectPreset:(NSSegmentedControl *)sender
{
    const NSInteger segment = sender.selectedSegment;
    if (segment >= 0) {
        self.playerController.playbackRate = _presetRates[segment].floatValue;
    }
}

@end

@implementation VLCAudioPopoverController
{
    NSPopUpButton *_trackPopup;
    NSPopUpButton *_outputPopup;
    NSPopUpButton *_stereoPopup;
}

- (enum es_format_category_e)delayCategory
{
    return AUDIO_ES;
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

    NSMenuItem * const off = AddPopUpItem(_trackPopup, _NS("Off"), nil);
    NSMenuItem *selected = off;
    for (VLCTrackMetaData *track in tracks) {
        NSMenuItem * const item = AddTrackPopUpItem(_trackPopup, track, VIDEO_ES);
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
        NSMenuItem * const item = AddPopUpItem(popup, option.title, option);
        item.enabled = option.enabled;
        if (option.state == NSControlStateValueOn) {
            selected = item;
        }
    }
    if (custom && popup.enabled) {
        [popup.menu addItem:NSMenuItem.separatorItem];
        AddPopUpItem(popup, _NS("Custom…"), nil);
    }
    if (selected == nil) {
        selected = AddPopUpItem(popup, currentTitle ?: _NS("Unavailable"), nil);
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

@interface VLCBookmarksPopoverTableView : NSTableView
@end

@implementation VLCBookmarksPopoverTableView

- (void)keyDown:(NSEvent *)event
{
    NSString * const key = event.charactersIgnoringModifiers;
    const unichar character = key.length == 1 ? [key characterAtIndex:0] : 0;
    const BOOL activate = character == NSCarriageReturnCharacter || character == NSEnterCharacter;
    if (activate && self.selectedRow >= 0) {
        [self sendAction:self.action to:self.target];
        return;
    }
    [super keyDown:event];
}

@end

@implementation VLCBookmarksPopoverController
{
    VLCBookmarksTableViewDataSource *_dataSource;
    NSTableView *_table;
    NSScrollView *_scrollView;
    NSLayoutConstraint *_scrollHeight;
    NSTextField *_emptyLabel;
    NSButton *_add;
}

- (instancetype)initWithPlayerController:(VLCPlayerController *)playerController
{
    self = [super initWithPlayerController:playerController];
    if (self) {
        _dataSource = VLCMain.sharedInstance.bookmarks.bookmarksDataSource;
        NSNotificationCenter * const center = NSNotificationCenter.defaultCenter;
        if (_dataSource != nil) {
            [center addObserver:self
                       selector:@selector(playbackChanged:)
                           name:VLCBookmarksDidChangeNotification
                         object:_dataSource];
        }
        [center addObserver:self
                   selector:@selector(playbackChanged:)
                       name:VLCPlayerCapabilitiesChanged
                     object:playerController];
        [center addObserver:self
                   selector:@selector(updateAddButton:)
                       name:VLCPlayerTimeAndPositionChanged
                     object:playerController];
    }
    return self;
}

- (void)loadView
{
    _table = [[VLCBookmarksPopoverTableView alloc] initWithFrame:NSZeroRect];
    _table.headerView = nil;
    _table.backgroundColor = NSColor.clearColor;
    _table.autoresizingMask = NSViewWidthSizable;
    _table.columnAutoresizingStyle = NSTableViewFirstColumnOnlyAutoresizingStyle;
    _table.rowHeight = VLCUIUnits.bookmarksPopoverRowHeight;
    _table.accessibilityLabel = _NS("Bookmarks");
    _table.target = self;
    _table.action = @selector(goToBookmark:);

    NSTableColumn * const nameColumn = [[NSTableColumn alloc] initWithIdentifier:VLCBookmarksTableViewNameTableColumnIdentifier];
    nameColumn.title = _NS("Name");
    nameColumn.editable = NO;
    nameColumn.width = VLCUIUnits.bookmarksPopoverNameColumnWidth;
    nameColumn.resizingMask = NSTableColumnAutoresizingMask;
    NSCell * const nameCell = nameColumn.dataCell;
    nameCell.lineBreakMode = NSLineBreakByTruncatingTail;
    [_table addTableColumn:nameColumn];

    NSTableColumn * const timeColumn = [[NSTableColumn alloc] initWithIdentifier:VLCBookmarksTableViewTimeTableColumnIdentifier];
    timeColumn.title = _NS("Time");
    timeColumn.editable = NO;
    timeColumn.width = VLCUIUnits.bookmarksPopoverTimeColumnWidth;
    timeColumn.resizingMask = NSTableColumnNoResizing;
    NSCell * const timeCell = timeColumn.dataCell;
    timeCell.alignment = NSTextAlignmentRight;
    [_table addTableColumn:timeColumn];
    _table.dataSource = _dataSource;

    _scrollView = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    _scrollView.drawsBackground = NO;
    _scrollView.hasVerticalScroller = YES;
    _scrollView.autohidesScrollers = YES;
    _scrollView.documentView = _table;
    _scrollHeight = [_scrollView.heightAnchor constraintEqualToConstant:_table.rowHeight];

    _emptyLabel = [NSTextField labelWithString:@""];
    _emptyLabel.textColor = NSColor.secondaryLabelColor;

    _add = [NSButton buttonWithTitle:_NS("Add Bookmark") target:self action:@selector(addBookmark:)];
    NSButton * const manage = [NSButton buttonWithTitle:_NS("Manage Bookmarks…") target:self action:@selector(manageBookmarks:)];
    manage.enabled = _dataSource != nil;
    NSView * const spacer = [[NSView alloc] initWithFrame:NSZeroRect];
    NSStackView * const footer = [NSStackView stackViewWithViews:@[
        _add,
        spacer,
        manage,
    ]];
    footer.distribution = NSStackViewDistributionFill;
    footer.spacing = VLCUIUnits.mediumSpacing;

    NSBox * const separator = [[NSBox alloc] initWithFrame:NSZeroRect];
    separator.boxType = NSBoxSeparator;
    NSStackView * const stack = [NSStackView stackViewWithViews:@[
        _scrollView,
        _emptyLabel,
        separator,
        footer,
    ]];
    stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    stack.alignment = NSLayoutAttributeLeading;
    stack.spacing = VLCUIUnits.mediumSpacing;

    self.view = [[NSView alloc] initWithFrame:NSZeroRect];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:stack];

    const CGFloat inset = VLCUIUnits.largeSpacing;
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:inset],
        [stack.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-inset],
        [stack.topAnchor constraintEqualToAnchor:self.view.topAnchor constant:inset],
        [stack.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor constant:-inset],
        [stack.widthAnchor constraintGreaterThanOrEqualToConstant:VLCUIUnits.playbackSettingsPopoverMinimumContentWidth],
        [_scrollView.widthAnchor constraintEqualToAnchor:stack.widthAnchor],
        [separator.widthAnchor constraintEqualToAnchor:stack.widthAnchor],
        [footer.widthAnchor constraintEqualToAnchor:stack.widthAnchor],
        _scrollHeight,
    ]];
}

- (void)viewDidLayout
{
    [super viewDidLayout];
    [_table sizeToFit];
}

- (void)updateAddButton:(NSNotification *)notification
{
    if (notification != nil && !self.isPopoverVisible) {
        return;
    }
    const BOOL enabled = _dataSource.canAddBookmark && self.playerController.seekable;
    if (_add.enabled != enabled) {
        _add.enabled = enabled;
    }
}

- (void)refresh
{
    const BOOL hasMedia = _dataSource.libraryItemId > 0;
    const NSUInteger count = _dataSource.bookmarks.count;
    [self updateAddButton:nil];
    _table.enabled = hasMedia && self.playerController.seekable;
    [_table deselectAll:nil];
    [_table reloadData];

    _emptyLabel.stringValue = hasMedia ? _NS("No bookmarks yet") : _NS("Bookmarks are unavailable for this media");
    _emptyLabel.hidden = count > 0;
    _scrollView.hidden = count == 0;
    const CGFloat rowSpacing = _table.rowHeight + _table.intercellSpacing.height;
    const NSUInteger maximumVisibleRows = 12;
    const NSUInteger hiddenRows = count - MIN(count, maximumVisibleRows);
    // The table's fitting height includes AppKit's padding around the rows.
    _scrollHeight.constant = _table.fittingSize.height - hiddenRows * rowSpacing;
    if (self.isPopoverVisible) {
        self.popover.contentSize = self.view.fittingSize;
    }
}

- (void)goToBookmark:(NSTableView *)sender
{
    VLCBookmark * const bookmark = [_dataSource bookmarkForRow:sender.selectedRow];
    if (!self.playerController.seekable ||
        bookmark == nil ||
        bookmark.mediaLibraryItemId != _dataSource.libraryItemId ||
        bookmark.bookmarkTime < 0 ||
        bookmark.bookmarkTime > MS_FROM_VLC_TICK(INT64_MAX)) {
        return;
    }

    [self.playerController setTimeFast:VLC_TICK_FROM_MS(bookmark.bookmarkTime)];
    [self.popover close];
}

- (void)addBookmark:(NSButton *)sender
{
    if (self.playerController.seekable) {
        [_dataSource addBookmark];
    }
}

- (void)manageBookmarks:(NSButton *)sender
{
    [self.popover close];
    [VLCMain.sharedInstance.bookmarks showWindow:sender];
}

@end
