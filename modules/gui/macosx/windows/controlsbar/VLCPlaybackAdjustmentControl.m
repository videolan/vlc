/*****************************************************************************
 * VLCPlaybackAdjustmentControl.m: MacOS X interface module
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

#import "VLCPlaybackAdjustmentControl.h"

#import "views/VLCUIUnits.h"

static NSNumberFormatter *AdjustmentFormatter(double limit, NSUInteger fractionDigits)
{
    NSNumberFormatter * const formatter = [[NSNumberFormatter alloc] init];
    formatter.numberStyle = NSNumberFormatterDecimalStyle;
    formatter.usesGroupingSeparator = NO;
    formatter.allowsFloats = fractionDigits > 0;
    formatter.maximumFractionDigits = fractionDigits;
    formatter.minimum = @(-limit);
    formatter.maximum = @(limit);
    return formatter;
}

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
                        limit:(double)limit
               fractionDigits:(NSUInteger)fractionDigits
                    increment:(double)increment
                       change:(void (^)(double value))change
{
    self = [super initWithFrame:NSZeroRect];
    if (self) {
        _change = [change copy];

        _value = [NSTextField textFieldWithString:@""];
        _value.formatter = AdjustmentFormatter(limit, fractionDigits);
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
        _stepper.minValue = -limit;
        _stepper.maxValue = limit;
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
