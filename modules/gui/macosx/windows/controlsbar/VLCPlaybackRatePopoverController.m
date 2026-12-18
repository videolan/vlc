/*****************************************************************************
 * VLCPlaybackRatePopoverController.m: MacOS X interface module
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

#import "VLCPlaybackRatePopoverController.h"

#import "extensions/NSString+Helpers.h"
#import "playqueue/VLCPlayerController.h"
#import "views/VLCUIUnits.h"

static const double PlaybackRateStepsPerOctave = 17.;
static const double PlaybackRateSliderOctaveLimit = 2.;

@implementation VLCPlaybackRatePopoverController
{
    NSTextField *_rateValue;
    NSSlider *_rateSlider;
    NSSegmentedControl *_ratePresets;
    NSArray<NSNumber *> *_presetRates;
}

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
