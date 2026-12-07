/*****************************************************************************
 * VLCAboutWindowController.m
 *****************************************************************************
 * Copyright (C) 2001-2014 VLC authors and VideoLAN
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

/*****************************************************************************
 * Preamble
 *****************************************************************************/

#import "VLCAboutWindowController.h"

#import <vlc_intf_strings.h>
#import <vlc_about.h>

#import "extensions/NSString+Helpers.h"
#import "main/CompatibilityFixes.h"
#import "main/VLCMain.h"
#import "main/VLCApplication.h"

#import "views/VLCScrollingClipView.h"

#ifdef __x86_64__
#define PLATFORM "Intel 64bit"
#else
#define PLATFORM "Apple Silicon"
#endif

typedef NS_ENUM(NSUInteger, VLCAboutPage) {
    VLCAboutPageOverview,
    VLCAboutPageAuthors,
    VLCAboutPageCredits,
    VLCAboutPageLicense,
};

@interface VLCAboutWindowController ()
{
    NSString *_authorsString;
}
@end

@implementation VLCAboutWindowController

- (id)init
{
    self = [super initWithWindowNibName:@"About"];
    if (self) {
        [self setWindowFrameAutosaveName:@"about"];
    }
    return self;
}

- (void)dealloc
{
    [NSNotificationCenter.defaultCenter removeObserver: self];
}

/*****************************************************************************
* VLC About Window
*****************************************************************************/

- (void)showAbout
{
    [self window];
    [self displayPage:VLCAboutPageOverview];
    [self showWindow:nil];
}

- (void)windowDidLoad
{
    [[self window] setCollectionBehavior: NSWindowCollectionBehaviorFullScreenAuxiliary];

    NSString *copyrightText = [[[NSBundle mainBundle] infoDictionary] objectForKey:@"NSHumanReadableCopyright"];
    [self.copyrightTextField setStringValue: copyrightText];

    /* l10n */
    [[self window] setTitle: _NS("About VLC media player")];
    NSDictionary *stringAttributes = [NSDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithInt:NSUnderlineStyleSingle], NSUnderlineStyleAttributeName, [NSColor secondaryLabelColor], NSForegroundColorAttributeName, [NSFont systemFontOfSize:13], NSFontAttributeName, nil];
    NSAttributedString *attrStr;
    attrStr = [[NSAttributedString alloc] initWithString:_NS("Credits") attributes:stringAttributes];
    [self.creditsButton setAttributedTitle:attrStr];
    attrStr = [[NSAttributedString alloc] initWithString:_NS("License") attributes:stringAttributes];
    [self.licenseButton setAttributedTitle:attrStr];
    attrStr = [[NSAttributedString alloc] initWithString:_NS("Authors") attributes:stringAttributes];
    [self.authorsButton setAttributedTitle:attrStr];
    [self.trademarksTextField setStringValue:_NS("VLC media player and VideoLAN are trademarks of the VideoLAN Association.")];

    /* setup the creator / revision field */
    NSString *compiler;
#ifdef __clang__
    compiler = [NSString stringWithFormat:@"clang %s", __clang_version__];
#else
    compiler = [NSString stringWithFormat:@"llvm-gcc %s", __VERSION__];
