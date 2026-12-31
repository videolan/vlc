/*****************************************************************************
 * VLCLibraryImageCacheTest.m: Library thumbnail tests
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

#import "extensions/NSImage+VLCAdditions.h"
#import "library/VLCLibraryDataTypes.h"
#import "library/VLCLibraryImageCache.h"
#import "tests/VLCInputItemTestSupport.h"

static const int64_t VLCArtworkTestMediaID = 42;
static const NSInteger VLCArtistProfilePixels = 32;
static const NSInteger VLCTrackArtworkPixels = 48;

static NSData *VLCArtworkTestPNG(NSInteger size)
{
    NSBitmapImageRep * const bitmap =
        [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                pixelsWide:size
                                                pixelsHigh:size
                                             bitsPerSample:8
                                           samplesPerPixel:3
                                                  hasAlpha:NO
                                                  isPlanar:NO
                                            colorSpaceName:NSDeviceRGBColorSpace
                                               bytesPerRow:0
                                              bitsPerPixel:0];
    memset(bitmap.bitmapData, 0, bitmap.bytesPerPlane);
    return [bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
}

@interface VLCLibraryImageCache (VLCImageCacheTesting)

+ (instancetype)sharedImageCache;
- (void)generateThumbnailForMediaItem:(int64_t)mediaID;
- (instancetype)initWithThumbnailCacheDirectory:(nullable NSString *)thumbnailCacheDirectory;

@end

// Return the decoded source image so the tests can identify it by size.
@implementation NSImage (VLCImageCacheTestComposition)

+ (NSArray<NSValue *> *)framesForCompositeImageSquareGridWithImages:(NSArray<NSImage *> * __unused)images
                                                               size:(NSSize)size
                                                      gridItemCount:(NSUInteger __unused)gridItemCount
{
    const NSRect frame = { NSZeroPoint, size };
    return @[[NSValue valueWithRect:frame]];
}

+ (instancetype)compositeImageWithImages:(NSArray<NSImage *> *)images
                                  frames:(NSArray<NSValue *> * __unused)frames
                                    size:(NSSize __unused)size
{
    return images.firstObject;
}

@end

@interface VLCArtworkTestTrack : VLCMediaLibraryMediaItem
@property (copy, nonatomic) NSString *artworkMRL;
@property (nonatomic) vlc_ml_media_type_t trackType;
@end

@implementation VLCArtworkTestTrack

- (NSString *)smallArtworkMRL
{
    return self.artworkMRL;
}

- (BOOL)smallArtworkGenerated
{
    return self.artworkMRL != nil;
}

- (vlc_ml_media_type_t)mediaType
{
    return self.trackType;
}

- (int64_t)libraryID
{
    return VLCArtworkTestMediaID;
}

@end

@interface VLCArtworkTestArtist : VLCMediaLibraryArtist
@property (strong, nonatomic) VLCMediaLibraryMediaItem *track;
@property (nonatomic) NSUInteger mediaEnumerationCount;
@end

@implementation VLCArtworkTestArtist

- (void)enumerateMediaItemsWithBlock:(void (^)(VLCMediaLibraryMediaItem *, BOOL *))block
{
    self.mediaEnumerationCount++;
    BOOL stop = NO;
    block(self.track, &stop);
}

@end

@interface VLCLibraryImageCacheTest : VLCAppKitMockingTestCase
{
    NSURL *_fixtureDirectory;
    VLCArtworkTestTrack *_track;
    NSUInteger _thumbnailRequests;
}
@end

@implementation VLCLibraryImageCacheTest

- (void)setUp
{
    [super setUp];
    VLCLibraryImageCache * const cache = [[VLCLibraryImageCache alloc] initWithThumbnailCacheDirectory:nil];
    [self replaceClassMethod:@selector(sharedImageCache) onClass:VLCLibraryImageCache.class withBlock:^id(id __unused cls) {
        return cache;
    }];

    _fixtureDirectory = [NSFileManager.defaultManager.temporaryDirectory
        URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
    NSError *directoryError = nil;
    const BOOL directoryCreated = [NSFileManager.defaultManager createDirectoryAtURL:_fixtureDirectory
                                                         withIntermediateDirectories:NO
                                                                          attributes:nil
                                                                               error:&directoryError];
    XCTAssertTrue(directoryCreated, @"%@", directoryError);

    NSURL * const trackURL = [_fixtureDirectory URLByAppendingPathComponent:@"track.png"];
    XCTAssertTrue([VLCArtworkTestPNG(VLCTrackArtworkPixels) writeToURL:trackURL atomically:YES]);
    _track = [[VLCArtworkTestTrack alloc] init];
    _track.trackType = VLC_ML_MEDIA_TYPE_AUDIO;
    _track.artworkMRL = trackURL.absoluteString;
}

- (void)tearDown
{
    if (_fixtureDirectory != nil) {
        [NSFileManager.defaultManager removeItemAtURL:_fixtureDirectory error:NULL];
    }
    [super tearDown];
}

- (void)requestMissingArtwork
{
    _track.artworkMRL = nil;
    XCTestExpectation * const completed = [self expectationWithDescription:@"Placeholder delivered"];
    const NSSize placeholderSize = NSImage.VLCNoArtImage.size;
    [VLCLibraryImageCache thumbnailForLibraryItem:_track
                                   withCompletion:^(const NSImage *image) {
        XCTAssertTrue(NSThread.isMainThread);
        XCTAssertTrue(NSEqualSizes(image.size, placeholderSize));
        [completed fulfill];
    }];
    [self waitForExpectations:@[completed] timeout:5.];
}

- (void)observeThumbnailRequests
{
    [self replaceInstanceMethod:@selector(generateThumbnailForMediaItem:)
                        onClass:VLCLibraryImageCache.class
                      withBlock:^(id __unused cache, int64_t mediaID) {
        XCTAssertTrue(NSThread.isMainThread);
        XCTAssertEqual(mediaID, VLCArtworkTestMediaID);
        self->_thumbnailRequests++;
    }];
}

- (void)testMissingVideoArtworkRequestsThumbnail
{
    _track.trackType = VLC_ML_MEDIA_TYPE_VIDEO;
    [self observeThumbnailRequests];
    [self requestMissingArtwork];
    XCTAssertEqual(_thumbnailRequests, 1U);
}

- (void)testQueuedRequestAfterInterfaceRelease
{
    _track.trackType = VLC_ML_MEDIA_TYPE_VIDEO;
    // Any use of this invalid interface crashes, like a freed one would.
    VLCInputItemTestSetInterface((intf_thread_t *)0x1000);

    // The interface is cleared before the queued request runs.
    dispatch_async(dispatch_get_main_queue(), ^{
        VLCInputItemTestSetInterface(NULL);
    });
    [self requestMissingArtwork];
    XCTAssertEqual(getMediaLibrary(), NULL);
}

- (void)testMissingAudioArtworkSkipsThumbnail
{
    [self observeThumbnailRequests];
    [self requestMissingArtwork];
    XCTAssertEqual(_thumbnailRequests, 0U);
}

- (VLCArtworkTestArtist *)artistWithArtworkURL:(NSURL *)artworkURL
{
    vlc_ml_artist_t artistData = {
        .psz_name = "Test artist",
    };
    artistData.thumbnails[VLC_ML_THUMBNAIL_SMALL].psz_mrl = (char *)artworkURL.absoluteString.UTF8String;
    VLCArtworkTestArtist * const artist = [[VLCArtworkTestArtist alloc] initWithArtist:&artistData];
    artist.track = _track;
    return artist;
}

- (NSSize)thumbnailSizeForArtist:(VLCArtworkTestArtist *)artist
{
    XCTestExpectation * const completed = [self expectationWithDescription:@"Artist thumbnail available"];
    __block NSSize size = NSZeroSize;
    [VLCLibraryImageCache thumbnailForLibraryItem:artist withCompletion:^(const NSImage *image) {
        XCTAssertTrue(NSThread.isMainThread);
        XCTAssertNotNil(image);
        size = image.size;
        [completed fulfill];
    }];
    [self waitForExpectations:@[completed] timeout:5.];
    return size;
}

- (void)testStoredArtistProfileTakesPrecedenceOverTrackArtwork
{
    NSURL * const profileURL = [_fixtureDirectory URLByAppendingPathComponent:@"profile.png"];
    XCTAssertTrue([VLCArtworkTestPNG(VLCArtistProfilePixels) writeToURL:profileURL atomically:YES]);
    VLCArtworkTestArtist * const artist = [self artistWithArtworkURL:profileURL];
    const NSSize size = [self thumbnailSizeForArtist:artist];
    XCTAssertTrue(NSEqualSizes(size, NSMakeSize(VLCArtistProfilePixels, VLCArtistProfilePixels)));
    XCTAssertEqual(artist.mediaEnumerationCount, 0U);
}

- (void)testUnreadableArtistProfileFallsBackToTrackArtwork
{
    NSURL * const corruptProfileURL = [_fixtureDirectory URLByAppendingPathComponent:@"corrupt.png"];
    NSData * const invalidImage = [@"invalid PNG" dataUsingEncoding:NSUTF8StringEncoding];
    XCTAssertTrue([invalidImage writeToURL:corruptProfileURL atomically:YES]);
    VLCArtworkTestArtist * const artist = [self artistWithArtworkURL:corruptProfileURL];
    const NSSize size = [self thumbnailSizeForArtist:artist];
    XCTAssertTrue(NSEqualSizes(size, NSMakeSize(VLCTrackArtworkPixels, VLCTrackArtworkPixels)));
    XCTAssertEqual(artist.mediaEnumerationCount, 1U);
}

- (void)testArtistWithoutProfileFallsBackToTrackArtwork
{
    VLCArtworkTestArtist * const artist = [self artistWithArtworkURL:nil];
    const NSSize size = [self thumbnailSizeForArtist:artist];
    XCTAssertTrue(NSEqualSizes(size, NSMakeSize(VLCTrackArtworkPixels, VLCTrackArtworkPixels)));
    XCTAssertEqual(artist.mediaEnumerationCount, 1U);
}

@end
