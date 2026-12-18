/*****************************************************************************
 * VLCMainVideoViewController.m: MacOS X interface module
 *****************************************************************************
 * Copyright (C) 2024 VLC authors and VideoLAN
 *
 * Authors: Claudio Cambra <developer@claudiocambra.com>
 *          Maxime Chapelet <umxprime at videolabs dot io>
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

#import "VLCMainVideoViewController.h"

#import <vlc_common.h>

#import "extensions/NSAnimationContext+VLCAdditions.h"
#import "extensions/NSView+VLCAdditions.h"
#import "extensions/NSWindow+VLCAdditions.h"

#import "library/VLCInputItem.h"
#import "library/VLCLibraryDataTypes.h"
#import "library/VLCLibraryWindow.h"
#import "library/VLCLibraryWindowSidebarRootViewController.h"
#import "library/VLCLibraryWindowSplitViewController.h"

#import "main/VLCMain.h"

#import "playqueue/VLCPlayerController.h"
#import "playqueue/VLCPlayQueueController.h"

#import "private/PIPSPI.h"

#import "views/VLCBottomBarView.h"
#import "views/VLCPlaybackEndViewController.h"
#import "views/VLCUIUnits.h"
#import "views/VLCVisualEffectView.h"

#import "windows/controlsbar/VLCMainVideoViewControlsBar.h"

#import "windows/video/VLCMainVideoViewAudioMediaDecorativeView.h"
#import "windows/video/VLCMainVideoViewOverlayView.h"
#import "windows/video/VLCVideoOutputProvider.h"
#import "windows/video/VLCVideoWindowCommon.h"

NSString * const VLCUseClassicVideoPlayerLayoutKey = @"VLCUseClassicVideoPlayerLayoutKey";

#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 260000
static CGFloat VLCPlaybackTransportHorizontalPadding(void)
{
    return VLCUIUnits.mediumPlaybackControlButtonSize - VLCUIUnits.smallPlaybackControlButtonSize;
}

API_AVAILABLE(macos(26.0))
static void VLCConfigurePlaybackGlassView(NSGlassEffectView *glass, NSView *content)
{
    glass.translatesAutoresizingMaskIntoConstraints = NO;
    glass.style = NSGlassEffectViewStyleRegular;
    glass.cornerRadius = CGFLOAT_MAX;
    glass.contentView = content;
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 270000
    if (@available(macOS 27.0, *)) {
        glass.effectIsInteractive = YES;
    }
#endif
}
#endif

@interface PIPVoutViewController : NSViewController
@property (nonatomic) NSRect previousBounds;
@property (nonatomic, copy) void (^boundsChangeHandler)(void);
@end

@implementation PIPVoutViewController

- (void)setView:(NSView *)view {
    [super setView:view];
    self.previousBounds = NSZeroRect;
}

- (void)viewDidLoad {
    [super viewDidLoad];
}

- (void)viewWillAppear {
    [super viewWillAppear];

    if (self.view.superview) {
        [self.view applyConstraintsToFillSuperview];
    }
}

- (void)viewDidAppear {
    [super viewDidAppear];
}

- (void)viewDidLayout 
{
    [super viewDidLayout];

    NSRect currentBounds = self.view.bounds;
    if (!NSIsEmptyRect(currentBounds) && !NSEqualRects(currentBounds, _previousBounds)) {
            _previousBounds = currentBounds;

            dispatch_async(dispatch_get_main_queue(), ^{
                if (self.boundsChangeHandler) {
                    self.boundsChangeHandler();
                    self.boundsChangeHandler = nil;
                }
            });
    }
}
@end

@interface VLCMainVideoViewController() <PIPViewControllerDelegate, NSStackViewDelegate>
{
    NSTimer *_hideControlsTimer;
    NSLayoutConstraint *_returnButtonBottomConstraint;
    NSLayoutConstraint *_playQueueButtonBottomConstraint;
    NSLayoutConstraint *_playbackTitleLeftConstraint;
    NSArray<NSLayoutConstraint *> *_playbackTitleButtonConstraints;
    NSLayoutConstraint *_transportGlassWidthConstraint;
    PIPViewController *_pipViewController;
    PIPVoutViewController *_voutViewController;

    BOOL _isFadingIn;
}

@property NSWindow *retainedWindow;
@property (readwrite, weak) IBOutlet NSStackView *transportButtonStack;
@property (readwrite, weak) IBOutlet NSLayoutConstraint *transportHeightConstraint;
@property (readwrite, weak) IBOutlet NSLayoutConstraint *transportPreferredWidthConstraint;
@property (readwrite, weak) IBOutlet NSLayoutConstraint *transportWidthWithEdgeControlsConstraint;
@property (readwrite, weak) IBOutlet NSLayoutConstraint *playButtonWidthConstraint;
@property (readwrite, weak) IBOutlet NSStackView *leadingPlaybackControls;
@property (readwrite, weak) IBOutlet NSView *leadingPlaybackSpacer;
@property (readwrite, weak) IBOutlet NSStackView *trailingPlaybackControls;
@property (readwrite, weak) IBOutlet NSView *trailingPlaybackSpacer;
@property (readwrite, weak) IBOutlet NSStackView *seekControlsStack;
@property (readwrite, weak) IBOutlet NSView *titlesAndChaptersHost;
@property (readwrite, weak) IBOutlet NSView *playbackRateHost;
@property (readonly) BOOL classic;
@property (readwrite) BOOL voutTaken;

@end

@implementation VLCMainVideoViewController

- (instancetype)init
{
    const BOOL classic = [NSUserDefaults.standardUserDefaults boolForKey:VLCUseClassicVideoPlayerLayoutKey];
    NSString * const nibName = classic ? @"VLCClassicMainVideoView" : @"VLCMainVideoView";
    self = [super initWithNibName:nibName bundle:nil];
    if (self) {
        _classic = classic;
        _isFadingIn = NO;
        _voutTaken = NO;

        NSNotificationCenter * const notificationCenter = NSNotificationCenter.defaultCenter;
        [notificationCenter addObserver:self
                               selector:@selector(playerCurrentMediaItemChanged:)
                                   name:VLCPlayerCurrentMediaItemChanged
                                 object:nil];
        [notificationCenter addObserver:self
                               selector:@selector(playerCurrentItemTrackListChanged:)
                                   name:VLCPlayerTrackListChanged
                                 object:nil];
        [notificationCenter addObserver:self
                                   selector:@selector(playerBufferChanged:)
                                   name:VLCPlayerBufferChanged
                                 object:nil];
        [notificationCenter addObserver:self
                               selector:@selector(floatOnTopChanged:)
                                   name:VLCWindowFloatOnTopChangedNotificationName
                                 object:nil];
        [notificationCenter addObserver:self
                               selector:@selector(shouldShowControls:)
                                   name:VLCVideoWindowShouldShowFullscreenController
                                 object:nil];
        [notificationCenter addObserver:self
                               selector:@selector(pictureInPictureChanged:)
                                   name:VLCPlayerPictureInPictureChanged
                                 object:nil];

        Class PIPViewControllerClass = NSClassFromString(@"PIPViewController");
        _pipViewController = [[PIPViewControllerClass alloc] init];
        _pipViewController.delegate = self;
        _pipViewController.userCanResize = true;
    }
    return self;
}

- (void)setupAudioDecorativeView
{
    _audioDecorativeView = [VLCMainVideoViewAudioMediaDecorativeView fromNibWithOwner:self];
    _audioDecorativeView.translatesAutoresizingMaskIntoConstraints = NO;

    VLCPlayerController * const controller =
        VLCMain.sharedInstance.playQueueController.playerController;
    [self updateDecorativeViewVisibilityOnControllerChange:controller];
}

- (void)viewDidLoad
{
    self.loadingIndicator.hidden = YES;
    self.fakeTitleBar.material = NSVisualEffectMaterialTitlebar;
    self.fakeTitleBar.cornerRadius = 0;
    if (!self.classic) {
        [self setupPlaybackTitle];
        [self setupSeekControlsPadding];
        [self setupTransportButtonStack];
        if (@available(macOS 26.0, *)) {
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 260000
            [self setupPlaybackControlsGlass];
#endif
        }
        [self setupStandalonePlaybackButtons];
    }

    BOOL floatOnTopActive = NO;
    VLCVideoWindowCommon * const window = (VLCVideoWindowCommon *)self.view.window;
    vout_thread_t * const p_vout = window.videoViewController.voutView.voutThread;
    if (p_vout) {
        floatOnTopActive = var_GetBool(p_vout, "video-on-top");
        vout_Release(p_vout);
    }
    self.floatOnTopIndicatorImageView.hidden = !floatOnTopActive;

    _autohideControls = YES;

    [self setDisplayLibraryControls:NO];
    [self updatePlayQueueToggleState];
    [self updateLibraryControls];

    _returnButtonBottomConstraint = [NSLayoutConstraint constraintWithItem:_returnButton
                                                                 attribute:NSLayoutAttributeBottom
                                                                 relatedBy:NSLayoutRelationEqual
                                                                    toItem:_fakeTitleBar
                                                                 attribute:NSLayoutAttributeBottom
                                                                multiplier:1.
                                                                  constant:0];
    _playQueueButtonBottomConstraint = [NSLayoutConstraint constraintWithItem:_playQueueButton
                                                                    attribute:NSLayoutAttributeBottom
                                                                    relatedBy:NSLayoutRelationEqual
                                                                       toItem:_fakeTitleBar
                                                                    attribute:NSLayoutAttributeBottom
                                                                   multiplier:1.
                                                                     constant:0];

    _returnButtonBottomConstraint.active = NO;
    _playQueueButtonBottomConstraint.active = NO;

    [self setupAudioDecorativeView];
    [self.controlsBar update];
    [self updateFloatOnTopIndicator];
    [self updateLyricsInsets];
    
    // For classic layout, create constraint for video view to fill main view when controls are hidden
    if (self.classic) {
        _videoViewBottomToViewConstraint = [self.voutContainingView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor];
        self.videoViewBottomToViewConstraint.active = NO;

        if (@available(macOS 26.0, *)) {
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 260000
            NSGlassEffectContainerView * const glassEffectView = [[NSGlassEffectContainerView alloc] initWithFrame:self.bottomBarView.frame];
            glassEffectView.translatesAutoresizingMaskIntoConstraints = NO;
            [self.classicViewBottomBarContainerView addSubview:glassEffectView];
            [glassEffectView applyConstraintsToFillSuperview];
            [self.bottomBarView removeFromSuperview];
            glassEffectView.contentView = self.bottomBarView;
#endif
        } else {
            NSVisualEffectView * const controlsBackgroundView = [[NSVisualEffectView alloc] initWithFrame:self.bottomBarView.frame];
            controlsBackgroundView.translatesAutoresizingMaskIntoConstraints = NO;
            controlsBackgroundView.blendingMode = NSVisualEffectBlendingModeWithinWindow;
            controlsBackgroundView.material = NSVisualEffectMaterialTitlebar;
            [self.bottomBarView addSubview:controlsBackgroundView positioned:NSWindowBelow relativeTo:self.bottomBarView.subviews.firstObject];
            [controlsBackgroundView applyConstraintsToFillSuperview];
        }
    }
}

- (void)setupSeekControlsPadding
{
    const CGFloat horizontalPadding = VLCUIUnits.mediumSpacing + VLCUIUnits.smallSpacing;
    const CGFloat verticalPadding = VLCUIUnits.smallSpacing;
    self.seekControlsStack.edgeInsets = NSEdgeInsetsMake(
        verticalPadding,
        horizontalPadding,
        verticalPadding,
        horizontalPadding
    );
}

#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 260000
- (void)setupPlaybackControlsGlass API_AVAILABLE(macos(26.0))
{
    NSButton * const playButton = self.controlsBar.playButton;
    NSArray<NSButton *> * const buttons = @[
        self.controlsBar.backwardButton,
        self.controlsBar.jumpBackwardButton,
        playButton,
        self.controlsBar.jumpForwardButton,
        self.controlsBar.forwardButton,
        self.controlsBar.muteVolumeButton,
        self.controlsBar.audioButton,
        self.controlsBar.lyricsButton,
        self.controlsBar.subtitlesButton,
        self.controlsBar.pipButton,
        self.controlsBar.fullscreenButton,
        self.controlsBar.overflowButton
    ];
    const CGFloat controlSize = VLCUIUnits.smallPlaybackControlButtonSize;
    for (NSButton * const button in buttons) {
        button.bezelStyle = NSBezelStyleRoundRect;
        button.borderShape = NSControlBorderShapeCircle;
        button.bordered = YES;
        button.showsBorderOnlyWhileMouseInside = YES;
        button.imageScaling = NSImageScaleProportionallyDown;
        if (button != playButton) {
            [NSLayoutConstraint activateConstraints:@[
                [button.widthAnchor constraintEqualToConstant:controlSize],
                [button.heightAnchor constraintEqualToConstant:controlSize]
            ]];
        }
    }

    NSStackView * const playbackButtons = self.transportButtonStack;
    const CGFloat playButtonSize = VLCUIUnits.mediumPlaybackControlButtonSize;
    self.playButtonWidthConstraint.constant = playButtonSize;
    self.transportHeightConstraint.constant = playButtonSize;
    self.transportPreferredWidthConstraint.constant = playButtonSize
        + (playbackButtons.views.count - 1) * (controlSize + playbackButtons.spacing)
        + VLCPlaybackTransportHorizontalPadding();
    const CGFloat minimumSideWidth = controlSize + 2 * VLCUIUnits.smallSpacing;
    self.transportWidthWithEdgeControlsConstraint.constant = -2 * minimumSideWidth;

    [playButton.widthAnchor constraintGreaterThanOrEqualToConstant:controlSize].active = YES;

    [self setupGlassForControlsStack:self.leadingPlaybackControls
                              spacer:self.leadingPlaybackSpacer
                       onLeadingEdge:YES];
    [self setupGlassForControlsStack:self.trailingPlaybackControls
                              spacer:self.trailingPlaybackSpacer
                       onLeadingEdge:NO];
    [self setupTransportControlsGlass];
    [self setupGlassForControlView:self.seekControlsStack];

    NSButton * const titlesAndChaptersButton = self.controlsBar.titlesAndChaptersButton;
    titlesAndChaptersButton.bezelStyle = NSBezelStyleGlass;
    titlesAndChaptersButton.borderShape = NSControlBorderShapeCircle;
    titlesAndChaptersButton.bordered = YES;
    titlesAndChaptersButton.showsBorderOnlyWhileMouseInside = NO;

    NSButton * const rateButton = self.controlsBar.playbackRateButton;
    rateButton.bezelStyle = NSBezelStyleGlass;
    rateButton.borderShape = NSControlBorderShapeCapsule;
    rateButton.bordered = YES;
    rateButton.showsBorderOnlyWhileMouseInside = NO;
}

- (void)setupGlassForControlsStack:(NSStackView *)stack
                            spacer:(NSView *)spacer
                     onLeadingEdge:(BOOL)leading API_AVAILABLE(macos(26.0))
{
    NSView * const host = stack.superview;
    [stack removeFromSuperview];

    NSView * const content = [[NSView alloc] init];
    content.translatesAutoresizingMaskIntoConstraints = NO;
    NSGlassEffectView * const glass = [[NSGlassEffectView alloc] init];
    VLCConfigurePlaybackGlassView(glass, content);
    [content addSubview:stack];
    [host addSubview:glass];

    NSLayoutXAxisAnchor * const hostEdge = leading ? host.leadingAnchor : host.trailingAnchor;
    NSLayoutXAxisAnchor * const glassEdge = leading ? glass.leadingAnchor : glass.trailingAnchor;
    NSLayoutXAxisAnchor * const stackEdge = leading ? stack.leadingAnchor : stack.trailingAnchor;
    NSLayoutXAxisAnchor * const contentEdge = leading ? content.leadingAnchor : content.trailingAnchor;
    NSLayoutXAxisAnchor * const innerGlassEdge = leading ? glass.trailingAnchor : glass.leadingAnchor;
    NSLayoutXAxisAnchor * const visibleControlsEdge = leading ? spacer.leadingAnchor : spacer.trailingAnchor;
    const CGFloat inset = VLCUIUnits.smallSpacing;
    for (NSView * const view in stack.arrangedSubviews) {
        [stack setCustomSpacing:inset afterView:view];
    }

    // The spacing beside the spacer provides the inner inset. Reserve the outer inset when laying out the stack.
    [NSLayoutConstraint activateConstraints:@[
        [stack.widthAnchor constraintEqualToAnchor:host.widthAnchor constant:-inset],
        [stackEdge constraintEqualToAnchor:contentEdge constant:leading ? inset : -inset],
        [stack.centerYAnchor constraintEqualToAnchor:content.centerYAnchor],
        [glassEdge constraintEqualToAnchor:hostEdge],
        [innerGlassEdge constraintEqualToAnchor:visibleControlsEdge],
        [glass.topAnchor constraintEqualToAnchor:host.topAnchor],
        [glass.bottomAnchor constraintEqualToAnchor:host.bottomAnchor],
        [glass.heightAnchor constraintEqualToConstant:VLCUIUnits.smallPlaybackControlButtonSize + 2 * inset]
    ]];
}

- (void)setupTransportControlsGlass API_AVAILABLE(macos(26.0))
{
    NSStackView * const stack = self.transportButtonStack;
    NSView * const host = stack.superview;
    [stack removeFromSuperview];

    NSView * const content = [[NSView alloc] init];
    content.translatesAutoresizingMaskIntoConstraints = NO;
    NSGlassEffectView * const glass = [[NSGlassEffectView alloc] init];
    VLCConfigurePlaybackGlassView(glass, content);
    [content addSubview:stack];
    [host addSubview:glass];

    _transportGlassWidthConstraint = [glass.widthAnchor constraintEqualToConstant:0];
    _transportGlassWidthConstraint.priority = NSLayoutPriorityDefaultHigh;
    [self updateTransportGlassWidthExcludingViews:@[]];
    const CGFloat horizontalPadding = VLCPlaybackTransportHorizontalPadding();
    NSLayoutConstraint * const paddedWidth = [stack.widthAnchor constraintEqualToAnchor:host.widthAnchor constant:-horizontalPadding];
    paddedWidth.priority = NSLayoutPriorityRequired - 1;

    // Size the stack from the host so it can restore detached buttons as the window grows.
    [NSLayoutConstraint activateConstraints:@[
        paddedWidth,
        [stack.widthAnchor constraintLessThanOrEqualToAnchor:host.widthAnchor],
        [self.controlsBar.playButton.widthAnchor constraintLessThanOrEqualToAnchor:stack.widthAnchor],
        [stack.centerXAnchor constraintEqualToAnchor:content.centerXAnchor],
        [stack.centerYAnchor constraintEqualToAnchor:content.centerYAnchor],
        [glass.centerXAnchor constraintEqualToAnchor:host.centerXAnchor],
        [glass.topAnchor constraintEqualToAnchor:host.topAnchor],
        [glass.bottomAnchor constraintEqualToAnchor:host.bottomAnchor],
        [glass.widthAnchor constraintLessThanOrEqualToAnchor:host.widthAnchor],
        _transportGlassWidthConstraint
    ]];
    stack.delegate = self;
}

- (void)updateTransportGlassWidthExcludingViews:(NSArray<NSView *> *)views
{
    NSStackView * const stack = self.transportButtonStack;
    NSMutableSet<NSView *> * const detached = [NSMutableSet setWithArray:stack.detachedViews];
    [detached addObjectsFromArray:views];
    const NSUInteger visibleCount = MAX((NSInteger)stack.views.count - (NSInteger)detached.count, 1);
    const CGFloat horizontalPadding = visibleCount > 1 ? VLCPlaybackTransportHorizontalPadding() : 0;
    _transportGlassWidthConstraint.constant = VLCUIUnits.mediumPlaybackControlButtonSize
        + (visibleCount - 1) * (VLCUIUnits.smallPlaybackControlButtonSize + stack.spacing)
        + horizontalPadding;
}

- (void)stackView:(NSStackView *)stackView willDetachViews:(NSArray<NSView *> *)views
{
    [self updateTransportGlassWidthExcludingViews:views];
}

- (void)stackView:(NSStackView *)stackView didReattachViews:(NSArray<NSView *> *)views
{
    [self updateTransportGlassWidthExcludingViews:@[]];
}

- (void)setupGlassForControlView:(NSView *)controlView API_AVAILABLE(macos(26.0))
{
    NSView * const host = controlView.superview;
    [controlView removeFromSuperview];

    NSGlassEffectView * const glass = [[NSGlassEffectView alloc] init];
    VLCConfigurePlaybackGlassView(glass, controlView);
    [host addSubview:glass];
    [glass applyConstraintsToFillSuperview];
}
#endif

- (void)setupStandalonePlaybackButtons
{
    NSView * const leading = self.leadingPlaybackSpacer;
    NSView * const trailing = self.trailingPlaybackSpacer;
    const CGFloat spacing = VLCUIUnits.smallSpacing;
    [NSLayoutConstraint activateConstraints:@[
        [self.titlesAndChaptersHost.leadingAnchor constraintEqualToAnchor:leading.leadingAnchor constant:spacing],
        [self.playbackRateHost.trailingAnchor constraintEqualToAnchor:trailing.trailingAnchor constant:-spacing]
    ]];

    for (NSView * const spacer in @[leading, trailing]) {
        spacer.postsFrameChangedNotifications = YES;
        [NSNotificationCenter.defaultCenter addObserver:self
                                               selector:@selector(updateStandalonePlaybackButtonVisibility:)
                                                   name:NSViewFrameDidChangeNotification
                                                 object:spacer];
    }
    [self updateStandalonePlaybackButtonVisibility:nil];
}

- (void)updateStandalonePlaybackButtonVisibility:(NSNotification *)notification
{
    const CGFloat spacing = VLCUIUnits.smallSpacing;
    self.titlesAndChaptersHost.hidden =
        NSWidth(self.leadingPlaybackSpacer.frame) < NSWidth(self.titlesAndChaptersHost.frame) + spacing;
    self.playbackRateHost.hidden =
        NSWidth(self.trailingPlaybackSpacer.frame) < NSWidth(self.playbackRateHost.frame) + spacing;
}

- (void)setupTransportButtonStack
{
    if (@available(macOS 11.0, *)) {
        NSImageSymbolConfiguration * const jumpIconSize =
            [NSImageSymbolConfiguration configurationWithPointSize:VLCUIUnits.mediumIconSize
                                                            weight:NSFontWeightRegular];
        self.controlsBar.jumpBackwardButton.symbolConfiguration = jumpIconSize;
        self.controlsBar.jumpForwardButton.symbolConfiguration = jumpIconSize;
    }

    NSStackView * const stack = self.transportButtonStack;
    NSArray<NSView *> * const buttons = stack.arrangedSubviews;
    // Keep the buttons together when the stack detaches a pair at smaller widths.
    stack.distribution = NSStackViewDistributionGravityAreas;

    for (NSView * const button in buttons) {
        const NSStackViewVisibilityPriority priority = [stack visibilityPriorityForView:button];
        [stack removeView:button];
        [stack addView:button inGravity:NSStackViewGravityCenter];
        [stack setVisibilityPriority:priority forView:button];
    }
}

- (void)setupPlaybackTitle
{
    NSTextField * const title = [NSTextField labelWithString:@""];
    title.translatesAutoresizingMaskIntoConstraints = NO;
    title.font = [NSFont titleBarFontOfSize:0];
    title.alignment = NSTextAlignmentCenter;
    title.maximumNumberOfLines = 1;
    title.lineBreakMode = NSLineBreakByTruncatingTail;
    [title setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow
                                    forOrientation:NSLayoutConstraintOrientationHorizontal];

    NSView * const titleBarContent = self.fakeTitleBar.contentView;
    [titleBarContent addSubview:title];
    self.controlsBar.playingItemDisplayField = title;

    _playbackTitleLeftConstraint = [title.leftAnchor constraintGreaterThanOrEqualToAnchor:titleBarContent.leftAnchor];
    _playbackTitleLeftConstraint.priority = NSLayoutPriorityDefaultHigh;

    [NSLayoutConstraint activateConstraints:@[
        [title.centerXAnchor constraintEqualToAnchor:self.fakeTitleBar.centerXAnchor],
        [title.centerYAnchor constraintEqualToAnchor:self.fakeTitleBar.centerYAnchor],
        [title.widthAnchor constraintGreaterThanOrEqualToConstant:0],
        _playbackTitleLeftConstraint
    ]];

    _playbackTitleButtonConstraints = @[
        [title.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.returnButton.trailingAnchor
                                                         constant:VLCUIUnits.mediumSpacing],
        [title.trailingAnchor constraintLessThanOrEqualToAnchor:self.playQueueButton.leadingAnchor
                                                       constant:-VLCUIUnits.mediumSpacing]
    ];
    for (NSLayoutConstraint * const constraint in _playbackTitleButtonConstraints) {
        constraint.priority = NSLayoutPriorityDefaultHigh;
    }
}

- (void)updateLyricsInsets
{
    const CGFloat topInset = self.fakeTitleBar.frame.size.height + VLCUIUnits.largeSpacing * 3.0;
    const CGFloat bottomInset = self.bottomBarView.frame.size.height + VLCUIUnits.largeSpacing;

    NSScrollView * const scrollView = self.audioDecorativeView.lyricsScrollView;
    scrollView.automaticallyAdjustsContentInsets = NO;
    scrollView.contentInsets = NSEdgeInsetsMake(topInset, 0, bottomInset, 0);
    scrollView.scrollerInsets = NSEdgeInsetsMake(topInset, 0, 0, 0);
}

- (BOOL)isVisualizationActive
{
    BOOL isVisualActive;
    VLCPlayerController * const controller = VLCMain.sharedInstance.playQueueController.playerController;
    audio_output_t * const p_aout = controller.mainAudioOutput;
    if (!p_aout) {
        return NO;
    }
    
    char *psz_visual = var_GetString(p_aout, "visual");
    isVisualActive = psz_visual && psz_visual[0] != '\0';
    
    free(psz_visual);
    aout_Release(p_aout);
    
    return isVisualActive;
}

- (void)updateDecorativeViewVisibilityOnControllerChange:(VLCPlayerController *)controller
{
    const BOOL isAudioOnly = controller.currentMediaIsAudioOnly;
    const BOOL isVisualActive = [self isVisualizationActive];
    const BOOL decorativeViewVisible = isAudioOnly && !isVisualActive;

    // Keep voutView mounted so the macOS vout module always finds an in-window
    // NSView when WindowEnable runs. Otherwise an audio item that later exposes
    // a video track (e.g. m4b chapter slides) races: WindowEnable can land
    // before VLCPlayerTrackListChanged re-attaches voutView, and the vout
    // module then binds its layer to a detached view.
    if (self.voutView.superview != self.voutContainingView) {
        [self.voutContainingView addSubview:self.voutView
                                 positioned:NSWindowBelow
                                 relativeTo:nil];
        [self.voutView applyConstraintsToFillSuperview];
    }

    if (decorativeViewVisible) {
        if (self.audioDecorativeView.superview != self.voutContainingView) {
            [self.voutContainingView addSubview:self.audioDecorativeView];
            [self.audioDecorativeView applyConstraintsToFillSuperview];
        }
    } else {
        [self.audioDecorativeView removeFromSuperview];
    }

    if (decorativeViewVisible) {
        [self setAutohideControls:NO];
        [self applyAudioDecorativeViewForegroundCoverArtViewConstraints];
    } else {
        [self setAutohideControls:!self.classic];
    }
}

- (void)applyAudioDecorativeViewForegroundCoverArtViewConstraints
{
    if (self.classic) {
        return;
    }
    if (![self.view.subviews containsObject:self.voutContainingView] ||
        ![self.voutContainingView.subviews containsObject:self.audioDecorativeView]) {
        return;
    }

    NSView * const foregroundCoverArtView = self.audioDecorativeView.foregroundCoverArtView;
    [NSLayoutConstraint activateConstraints:@[
        [self.bottomBarView.topAnchor constraintGreaterThanOrEqualToAnchor:foregroundCoverArtView.bottomAnchor constant:VLCUIUnits.largeSpacing],
        [self.fakeTitleBar.bottomAnchor constraintLessThanOrEqualToAnchor:foregroundCoverArtView.topAnchor constant:-VLCUIUnits.largeSpacing]
    ]];
}

- (void)playerCurrentMediaItemChanged:(NSNotification *)notification
{
    NSParameterAssert(notification);
    VLCPlayerController * const controller = notification.object;
    NSAssert(controller != nil, 
             @"Player current media item changed notification should have valid player controller");
    [self updateDecorativeViewVisibilityOnControllerChange:controller];

    // New item playing, dismiss playback end view
    [self.playbackEndViewController.countdownTimer invalidate];
    [self.playbackEndViewController.view removeFromSuperview];
}

- (void)playerCurrentItemTrackListChanged:(NSNotification *)notification
{
    NSParameterAssert(notification);
    VLCPlayerController * const controller = notification.object;
    NSAssert(controller != nil, 
             @"Player current item track list changed notification should have valid player controller");
    [self updateDecorativeViewVisibilityOnControllerChange:controller];
}

- (void)playerBufferChanged:(NSNotification *)notification
{
    NSParameterAssert(notification);
    NSParameterAssert(notification.userInfo != nil);

    NSNumber * const bufferFillNumber = notification.userInfo[VLCPlayerBufferFill];
    NSAssert(bufferFillNumber != nil, @"Buffer fill number should not be nil");

    const float bufferFill = bufferFillNumber.floatValue;
    self.loadingIndicator.hidden = bufferFill == 1.0;
    if (self.loadingIndicator.hidden) {
        [self.loadingIndicator stopAnimation:self];
    } else {
        [self.loadingIndicator startAnimation:self];
    }
}

- (void)floatOnTopChanged:(NSNotification *)notification
{
    VLCVideoWindowCommon * const videoWindow = (VLCVideoWindowCommon *)notification.object;
    NSAssert(videoWindow != nil, @"Received video window should not be nil!");
    VLCVideoWindowCommon * const selfVideoWindow = (VLCVideoWindowCommon *)self.view.window;

    if (videoWindow != selfVideoWindow) {
        return;
    }

    [self updateFloatOnTopIndicator];
}

- (void)updateFloatOnTopIndicator
{
    vout_thread_t * const voutThread = self.voutView.voutThread;
    if (voutThread == NULL) {
        return;
    }

    const bool floatOnTopEnabled = var_GetBool(voutThread, "video-on-top");
    self.floatOnTopIndicatorImageView.hidden = !floatOnTopEnabled;
}

- (BOOL)mouseOnControls
{
    const NSPoint mousePos = [self.view.window mouseLocationOutsideOfEventStream];
    const NSPoint bottomBarPoint = [self.bottomBarView convertPoint:mousePos fromView:nil];

    return [self.bottomBarView mouse:bottomBarPoint inRect:self.bottomBarView.bounds]
        || [_returnButton mouse:mousePos inRect:_returnButton.frame]
        || [_playQueueButton mouse:mousePos inRect:_playQueueButton.frame];
}

- (void)stopAutohideTimer
{
    [_hideControlsTimer invalidate];
}

- (void)startAutohideTimer
{
    /* Do nothing if timer is already in place */
    if (_hideControlsTimer.valid) {
        return;
    }

    /* Get timeout and make sure it is not lower than 1 second */
    long long timeToKeepVisibleInSec = MAX(var_CreateGetInteger(getIntf(), "mouse-hide-timeout") / 1000, 1);

    _hideControlsTimer = [NSTimer scheduledTimerWithTimeInterval:timeToKeepVisibleInSec
                                                          target:self
                                                        selector:@selector(shouldHideControls:)
                                                        userInfo:nil
                                                         repeats:NO];
}

