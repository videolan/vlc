/****************************************************************************
 * VLCInputItemTestSupport.m: VLC input item test-only application stubs
 ****************************************************************************
 * Copyright (C) 2026 VLC authors and VideoLAN
 *
 * Authors: Claudio Cambra <developer@claudiocambra.com>
 *
 * This program is free software; you can redistribute it and/or modify it
 * under the terms of the GNU General Public License as published by the
 * Free Software Foundation; either version 2, or (at your option) any later
 * version.
 *****************************************************************************/

#import <Cocoa/Cocoa.h>
#import <vlc_interface.h>
#import <vlc_preparser.h>

#import "VLCInputItemTestSupport.h"

const char vlc_module_name[] = "VLCMacOSXTests";

static NSImage *sQuickLookImage;
static NSImage *sWorkspaceImage;
static NSString *sArtistName;
static BOOL sDidReveal;
static NSMutableArray<NSURL *> *sRevealedURLs;
static BOOL sDidReload;
static intf_thread_t *sInterfaceThread;

@interface VLCLibraryController : NSObject
@end

@interface VLCMain : NSObject
+ (instancetype)sharedInstance;
@end

@interface VLCLibraryNameCache : NSObject
+ (instancetype)sharedInstance;
- (NSString *)artistNameForID:(int64_t)artistID;
@end

@implementation VLCLibraryController

- (void)reloadMediaLibraryFoldersForInputItems:(NSArray * __unused)inputItems
{
    sDidReload = YES;
}

@end

@implementation VLCMain

+ (instancetype)sharedInstance
{
    static VLCMain *main;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        main = [[VLCMain alloc] init];
    });
    return main;
}

- (VLCLibraryController *)libraryController
{
    static VLCLibraryController *libraryController;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        libraryController = [[VLCLibraryController alloc] init];
    });
    return libraryController;
}

@end

@implementation VLCLibraryNameCache

+ (instancetype)sharedInstance
{
    static VLCLibraryNameCache *cache;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        cache = [[VLCLibraryNameCache alloc] init];
    });
    return cache;
}

- (NSString *)artistNameForID:(int64_t __unused)artistID
{
    return sArtistName;
}

@end

intf_thread_t *getIntf(void)
{
    return sInterfaceThread;
}

vlc_preparser_t *getThumbnailer(void)
{
    return NULL;
}

void VLCInputItemTestSetQuickLookImage(NSImage *image)
{
    sQuickLookImage = image;
}

void VLCInputItemTestSetWorkspaceImage(NSImage *image)
{
    sWorkspaceImage = image;
}

void VLCInputItemTestSetArtistName(NSString *artistName)
{
    sArtistName = [artistName copy];
}

void VLCInputItemTestSetInterface(intf_thread_t *interfaceThread)
{
    sInterfaceThread = interfaceThread;
}

void VLCInputItemTestResetAppKitState(void)
{
    sQuickLookImage = nil;
    sWorkspaceImage = nil;
    sArtistName = nil;
    sDidReveal = NO;
    sRevealedURLs = NSMutableArray.array;
    sDidReload = NO;
}

BOOL VLCInputItemTestDidReveal(void)
{
    return sDidReveal;
}

NSArray<NSURL *> *VLCInputItemTestRevealedURLs(void)
{
    return [sRevealedURLs copy] ?: @[];
}

BOOL VLCInputItemTestDidReload(void)
{
    return sDidReload;
}

@interface NSImage (VLCInputItemTestSupport)
+ (NSImage *)VLCNoArtImage;
+ (NSImage * _Nonnull)VLCSidebarMovieImage;
+ (NSImage * _Nonnull)VLCSidebarMusicImage;
+ (void)quickLookPreviewForLocalPath:(NSString *)path
                             withSize:(NSSize)size
                    completionHandler:(void (^)(NSImage *image))completionHandler;
@end

@interface NSWorkspace (VLCInputItemTestSupport)
- (NSImage *)iconForFile:(NSString *)fullPath;
- (void)activateFileViewerSelectingURLs:(NSArray<NSURL *> *)fileURLs;
@end

@implementation NSWorkspace (VLCInputItemTestSupport)

- (NSImage *)iconForFile:(NSString * __unused)fullPath
{
    return sWorkspaceImage;
}

- (void)activateFileViewerSelectingURLs:(NSArray<NSURL *> *)fileURLs
{
    sDidReveal = YES;
    [sRevealedURLs addObjectsFromArray:fileURLs];
}

@end

@implementation NSImage (VLCInputItemTestSupport)

+ (NSImage *)VLCNoArtImage
{
    return [[NSImage alloc] initWithSize:NSMakeSize(1., 1.)];
}

+ (NSImage *)VLCSidebarMovieImage
{
    return [[NSImage alloc] initWithSize:NSMakeSize(16, 16)];
}

+ (NSImage *)VLCSidebarMusicImage
{
    return [[NSImage alloc] initWithSize:NSMakeSize(16, 16)];
}

+ (void)quickLookPreviewForLocalPath:(NSString * __unused)path
                             withSize:(NSSize __unused)size
                    completionHandler:(void (^)(NSImage *image))completionHandler
{
    completionHandler(sQuickLookImage);
}

@end
