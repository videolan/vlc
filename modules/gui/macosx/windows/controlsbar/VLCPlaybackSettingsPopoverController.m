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

#import "VLCPlaybackAdjustmentControl.h"
#import "extensions/NSString+Helpers.h"
#import "playqueue/VLCPlayerController.h"
#import "views/VLCUIUnits.h"
#import "windows/video/VLCMainVideoViewController.h"
#import "windows/video/VLCVideoWindowCommon.h"

#import <vlc_fourcc.h>

static const double PlaybackDelayStepMilliseconds = 50.;
static const NSUInteger PlaybackDelayFractionDigits = 3;

@implementation VLCPlaybackSettingsPopoverController
{
    VLCPlaybackAdjustmentControl *_delayControl;
}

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

- (NSMenuItem *)addItemToPopUp:(NSPopUpButton *)popup
                         title:(NSString *)title
             representedObject:(id)representedObject
{
    NSMenuItem * const item = [[NSMenuItem alloc] initWithTitle:title action:NULL keyEquivalent:@""];
    item.representedObject = representedObject;
    [popup.menu addItem:item];
    return item;
}

- (NSMenuItem *)addTrack:(VLCTrackMetaData *)track
                category:(enum es_format_category_e)category
                 toPopUp:(NSPopUpButton *)popup
{
    NSMenuItem * const item = [self addItemToPopUp:popup title:track.name representedObject:track];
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

- (NSView *)delayControlWithLabel:(NSString *)label resetLabel:(NSString *)resetLabel
{
    const double limit = MS_FROM_VLC_TICK(INT64_MAX) - 1;
    __weak VLCPlaybackSettingsPopoverController *weakSelf = self;
    _delayControl = [[VLCPlaybackAdjustmentControl alloc] initWithLabel:label
                                                                   unit:_NS("ms")
                                                             resetLabel:resetLabel
                                                                  limit:limit
                                                         fractionDigits:PlaybackDelayFractionDigits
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
    [self installPopoverContent:content];
    return grid;
}

- (void)installPopoverContent:(NSView *)content
{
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

- (void)prepareForPopover:(NSPopover *)popover relativeToView:(NSView *)anchor
{
    _popover = popover;
    _anchor = anchor;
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