- (void)shouldHideControls:(id)sender
{
    if (self.controlsBar.playbackSettingsShown) {
        [self stopAutohideTimer];
        [self startAutohideTimer];
        return;
    }
    [self hideControls];
    [NSCursor setHiddenUntilMouseMoves: YES];
}

- (void)hideControls
{
    if (self.voutTaken) {
        return;
    }

    [self stopAutohideTimer];

    if ([self mouseOnControls]) {
        [self showControls];
        return;
    }

    if (self.classic) {
        self.videoViewBottomConstraint.active = NO;
        self.videoViewBottomToViewConstraint.active = YES;
    }

    [NSAnimationContext runAnimationRespectingPreferencesWithDuration:VLCUIUnits.controlsFadeAnimationDuration
                                                              changes:^(NSAnimationContext * const _Nonnull __unused context) {
        [self->_mainControlsView.animator setAlphaValue:0.0f];
        [self->_floatOnTopIndicatorImageView.animator setAlphaValue:0.0f];
    } completionHandler:nil];
}

- (void)setAutohideControls:(BOOL)autohide
{
    if (_autohideControls == autohide) {
        return;
    }

    _autohideControls = autohide;

    if (autohide) {
        [self startAutohideTimer];
    } else {
        [self showControls];
    }
}

- (void)shouldShowControls:(NSNotification *)aNotification
{
    [self showControls];
}

