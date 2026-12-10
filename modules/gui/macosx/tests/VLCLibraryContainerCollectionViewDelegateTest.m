/*****************************************************************************
 * VLCLibraryContainerCollectionViewDelegateTest.m: mixed library grid navigation tests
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

#import "VLCAppKitMockingTestCase.h"

#import "library/VLCLibraryCollectionView.h"
#import "library/VLCLibraryCollectionViewDataSource.h"
#import "library/VLCLibraryCollectionViewItem.h"
#import "library/VLCLibraryContainerCollectionViewDelegate.h"
#import "library/VLCLibraryDataTypes.h"
#import "library/VLCLibraryRepresentedItem.h"

// Preserve the delegate's window-type check without loading the main window.
@interface VLCLibraryWindow : NSWindow
@property (nonatomic) NSUInteger openCount;
@property (nonatomic, strong) VLCLibraryRepresentedItem *openedItem;
@property (nonatomic, weak) NSView *openingView;
@end

@implementation VLCLibraryWindow

- (BOOL)openLibraryContainer:(VLCLibraryRepresentedItem *)item
                    fromView:(NSView *)source
{
    self.openCount++;
    self.openedItem = item;
    self.openingView = source;
    return YES;
}

@end

@interface VLCLibraryContainerTestCard : VLCLibraryCollectionViewItem
@property (nonatomic, strong) NSButton *playButton;
@end

@implementation VLCLibraryContainerTestCard

- (void)loadView
{
    self.view = [[NSView alloc] init];
    self.playButton = [NSButton buttonWithTitle:@"Play" target:nil action:NULL];
    self.playButton.frame = NSMakeRect(5., 5., 50., 30.);
    [self.view addSubview:self.playButton];
}

@end

@interface VLCLibraryContainerTestSource : NSObject <VLCLibraryCollectionViewDataSource>
@property (nonatomic, copy) NSArray<VLCLibraryRepresentedItem *> *items;
@end

@implementation VLCLibraryContainerTestSource

- (NSInteger)collectionView:(__unused NSCollectionView *)collectionView
     numberOfItemsInSection:(__unused NSInteger)section
{
    return self.items.count;
}

- (NSCollectionViewItem *)collectionView:(NSCollectionView *)collectionView
     itemForRepresentedObjectAtIndexPath:(NSIndexPath *)indexPath
{
    return [collectionView makeItemWithIdentifier:@"ContainerTestCard" forIndexPath:indexPath];
}

- (id<VLCMediaLibraryItemProtocol>)libraryItemAtIndexPath:(NSIndexPath *)indexPath
                                        forCollectionView:(__unused NSCollectionView *)collectionView
{
    return self.items[indexPath.item].item;
}

- (NSArray<VLCLibraryRepresentedItem *> *)representedItemsAtIndexPaths:(NSSet<NSIndexPath *> *)indexPaths
                                                     forCollectionView:(__unused NSCollectionView *)collectionView
{
    return @[self.items[indexPaths.anyObject.item]];
}

- (NSIndexPath *)indexPathForLibraryItem:(id<VLCMediaLibraryItemProtocol>)item
{
    NSUInteger const index = [self.items indexOfObjectPassingTest:^BOOL(VLCLibraryRepresentedItem *candidate, NSUInteger __unused index, BOOL * __unused stop) {
        return candidate.item == item;
    }];
    return index == NSNotFound ? nil : [NSIndexPath indexPathForItem:index inSection:0];
}

- (NSString *)supplementaryDetailViewKind
{
    return @"ContainerTestDetail";
}

- (void)reloadData
{
}

@end

@interface VLCLibraryContainerTestGesture : NSClickGestureRecognizer
@property (nonatomic) NSPoint hitPoint;
@end

@implementation VLCLibraryContainerTestGesture

- (NSPoint)locationInView:(NSView *)view
{
    return [view convertPoint:self.hitPoint fromView:nil];
}

@end

@interface VLCLibraryContainerCollectionViewDelegateTest : VLCAppKitMockingTestCase
@property (nonatomic, strong) VLCLibraryWindow *window;
@property (nonatomic, strong) VLCLibraryCollectionView *grid;
@property (nonatomic, strong) VLCLibraryContainerCollectionViewDelegate *delegate;
@property (nonatomic, strong) VLCLibraryContainerTestSource *dataSource;
@property (nonatomic, strong) NSIndexPath *albumPath;
@property (nonatomic, strong) NSIndexPath *mediaPath;
@end

@implementation VLCLibraryContainerCollectionViewDelegateTest

- (void)setUp
{
    [super setUp];
    NSRect const frame = NSMakeRect(0., 0., 320., 220.);
    self.window = [[VLCLibraryWindow alloc] initWithContentRect:frame
                                                      styleMask:NSWindowStyleMaskBorderless
                                                        backing:NSBackingStoreBuffered
                                                          defer:NO];
    self.window.releasedWhenClosed = NO;
    self.grid = [[VLCLibraryCollectionView alloc] initWithFrame:frame];
    self.grid.collectionViewLayout = [[NSCollectionViewFlowLayout alloc] init];
    self.grid.selectable = YES;
    self.grid.allowsMultipleSelection = YES;
    self.delegate = [[VLCLibraryContainerCollectionViewDelegate alloc] initWithCollectionView:self.grid];
    self.delegate.dynamicItemSizing = NO;
    self.delegate.staticItemSize = NSMakeSize(100., 100.);
    self.grid.delegate = self.delegate;

    vlc_ml_album_t album = {
        .psz_title = "Fixture Album",
    };
    VLCMediaLibraryAlbum * const albumItem = [[VLCMediaLibraryAlbum alloc] initWithAlbum:&album];
    VLCMediaLibraryMediaItem * const mediaItem = [[VLCMediaLibraryMediaItem alloc] init];
    self.dataSource = [[VLCLibraryContainerTestSource alloc] init];
    self.dataSource.items = @[
        [[VLCLibraryRepresentedItem alloc] initWithItem:albumItem parentType:VLCMediaLibraryParentGroupTypeAlbum],
        [[VLCLibraryRepresentedItem alloc] initWithItem:mediaItem parentType:VLCMediaLibraryParentGroupTypeAlbum],
    ];
    self.grid.dataSource = self.dataSource;
    [self.grid registerClass:VLCLibraryContainerTestCard.class forItemWithIdentifier:@"ContainerTestCard"];
    self.albumPath = [NSIndexPath indexPathForItem:0 inSection:0];
    self.mediaPath = [NSIndexPath indexPathForItem:1 inSection:0];

    NSScrollView * const scrollView = [[NSScrollView alloc] initWithFrame:frame];
    scrollView.documentView = self.grid;
    self.window.contentView = scrollView;
    [self.grid reloadData];
    [scrollView layoutSubtreeIfNeeded];
    [self drainMainQueue];
    [scrollView layoutSubtreeIfNeeded];
}

- (void)tearDown
{
    [self.window close];
    self.window = nil;
    self.grid = nil;
    self.delegate = nil;
    self.dataSource = nil;
    [super tearDown];
}

- (NSEvent *)keyEventWithCharacter:(unichar)character modifiers:(NSEventModifierFlags)modifiers
{
    NSString * const characters = [NSString stringWithCharacters:&character length:1];
    return [NSEvent keyEventWithType:NSEventTypeKeyDown
                            location:NSZeroPoint
                       modifierFlags:modifiers
                           timestamp:0.
                        windowNumber:self.window.windowNumber
                             context:nil
                          characters:characters
         charactersIgnoringModifiers:characters
                           isARepeat:NO
                             keyCode:0];
}

- (NSEvent *)mouseEventAtPoint:(NSPoint)point modifiers:(NSEventModifierFlags)modifiers
{
    return [NSEvent mouseEventWithType:NSEventTypeLeftMouseDown
                              location:point
                         modifierFlags:modifiers
                             timestamp:0.
                          windowNumber:self.window.windowNumber
                               context:nil
                           eventNumber:1
                            clickCount:1
                              pressure:1.];
}

- (void)testReturnAndKeypadEnterOpenSelectedAlbum
{
    self.grid.selectionIndexPaths = [NSSet setWithObject:self.albumPath];
    [self.grid keyDown:[self keyEventWithCharacter:NSCarriageReturnCharacter modifiers:0]];
    XCTAssertEqual(self.window.openCount, 1u);
    XCTAssertEqualObjects(self.window.openedItem, self.dataSource.items.firstObject);
    XCTAssertEqualObjects(self.window.openingView, self.grid);

    [self.grid keyDown:[self keyEventWithCharacter:NSEnterCharacter modifiers:NSEventModifierFlagNumericPad]];
    XCTAssertEqual(self.window.openCount, 2u);
}

- (void)testActivationRejectsModifiedKeysMultipleSelectionsAndMedia
{
    NSEvent * const enter = [self keyEventWithCharacter:NSCarriageReturnCharacter modifiers:0];
    self.grid.selectionIndexPaths = [NSSet setWithObject:self.albumPath];
    NSArray<NSNumber *> * const selectionModifiers = @[
        @(NSEventModifierFlagShift),
        @(NSEventModifierFlagControl),
        @(NSEventModifierFlagOption),
        @(NSEventModifierFlagCommand),
    ];
    for (NSNumber *modifier in selectionModifiers) {
        NSEvent * const modifiedEnter = [self keyEventWithCharacter:NSCarriageReturnCharacter modifiers:modifier.unsignedIntegerValue];
        XCTAssertFalse([self.delegate collectionView:self.grid handleKeyDown:modifiedEnter]);
    }

    self.grid.selectionIndexPaths = [NSSet setWithArray:@[self.albumPath, self.mediaPath]];
    XCTAssertFalse([self.delegate collectionView:self.grid handleKeyDown:enter]);
    self.grid.selectionIndexPaths = [NSSet setWithObject:self.mediaPath];
    XCTAssertFalse([self.delegate collectionView:self.grid handleKeyDown:enter]);
    self.grid.selectionIndexPaths = [NSSet set];
    XCTAssertFalse([self.delegate collectionView:self.grid handleKeyDown:enter]);
    NSIndexPath * const invalidPath = [NSIndexPath indexPathForItem:self.dataSource.items.count inSection:0];
    XCTAssertFalse([self.delegate collectionView:self.grid openContainerAtIndexPath:invalidPath]);
    NSIndexPath * const invalidSection = [NSIndexPath indexPathForItem:0 inSection:self.grid.numberOfSections];
    XCTAssertFalse([self.delegate collectionView:self.grid openContainerAtIndexPath:invalidSection]);

    XCTAssertFalse([self.delegate collectionView:self.grid showsInlineDetailsForItemAtIndexPath:self.albumPath]);
    XCTAssertTrue([self.delegate collectionView:self.grid showsInlineDetailsForItemAtIndexPath:self.mediaPath]);
    XCTAssertEqual(self.window.openCount, 0u);
}

- (void)testClickOpensAlbumButLeavesItsPlayButtonAndMediaAlone
{
    VLCLibraryContainerTestCard * const albumCard = (VLCLibraryContainerTestCard *)[self.grid itemAtIndexPath:self.albumPath];
    NSCollectionViewItem * const mediaCard = [self.grid itemAtIndexPath:self.mediaPath];
    XCTAssertNotNil(albumCard);
    XCTAssertNotNil(mediaCard);
    NSClickGestureRecognizer * const click = (NSClickGestureRecognizer *)self.grid.gestureRecognizers.lastObject;
    XCTAssertEqualObjects(click.delegate, self.delegate);

    const NSPoint albumPoint = [albumCard.view convertPoint:NSMakePoint(75., 75.) toView:nil];
    const NSPoint buttonPoint = [albumCard.playButton convertPoint:NSMakePoint(20., 15.) toView:nil];
    const NSPoint mediaPoint = [mediaCard.view convertPoint:NSMakePoint(75., 75.) toView:nil];
    NSEvent * const albumEvent = [self mouseEventAtPoint:albumPoint modifiers:0];
    NSEvent * const buttonEvent = [self mouseEventAtPoint:buttonPoint modifiers:0];
    NSEvent * const mediaEvent = [self mouseEventAtPoint:mediaPoint modifiers:0];
    NSEvent * const modifiedEvent = [self mouseEventAtPoint:albumPoint modifiers:NSEventModifierFlagShift];
    XCTAssertTrue([click.delegate gestureRecognizer:click shouldAttemptToRecognizeWithEvent:albumEvent]);
    XCTAssertFalse([click.delegate gestureRecognizer:click shouldAttemptToRecognizeWithEvent:buttonEvent]);
    XCTAssertFalse([click.delegate gestureRecognizer:click shouldAttemptToRecognizeWithEvent:mediaEvent]);
    XCTAssertFalse([click.delegate gestureRecognizer:click shouldAttemptToRecognizeWithEvent:modifiedEvent]);

    VLCLibraryContainerTestGesture * const recognizedClick =
        [[VLCLibraryContainerTestGesture alloc] initWithTarget:click.target action:click.action];
    recognizedClick.hitPoint = albumPoint;
    [self.grid addGestureRecognizer:recognizedClick];
    XCTAssertTrue([NSApp sendAction:click.action to:click.target from:recognizedClick]);
    XCTAssertEqual(self.window.openCount, 1u);
    XCTAssertEqualObjects(self.window.openedItem, self.dataSource.items.firstObject);
}

- (void)testAccessibilityOpenRevalidatesTheCurrentCard
{
    VLCLibraryContainerTestCard * const albumCard = (VLCLibraryContainerTestCard *)[self.grid itemAtIndexPath:self.albumPath];
    NSCollectionViewItem * const mediaCard = [self.grid itemAtIndexPath:self.mediaPath];
    XCTAssertNotNil(albumCard);
    XCTAssertNotNil(mediaCard);
    XCTAssertTrue(albumCard.view.isAccessibilityElement);
    XCTAssertEqual(albumCard.view.accessibilityCustomActions.count, 1u);
    XCTAssertEqual(mediaCard.view.accessibilityCustomActions.count, 0u);
    XCTAssertFalse(albumCard.deselectWhenClickedIfSelected);

    NSAccessibilityCustomAction * const open = albumCard.view.accessibilityCustomActions.firstObject;
    XCTAssertTrue(open.handler());
    XCTAssertEqual(self.window.openCount, 1u);
    XCTAssertEqualObjects(self.window.openedItem, self.dataSource.items.firstObject);

    // The old action may still be held by AppKit when its index now represents media.
    self.dataSource.items = @[self.dataSource.items.lastObject, self.dataSource.items.firstObject];
    [self.delegate collectionView:self.grid willDisplayItem:albumCard forRepresentedObjectAtIndexPath:self.albumPath];
    XCTAssertTrue(albumCard.deselectWhenClickedIfSelected);
    XCTAssertFalse(open.handler());
    XCTAssertEqual(self.window.openCount, 1u);
}

@end