#endif
    [self.revisionTextField setStringValue: [NSString stringWithFormat:@"Compiled by %s with %@ (%s %s)", VLC_CompileBy(), compiler, __DATE__, __TIME__]];

    /* Setup the nameversion field */
    [self.nameVersionTextField setStringValue: [NSString stringWithFormat:@"Version %s (%s)", VERSION_MESSAGE, PLATFORM]];

    NSMutableArray *tmpArray = [NSMutableArray arrayWithArray: [toNSStr(psz_authors) componentsSeparatedByString:@"\n\n"]];
    NSUInteger count = [tmpArray count];
    for (NSUInteger i = 0; i < count; i++) {
        [tmpArray replaceObjectAtIndex:i withObject:[[tmpArray objectAtIndex:i]stringByReplacingOccurrencesOfString:@"\n" withString:@", "]];
        [tmpArray replaceObjectAtIndex:i withObject:[[tmpArray objectAtIndex:i]stringByReplacingOccurrencesOfString:@", -" withString:@"\n-" options:0 range:NSRangeFromString(@"0 30")]];
        [tmpArray replaceObjectAtIndex:i withObject:[[tmpArray objectAtIndex:i]stringByReplacingOccurrencesOfString:@"-, " withString:@"-\n" options:0 range:NSRangeFromString(@"0 30")]];
        [tmpArray replaceObjectAtIndex:i withObject:[[tmpArray objectAtIndex:i]stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@","]]];
    }
    _authorsString = [tmpArray componentsJoinedByString:@"\n\n"];

    /* setup join us! */
    NSString *joinus = toNSStr(_(""
                                 "<p>VLC media player is a free and open source media player, encoder, and "
                                 "streamer made by the volunteers of the <a href=\"https://www.videolan.org/"
                                 "\"><span style=\" text-decoration: underline; color:#0057ae;\">VideoLAN</"
                                 "span></a> community.</p><p>VLC uses its internal codecs, works on "
                                 "essentially every popular platform, and can read almost all files, CDs, "
                                 "DVDs, network streams, capture cards and other media formats!</p><p><a href="
                                 "\"https://www.videolan.org/contribute/\"><span style=\" text-decoration: "
                                 "underline; color:#0057ae;\">Help and join us!</span></a>"));

    NSString *joinUsWithStyle = [NSString stringWithFormat:@"<div style=\"text-align:left;font-family: -apple-system, Helvetica Neue;\">%@</div>", joinus];
    NSMutableAttributedString *joinus_readytorender = [[NSMutableAttributedString alloc] initWithHTML:[joinUsWithStyle dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:YES]
                                                                                              options:@{NSCharacterEncodingDocumentOption : [NSNumber numberWithInt:NSUTF8StringEncoding]}
                                                                                   documentAttributes:NULL];
    [joinus_readytorender setAttributes:@{NSForegroundColorAttributeName : [NSColor secondaryLabelColor],
                                          NSFontAttributeName : [NSFont systemFontOfSize:12.]}
                                  range:NSMakeRange(0, joinus_readytorender.length)];
    [self.joinUsTextField setAllowsEditingTextAttributes: YES];
    [self.joinUsTextField setSelectable: YES];
    [self.joinUsTextField setAttributedStringValue:joinus_readytorender];

    [self.creditsTextView setString: @""];

    /* Setup the window */
    [self.creditsTextView setDrawsBackground: NO];
    [self.creditsScrollView setDrawsBackground: NO];
    [[self window] setExcludedFromWindowsMenu:YES];
    [[self window] setMenu:nil];

    [self.iconImageView setImage:[VLCApplication.sharedApplication vlcAppIconImage]];
}

- (VLCScrollingClipView *)creditsClipView
{
    return (VLCScrollingClipView *)[self.creditsScrollView contentView];
}

- (void)updateAutoScrollingForKeyWindow:(BOOL)isKeyWindow
{
    if (isKeyWindow && ![self.creditsScrollView isHidden])
        [self.creditsClipView startScrolling];
    else
        [self.creditsClipView stopScrolling];
}

- (void)displayPage:(VLCAboutPage)page
{
    BOOL showsDetails = page != VLCAboutPageOverview;
    [self.creditsScrollView setHidden:!showsDetails];
    [self.joinUsTextField setHidden:showsDetails];
    [self.copyrightTextField setHidden:showsDetails];
    [self.revisionTextField setHidden:showsDetails];
    [self.nameVersionTextField setHidden:showsDetails];

    NSString *stringToDisplay = nil;
    switch (page) {
        case VLCAboutPageOverview:
            break;
        case VLCAboutPageAuthors:
            stringToDisplay = _authorsString;
            break;
        case VLCAboutPageCredits:
            stringToDisplay = [toNSStr(psz_thanks) stringByReplacingOccurrencesOfString:@"\n"
                                                                             withString:@" "
                                                                                options:0
                                                                                  range:NSRangeFromString(@"680 2")];
            break;
        case VLCAboutPageLicense:
            stringToDisplay = toNSStr(psz_license);
            break;
    }

    if (stringToDisplay) {
        NSDictionary *attributes = @{
            NSForegroundColorAttributeName: NSColor.secondaryLabelColor,
            NSFontAttributeName: [NSFont systemFontOfSize:12.0],
        };
        NSAttributedString *attributedString = [[NSAttributedString alloc] initWithString:stringToDisplay
                                                                               attributes:attributes];
        [[self.creditsTextView textStorage] setAttributedString:attributedString];
    }

    [self.creditsClipView resetScrolling];
    [self updateAutoScrollingForKeyWindow:self.window.isKeyWindow];
}

- (void)windowDidBecomeKey:(NSNotification *)notification
{
    [self updateAutoScrollingForKeyWindow:YES];
}

- (void)windowDidResignKey:(NSNotification *)notification
{
    [self updateAutoScrollingForKeyWindow:NO];
}

// MARK: - Action Handlers
- (IBAction)showAuthors:(NSButton *)sender
{
    [self displayPage:VLCAboutPageAuthors];
}

- (IBAction)showCredits:(NSButton *)sender
{
    [self displayPage:VLCAboutPageCredits];
}

- (IBAction)showLicense:(NSButton *)sender
{
    [self displayPage:VLCAboutPageLicense];
}

/*****************************************************************************
* VLC GPL Window, called from the help menu
*****************************************************************************/

- (void)showGPL
{
    [self window];
    [self displayPage:VLCAboutPageLicense];
    [self showWindow:nil];
}

@end