- (void)showControls
{
    if (self.voutTaken) {
        return;
    }

    [self stopAutohideTimer];
    [self updatePlayQueueToggleState];
    [self updateLibraryControls];

    if (self.classic) {
        self.videoViewBottomToViewConstraint.active = NO;
        self.videoViewBottomConstraint.active = YES;
    }

    if (!_autohideControls) {
        _mainControlsView.alphaValue = 1.0f;        
        return;
    }


    [NSAnimationContext runAnimationRespectingPreferencesWithDuration:VLCUIUnits.controlsFadeAnimationDuration
                                                              changes:^(NSAnimationContext * const _Nonnull __unused context) {
        self->_isFadingIn = YES;
        [self->_mainControlsView.animator setAlphaValue:1.0f];
        [self->_floatOnTopIndicatorImageView.animator setAlphaValue:1.0f];
    } completionHandler:^{
        self->_isFadingIn = NO;
        [self startAutohideTimer];
    }];
}

- (void)setDisplayLibraryControls:(BOOL)displayLibraryControls
{
    _displayLibraryControls = displayLibraryControls;

    _returnButton.hidden = !displayLibraryControls;
    _playQueueButton.hidden = !displayLibraryControls;
    for (NSLayoutConstraint * const constraint in _playbackTitleButtonConstraints) {
        constraint.active = displayLibraryControls;
    }
}

