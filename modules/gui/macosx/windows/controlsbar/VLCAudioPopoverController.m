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
        NSMenuItem * const item = [self addTrack:track category:AUDIO_ES toPopUp:_trackPopup];
        if (track.selected) {
            selected = item;
        }
    }
    [_trackPopup.menu addItem:NSMenuItem.separatorItem];
    NSMenuItem * const off = [self addItemToPopUp:_trackPopup title:_NS("Off") representedObject:nil];
    [_trackPopup selectItem:selected ?: off];
}

- (void)refreshOptions:(NSArray<VLCAudioOption *> *)options popUp:(NSPopUpButton *)popup
{
    [popup removeAllItems];
    popup.enabled = options.count > 0;
    NSMenuItem *selected = nil;
    for (VLCAudioOption *option in options) {
        NSMenuItem * const item = [self addItemToPopUp:popup title:option.title representedObject:option];
        if (option.selected) {
            selected = item;
        }
    }
    if (selected == nil) {
        selected = [self addItemToPopUp:popup title:_NS("Unavailable") representedObject:nil];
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
