/*****************************************************************************
 * VLCAboutWindowController.h
 *****************************************************************************
 * Copyright (C) 2001-2013 VLC authors and VideoLAN
 *
 * Authors: Derk-Jan Hartman <thedj@users.sourceforge.net>
 *          Felix Paul Kühne <fkuehne -at- videolan.org>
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

#import <Cocoa/Cocoa.h>

@interface VLCAboutWindowController : NSWindowController<NSWindowDelegate>

@property (readwrite, weak) IBOutlet NSTextField *nameVersionTextField;
@property (readwrite, weak) IBOutlet NSTextField *revisionTextField;
@property (readwrite, weak) IBOutlet NSTextField *copyrightTextField;
@property (readwrite, weak) IBOutlet NSTextView *creditsTextView;
@property (readwrite, weak) IBOutlet NSScrollView *creditsScrollView;
@property (readwrite, weak) IBOutlet NSButton *licenseButton;
@property (readwrite, weak) IBOutlet NSButton *creditsButton;
@property (readwrite, weak) IBOutlet NSButton *authorsButton;
@property (readwrite, weak) IBOutlet NSTextField *nameTextField;
@property (readwrite, weak) IBOutlet NSImageView *iconImageView;
@property (readwrite, weak) IBOutlet NSTextField *joinUsTextField;
@property (readwrite, weak) IBOutlet NSTextField *trademarksTextField;

- (void)showAbout;
- (void)showGPL;
- (IBAction)showAuthors:(NSButton *)sender;
- (IBAction)showCredits:(NSButton *)sender;
- (IBAction)showLicense:(NSButton *)sender;

@end