- (void)updatePlayQueueToggleState
{
    VLCLibraryWindow * const libraryWindow = (VLCLibraryWindow*)self.view.window;
    if (libraryWindow != nil && _displayLibraryControls) {
        const BOOL sidebarCollapsed = libraryWindow.splitViewController.multifunctionSidebarItem.isCollapsed;
        self.playQueueButton.state = sidebarCollapsed ? NSControlStateValueOff : NSControlStateValueOn;
    }
}

- (NSRect)windowButtonsRect
{
    NSWindow * const window = self.view.window;
    NSRect buttonBox = NSZeroRect;

    NSButton * const closeButton = [window standardWindowButton:NSWindowCloseButton];
    if (closeButton) {
        buttonBox = NSUnionRect(buttonBox, closeButton.frame);
    }

    NSButton * const minimizeButton = [window standardWindowButton:NSWindowMiniaturizeButton];
    if (minimizeButton) {
        buttonBox = NSUnionRect(buttonBox, minimizeButton.frame);
    }

    NSButton * const zoomButton = [window standardWindowButton:NSWindowZoomButton];
    if (zoomButton) {
        buttonBox = NSUnionRect(buttonBox, zoomButton.frame);
    }

    return buttonBox;
}

- (void)updateLibraryControls:(NSNotification *)notification
{
    [self updateLibraryControls];
}

- (void)updateLibraryControls
{
    const NSWindow * const viewWindow = self.view.window;
    const CGFloat windowTitlebarHeight = viewWindow.titlebarHeight;

    const BOOL windowFullscreen = [(VLCWindow*)viewWindow isInNativeFullscreen] ||
                                  [(VLCWindow*)viewWindow fullscreen];
    const BOOL placeInFakeToolbar = viewWindow.titlebarAppearsTransparent &&
                                    !windowFullscreen;

    const CGFloat buttonTopSpace = placeInFakeToolbar ? 0 : VLCUIUnits.largeSpacing;

    _fakeTitleBarHeightConstraint.constant = windowFullscreen ? 0 : windowTitlebarHeight;

    const NSRect windowButtonBox = [self windowButtonsRect];
    _playbackTitleLeftConstraint.constant = NSMaxX(windowButtonBox) + VLCUIUnits.mediumSpacing;
    self.controlsBar.playingItemDisplayField.hidden = !placeInFakeToolbar || windowTitlebarHeight <= 0;

    if (!self.displayLibraryControls) {
        return;
    }

    [NSNotificationCenter.defaultCenter addObserver:self
                                             selector:@selector(updateLibraryControls:)
                                                 name:VLCVideoWindowDidEnterFullscreen
                                               object:nil];

    _returnButtonTopConstraint.constant = buttonTopSpace;
    _playQueueButtonTopConstraint.constant = buttonTopSpace;
    _returnButtonBottomConstraint.active = placeInFakeToolbar;
    _playQueueButtonBottomConstraint.active = placeInFakeToolbar;

    NSControlSize buttonSize = NSControlSizeRegular;

    if (@available(macOS 11.0, *)) {
        if (!placeInFakeToolbar) {
            buttonSize = NSControlSizeLarge;
        } else if (viewWindow.toolbarStyle != NSWindowToolbarStyleUnified) {
            buttonSize = NSControlSizeMini;
        }
    } else if (placeInFakeToolbar) {
        buttonSize = NSControlSizeMini;
    }

    NSControlSize previousButtonSize = _playQueueButton.controlSize;
    _returnButton.controlSize = buttonSize;
    _playQueueButton.controlSize = buttonSize;

    // HACK: Upon changing the control size the actual highlight of toggled/hovered buttons doesn't change
    // properly, at least for recessed buttons. This is most obvious on the toggleable playlist button.
    // So reset the state and then retoggle once done.
    if (previousButtonSize != buttonSize) {
        const NSControlStateValue returnButtonControlState = _returnButton.state;
        const NSControlStateValue playQueueButtonControlState = _playQueueButton.state;
        _returnButton.state = NSControlStateValueOff;
        _playQueueButton.state = NSControlStateValueOff;
        _returnButton.state = returnButtonControlState;
        _playQueueButton.state = playQueueButtonControlState;
    }

    const CGFloat realButtonSpace = (windowTitlebarHeight - _playQueueButton.cell.cellSize.height) / 2;

    _returnButtonLeadingConstraint.constant = placeInFakeToolbar ? windowButtonBox.size.width + VLCUIUnits.mediumSpacing + realButtonSpace : VLCUIUnits.largeSpacing;
    _playQueueButtonTrailingConstraint.constant = placeInFakeToolbar ? realButtonSpace: VLCUIUnits.largeSpacing;

    _overlayView.drawGradientForTopControls = !placeInFakeToolbar;
    [_overlayView setNeedsDisplay:YES];
}

- (BOOL)pipIsActive
{
    return _voutViewController != nil;
}

- (void)pictureInPictureChanged:(NSNotification *)notification
{
    if (self.pipIsActive) {
        return;
    }

    VLCVideoWindowCommon * const videoWindow =
        [VLCMain.sharedInstance.voutProvider videoWindowForVoutView:self.voutView];
    if (videoWindow.fullscreen && !videoWindow.isInNativeFullscreen) {
        [videoWindow leaveFullscreenWithAnimation:NO];
    }

    NSWindow * const window = self.view.window;
    [window orderOut:window];
    self.retainedWindow = window;

    _voutViewController = [PIPVoutViewController new];
    _voutViewController.view = [self acquireVideoView];
    NSAssert(_voutViewController.view != nil, @"Vout view should not be nil");
    VLCPlayerController * const controller = notification.object;
    _pipViewController.playing = controller.playerState == VLC_PLAYER_STATE_PLAYING;
    
    VLCInputItem * const item = controller.currentMedia;
    input_item_t * const p_input = item.vlcInputItem;
    vlc_mutex_lock(&p_input->lock);
    const struct input_item_es *item_es;
    vlc_vector_foreach_ref(item_es, &p_input->es_vec) {
        if (item_es->es.i_cat != VIDEO_ES) {
            continue;
        }
        const video_format_t * const fmt = &item_es->es.video;
        unsigned int width = fmt->i_visible_width;
        unsigned int height = fmt->i_visible_height;
        if (fmt->i_sar_num && fmt->i_sar_den) {
            height = (height * fmt->i_sar_den) / fmt->i_sar_num;
        }
        _pipViewController.aspectRatio = CGSizeMake(width, height);
        break;
    }
    vlc_mutex_unlock(&p_input->lock);
    _pipViewController.title = window.title;
    
    __weak typeof(self) weakSelf = self;

    void (^presentVcAsPip)(void) = ^() {
        typeof(self) strongSelf = weakSelf;
        if (strongSelf && strongSelf->_voutViewController.presentingViewController == nil) {
            [strongSelf->_pipViewController presentViewControllerAsPictureInPicture:strongSelf->_voutViewController];
        }
    };

    if (!controller.currentMediaIsAudioOnly) {
        _voutViewController.boundsChangeHandler = presentVcAsPip;
    }

    // Present PiP asynchronously. Previously the video path waited for
    // PIPVoutViewController's viewDidLayout to fire via boundsChangeHandler, but
    // on macOS 26 Tahoe the detached view never receives a layout pass, so the
    // handler never fired. The acquired view already has valid bounds so we can
    // present immediately on the next run-loop cycle for both paths.
    dispatch_async(dispatch_get_main_queue(), ^{
        presentVcAsPip();
    });

    if ([window isKindOfClass:VLCLibraryWindow.class]) {
        [self returnToLibrary:self];
    }
}

- (IBAction)togglePlayQueue:(id)sender
{
    VLCLibraryWindow * const libraryWindow = (VLCLibraryWindow*)self.view.window;
    if (libraryWindow != nil) {
        [libraryWindow.splitViewController toggleMultifunctionSidebar:self];
    }
}

- (IBAction)returnToLibrary:(id)sender
{
    if (self.playbackEndViewController) { // Stop any pending automatic return to library
        [self.playbackEndViewController.countdownTimer invalidate];
        [self.playbackEndViewController.view removeFromSuperview];
    }
    if (self.view.window.class == VLCLibraryWindow.class) {
        [(VLCLibraryWindow *)self.view.window disableVideoPlaybackAppearance];
    } else {
        [self.view.window close];
    }
}

- (nullable NSView *)acquireVideoView
{
    if (self.voutTaken) {
        return nil;
    }
    self.voutTaken = YES;
    [self.voutContainingView removeFromSuperview];
    return self.voutContainingView;
}

- (void)returnVideoView:(NSView *)videoView
{
    NSParameterAssert(videoView != nil);
    [videoView removeFromSuperview];
    [self.view addSubview:videoView
               positioned:NSWindowBelow
               relativeTo:self.mainControlsView];
    
    if (self.classic) {
        videoView.translatesAutoresizingMaskIntoConstraints = NO;
        [NSLayoutConstraint activateConstraints:@[
            [videoView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
            [videoView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
            [videoView.topAnchor constraintEqualToAnchor:self.view.topAnchor]
        ]];
        
        // Create constraint for video view bottom to main view bottom (for when controls are hidden)
        _videoViewBottomToViewConstraint = [videoView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor];
        _videoViewBottomConstraint = [videoView.bottomAnchor constraintEqualToAnchor:self.bottomBarView.topAnchor];
        
        // The videoViewBottomConstraint outlet connects video bottom to controls top (for when controls are visible)
        // Start with controls visible, so activate the XIB constraint
        self.videoViewBottomConstraint.active = YES;
        self.videoViewBottomToViewConstraint.active = NO;
    } else {
        [videoView applyConstraintsToFillSuperview];
    }
    
    [self applyAudioDecorativeViewForegroundCoverArtViewConstraints];
    self.voutTaken = NO;
}

- (void)displayPlaybackEndView
{
    if (_playbackEndViewController == nil) {
        _playbackEndViewController = [[VLCPlaybackEndViewController alloc] init];

        NSNotificationCenter * const defaultCenter = NSNotificationCenter.defaultCenter;
        [defaultCenter addObserver:self
                          selector:@selector(playbackEndViewReturnToLibrary:)
                              name:VLCPlaybackEndViewReturnToLibraryNotificationName
                            object:self.playbackEndViewController];
        [defaultCenter addObserver:self
                          selector:@selector(playbackEndViewHide:)
                              name:VLCPlaybackEndViewHideNotificationName
                            object:self.playbackEndViewController];
    }

    self.playbackEndViewController.hideLibraryControls = !self.displayLibraryControls;
    [self.view addSubview:self.playbackEndViewController.view];
    [self.playbackEndViewController.view.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor].active = YES;
    [self.playbackEndViewController.view.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor].active = YES;
    [self.playbackEndViewController.view.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.view.leadingAnchor].active = YES;
    [self.playbackEndViewController.view.trailingAnchor constraintLessThanOrEqualToAnchor:self.view.trailingAnchor].active = YES;
    [self.playbackEndViewController startCountdown];
}

- (void)playbackEndViewReturnToLibrary:(NSNotification *)notification
{
    if (self.endViewDismissHandler)
        self.endViewDismissHandler();
    else
        [self returnToLibrary:self];
}

- (void)playbackEndViewHide:(NSNotification *)notification
{
    [self.playbackEndViewController.view removeFromSuperview];
    if (self.endViewDismissHandler)
        self.endViewDismissHandler();
}

#pragma mark - PIPViewControllerDelegate

- (BOOL)pipShouldClose:(PIPViewController *)pip
{
    return YES;
}

- (void)pipWillClose:(PIPViewController *)pip
{
    NSWindow * const window = self.retainedWindow;
    pip.replacementWindow = window;
    pip.replacementRect = self.view.frame;
    if ([window isKindOfClass:VLCLibraryWindow.class]) {
        [(VLCLibraryWindow *)window enableVideoPlaybackAppearance];
    }
    [window makeKeyAndOrderFront:window];
    self.retainedWindow = nil;
}

- (void)pipDidClose:(PIPViewController *)pip
{
    [self returnVideoView:_voutViewController.view];
    _voutViewController = nil;
}

- (void)pipActionPlay:(PIPViewController *)pip
{
    VLCPlayerController * const controller =
        VLCMain.sharedInstance.playQueueController.playerController;
    if (controller.playerState == VLC_PLAYER_STATE_PAUSED) {
        [controller resume];
    } else {
        [controller start];
    }
}

- (void)pipActionStop:(PIPViewController *)pip
{
    VLCPlayerController * const controller =
        VLCMain.sharedInstance.playQueueController.playerController;
    [controller pause];
}

- (void)pipActionPause:(PIPViewController *)pip
{
    VLCPlayerController * const controller =
        VLCMain.sharedInstance.playQueueController.playerController;
    [controller pause];
}

@end
