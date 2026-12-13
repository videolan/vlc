/*****************************************************************************
 * VLCMediaSource.m: MacOS X interface module
 *****************************************************************************
 * Copyright (C) 2019 VLC authors and VideoLAN
 *
 * Authors: Felix Paul Kühne <fkuehne # videolan -dot- org>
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

#import "VLCMediaSource.h"
#include <Foundation/Foundation.h>

#import "extensions/NSString+Helpers.h"
#import "library/VLCInputItem.h"
#import "library/VLCInputNode.h"

@interface VLCMediaSource ()
{
    BOOL _respondsToDiskChanges;
    vlc_preparser_t *_p_preparser;
    vlc_media_source_t *_p_mediaSource;
    vlc_media_tree_listener_id *_p_treeListenerID;
}
@end

NSString *VLCMediaSourceChildrenReset = @"VLCMediaSourceChildrenReset";
NSString *VLCMediaSourceChildrenAdded = @"VLCMediaSourceChildrenAdded";
NSString *VLCMediaSourceChildrenRemoved = @"VLCMediaSourceChildrenRemoved";
NSString *VLCMediaSourcePreparsingStarted = @"VLCMediaSourcePreparsingStarted";
NSString *VLCMediaSourcePreparsingEnded = @"VLCMediaSourcePreparsingEnded";
NSString * const VLCMediaSourceChildrenParentInputItemKey = @"VLCMediaSourceChildrenParentInputItemKey";
NSString * const VLCMediaSourcePreparseInputItemKey = @"VLCMediaSourcePreparseInputItemKey";
NSString * const VLCMediaSourcePreparseStatusKey = @"VLCMediaSourcePreparseStatusKey";

static void cb_children_reset(vlc_media_tree_t * __unused p_tree,
                              input_item_node_t *p_node,
                              void *p_data)
{
    VLCInputItem * const parentInputItem =
        [[VLCInputItem alloc] initWithInputItem:p_node->p_item];
    NSDictionary * const userInfo = parentInputItem == nil ? nil : @{
        VLCMediaSourceChildrenParentInputItemKey: parentInputItem
    };
    dispatch_async(dispatch_get_main_queue(), ^{
        VLCMediaSource *mediaSource = (__bridge VLCMediaSource *)p_data;
        [NSNotificationCenter.defaultCenter postNotificationName:VLCMediaSourceChildrenReset
                                                          object:mediaSource
                                                        userInfo:userInfo];
    });
}

static void cb_children_added(vlc_media_tree_t * __unused p_tree,
                              input_item_node_t *p_node,
                              input_item_node_t *const __unused p_children[],
                              size_t __unused count,
                              void *p_data)
{
    VLCInputItem * const parentInputItem =
        [[VLCInputItem alloc] initWithInputItem:p_node->p_item];
    NSDictionary * const userInfo = parentInputItem == nil ? nil : @{
        VLCMediaSourceChildrenParentInputItemKey: parentInputItem
    };
    dispatch_async(dispatch_get_main_queue(), ^{
        VLCMediaSource *mediaSource = (__bridge VLCMediaSource *)p_data;
        [NSNotificationCenter.defaultCenter postNotificationName:VLCMediaSourceChildrenAdded
                                                          object:mediaSource
                                                        userInfo:userInfo];
    });
}

static void cb_children_removed(vlc_media_tree_t * __unused p_tree,
                                input_item_node_t *p_node,
                                input_item_node_t *const __unused p_children[],
                                size_t __unused count,
                                void *p_data)
{
    VLCInputItem * const parentInputItem =
        [[VLCInputItem alloc] initWithInputItem:p_node->p_item];
    NSDictionary * const userInfo = parentInputItem == nil ? nil : @{
        VLCMediaSourceChildrenParentInputItemKey: parentInputItem
    };
    dispatch_async(dispatch_get_main_queue(), ^{
        VLCMediaSource *mediaSource = (__bridge VLCMediaSource *)p_data;
        [NSNotificationCenter.defaultCenter postNotificationName:VLCMediaSourceChildrenRemoved
                                                          object:mediaSource
                                                        userInfo:userInfo];
    });
}

static void cb_preparse_ended(vlc_media_tree_t * __unused p_tree,
                              input_item_node_t *p_node,
                              int status,
                              void *p_data)
{
    @autoreleasepool {
        VLCMediaSource * const mediaSource = (__bridge VLCMediaSource *)p_data;
        VLCInputItem * const inputItem = p_node->p_item == NULL
            ? nil
            : [[VLCInputItem alloc] initWithInputItem:p_node->p_item];
        NSDictionary * const userInfo = inputItem == nil
            ? @{ VLCMediaSourcePreparseStatusKey: @(status) }
            : @{ VLCMediaSourcePreparseInputItemKey: inputItem,
                 VLCMediaSourcePreparseStatusKey: @(status) };
        dispatch_async(dispatch_get_main_queue(), ^{
            [NSNotificationCenter.defaultCenter postNotificationName:VLCMediaSourcePreparsingEnded
                                                              object:mediaSource
                                                            userInfo:userInfo];
        });
    }
}

static const struct vlc_media_tree_callbacks treeCallbacks = {
    cb_children_reset,
    cb_children_added,
    cb_children_removed,
    cb_preparse_ended,
};

static const char *const localDevicesDescription = "My Machine";
static const char *const myFoldersDescription = "My Folders";
static const char *const remoteBrowseDescription = "Remote Browse";

#pragma mark - VLCMediaSource methods
@implementation VLCMediaSource

- (instancetype)initForLocalDevices:(vlc_preparser_t *)p_preparser
{
    self = [super init];
    if (self) {
        _respondsToDiskChanges = NO;
        _p_preparser = p_preparser;
        
        _p_mediaSource = malloc(sizeof(vlc_media_source_t));
        if (!_p_mediaSource) {
            return self;
        }
        
        _p_mediaSource->description = localDevicesDescription;
        _p_mediaSource->tree = vlc_media_tree_New();
        
        if (_p_mediaSource->tree == NULL) {
            free(_p_mediaSource);
            _p_mediaSource = NULL;
            return self;
        }
        
        _category = SD_CAT_MYCOMPUTER;
    }
    return self;
}

- (instancetype)initWithMediaSource:(vlc_media_source_t *)p_mediaSource
                       andPreparser:(vlc_preparser_t *)p_preparser
                        forCategory:(enum services_discovery_category_e)category
{
    self = [super init];
    if (self && p_mediaSource != NULL) {
        _respondsToDiskChanges = NO;
        _p_preparser = p_preparser;
        _p_mediaSource = p_mediaSource;
        vlc_media_source_Hold(_p_mediaSource);
        _p_treeListenerID = vlc_media_tree_AddListener(_p_mediaSource->tree,
                                                       &treeCallbacks,
                                                       (__bridge void *)self,
                                                       NO);
        _category = category;
        [NSNotificationCenter.defaultCenter addObserver:self
                                               selector:@selector(applicationWillTerminate:)
                                                   name:NSApplicationWillTerminateNotification
                                                 object:nil];
    }
    return self;
}

- (instancetype)initMyFoldersMediaSourceWithPreparser:(vlc_preparser_t *)p_preparser
{
    self = [super init];
    if (self) {
        _p_preparser = p_preparser;

         _p_mediaSource = malloc(sizeof(vlc_media_source_t));
        if (!_p_mediaSource) {
            return self;
        }

        _p_mediaSource->description = myFoldersDescription;
        _p_mediaSource->tree = vlc_media_tree_New();

        if (_p_mediaSource->tree == NULL) {
            free(_p_mediaSource);
            _p_mediaSource = NULL;
            return self;
        }

        _category = SD_CAT_MYCOMPUTER;

        NSFileManager * const fileManager = NSFileManager.defaultManager;

        void (^addIfNotEmpty)(NSArray<NSURL *> *directories) = ^(NSArray<NSURL *> *directories) {
            if (directories == nil || directories.count == 0) {
                return;
            }

            NSURL * const directory = directories.firstObject;
            const char * const directoryPath = directory.absoluteString.UTF8String;
            const char * const directoryDesc = directory.lastPathComponent.UTF8String;
            input_item_t * const directoryItem = input_item_NewExt(directoryPath,
                                                                   directoryDesc,
                                                                   0,
                                                                   ITEM_TYPE_DIRECTORY,
                                                                   ITEM_LOCAL);
            input_item_node_t * const directoryNode = input_item_node_Create(directoryItem);
            input_item_node_AppendNode(&(_p_mediaSource->tree->root), directoryNode);
            input_item_Release(directoryItem);
        };

        NSArray<NSURL *> * const documentUrls = [fileManager URLsForDirectory:NSDocumentDirectory
                                                                    inDomains:NSUserDomainMask];
        addIfNotEmpty(documentUrls);

        NSArray<NSURL *> * const desktopUrls = [fileManager URLsForDirectory:NSDesktopDirectory
                                                                   inDomains:NSUserDomainMask];
        addIfNotEmpty(desktopUrls);

        NSArray<NSURL *> * const downloadsUrls = [fileManager URLsForDirectory:NSDownloadsDirectory
                                                                     inDomains:NSUserDomainMask];
        addIfNotEmpty(downloadsUrls);

        NSArray<NSURL *> * const moviesUrls = [fileManager URLsForDirectory:NSMoviesDirectory
                                                                  inDomains:NSUserDomainMask];
        addIfNotEmpty(moviesUrls);

        NSArray<NSURL *> * const musicUrls = [fileManager URLsForDirectory:NSMusicDirectory
                                                                 inDomains:NSUserDomainMask];
        addIfNotEmpty(musicUrls);

        NSArray<NSURL *> * const picturesUrls = [fileManager URLsForDirectory:NSPicturesDirectory
                                                                    inDomains:NSUserDomainMask];
        addIfNotEmpty(picturesUrls);
    }
    return self;
}

- (instancetype)initWithFolderMrl:(NSString *)mrl
                     andPreparser:(vlc_preparser_t *)p_preparser
{
    self = [super init];
    if (self) {
        _p_preparser = p_preparser;

        NSURL * const directoryUrl = [NSURL URLWithString:mrl];
        const BOOL isFileUrl = directoryUrl.isFileURL;

         _p_mediaSource = malloc(sizeof(vlc_media_source_t));
        if (!_p_mediaSource) {
            return self;
        }

        if (isFileUrl) {
            _category = SD_CAT_MYCOMPUTER;
            _p_mediaSource->description = myFoldersDescription;
            _p_mediaSource->tree = vlc_media_tree_New();

            BOOL mrlTargetIsDirectory = NO;
            const BOOL mrlTargetExists = [NSFileManager.defaultManager
                                          fileExistsAtPath:directoryUrl.path
                                               isDirectory:&mrlTargetIsDirectory];
            if (!mrlTargetExists || !mrlTargetIsDirectory) {
                return nil;
            }
        } else {
            _category = SD_CAT_LAN;
            _p_mediaSource->description = remoteBrowseDescription;
            _p_mediaSource->tree = vlc_media_tree_New();
        }

        if (_p_mediaSource->tree == NULL) {
            free(_p_mediaSource);
            _p_mediaSource = NULL;
            return self;
        }

        const char * const directoryPath = mrl.UTF8String;
        const char * const directoryDesc = mrl.lastPathComponent.UTF8String;
        input_item_t * const directoryItem = input_item_NewExt(directoryPath,
                                                               directoryDesc,
                                                               0,
                                                               ITEM_TYPE_DIRECTORY,
                                                               isFileUrl ? ITEM_LOCAL : ITEM_NET);

        if (isFileUrl) {
            // vlc_media_tree_New already initialised root with empty children;
            // just set the root item directly.
            _p_mediaSource->tree->root.p_item = directoryItem;
        } else {
            input_item_node_t * const directoryNode = input_item_node_Create(directoryItem);
            input_item_node_AppendNode(&_p_mediaSource->tree->root, directoryNode);
            input_item_Release(directoryItem);
            _p_treeListenerID = vlc_media_tree_AddListener(_p_mediaSource->tree,
                                                           &treeCallbacks,
                                                           (__bridge void *)self,
                                                           NO);
        }
    }
    return self;
}

- (void)applicationWillTerminate:(NSNotification *)notification
{
    if (_p_mediaSource != NULL) {
        if (_p_treeListenerID) {
            vlc_media_tree_RemoveListener(_p_mediaSource->tree,
                                          _p_treeListenerID);
            _p_treeListenerID = NULL;
        }
        vlc_media_source_Release(_p_mediaSource);
        _p_mediaSource = NULL;
    }
}

- (void)dealloc
{
    if (_p_mediaSource != NULL) {
        if (_p_treeListenerID) {
            vlc_media_tree_RemoveListener(_p_mediaSource->tree,
                                          _p_treeListenerID);
        }
        if (_p_mediaSource->description == localDevicesDescription || _p_mediaSource->description == myFoldersDescription) {
            _p_mediaSource->description = NULL;

            if (_p_mediaSource->tree->root.p_item != NULL) {
                input_item_Release(_p_mediaSource->tree->root.p_item);
                _p_mediaSource->tree->root.p_item = NULL;
            }
            vlc_media_tree_Release(_p_mediaSource->tree);
            free(_p_mediaSource);
            _p_mediaSource = NULL;
        } else if (_p_mediaSource->description == remoteBrowseDescription) {
            _p_mediaSource->description = NULL;
            vlc_media_tree_Release(_p_mediaSource->tree);
            free(_p_mediaSource);
            _p_mediaSource = NULL;
        } else {
            vlc_media_source_Release(_p_mediaSource);
        }
    }
    if (_respondsToDiskChanges) {
        [NSWorkspace.sharedWorkspace.notificationCenter removeObserver:self];
    }
}

- (NSError *)preparseInputNodeWithinTree:(VLCInputNode *)inputNode
{
    NSParameterAssert(inputNode != nil);

    if (_p_mediaSource->description == localDevicesDescription) {
        [self generateLocalDevicesTree];
    }

    if (inputNode.inputItem == nil) {
        return nil;
    }

    NSDictionary * const preparseUserInfo = @{
        VLCMediaSourcePreparseInputItemKey: inputNode.inputItem
    };
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSNotificationCenter.defaultCenter postNotificationName:VLCMediaSourcePreparsingStarted
                                                          object:self
                                                        userInfo:preparseUserInfo];
    });

    const enum input_item_type_e inputType = inputNode.inputItem.inputType;
    if ((inputType == ITEM_TYPE_DIRECTORY || inputType == ITEM_TYPE_DISC) &&
        [inputNode.inputItem.MRL hasPrefix:@"file://"]) {
        NSURL *dirUrl = [NSURL URLWithString:inputNode.inputItem.MRL];
        return [self generateChildNodesForDirectoryNode:inputNode withUrl:dirUrl];
    }

    vlc_preparser_req * const request =
        vlc_media_tree_Preparse(_p_mediaSource->tree,
                                _p_preparser,
                                inputNode.inputItem.vlcInputItem);
    if (request == NULL) {
        NSDictionary * const failedPreparseUserInfo = @{
            VLCMediaSourcePreparseInputItemKey: inputNode.inputItem,
            VLCMediaSourcePreparseStatusKey: @(VLC_ENOMEM)
        };
        dispatch_async(dispatch_get_main_queue(), ^{
            [NSNotificationCenter.defaultCenter postNotificationName:VLCMediaSourcePreparsingEnded
                                                              object:self
                                                            userInfo:failedPreparseUserInfo];
        });
        return [NSError errorWithDomain:NSPOSIXErrorDomain code:ENOMEM userInfo:nil];
    }
    vlc_preparser_req_Release(request);
    return nil;
}

- (nullable NSNumber *)childCountForInputNode:(VLCInputNode * const __unused)inputNode
                                        error:(NSError * _Nullable * _Nullable)error
{
    if (error != NULL) {
        *error = nil;
    }
    return nil;
}

- (nullable id<VLCMediaSourceNodeObservation>)observeInputNode:(VLCInputNode *const __unused)inputNode
                                                      onChange:(void (^const __unused)(VLCMediaSourceNodeChange change))changeHandler
{
    return nil;
}

- (void)clearChildNodesForNode:(nonnull input_item_node_t*)inputNode
{
    NSAssert(inputNode != NULL, @"Could not clear child nodes for input node as node is null");

    while(inputNode->i_children > 0) {
        input_item_node_t *childNode = inputNode->pp_children[0];
        input_item_node_RemoveNode(inputNode, childNode);
        input_item_node_Delete(childNode);
    }
}

- (void)generateLocalDevicesTree
{
    if (_p_mediaSource->tree->root.i_children > 0) {
        return;
    }
    
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_BACKGROUND, 0), ^{
        NSArray<NSURL *> *mountedVolumesUrls = [[NSFileManager defaultManager]
                                                mountedVolumeURLsIncludingResourceValuesForKeys:@[NSURLVolumeIsEjectableKey, NSURLVolumeIsRemovableKey]
                                                                                        options:NSVolumeEnumerationSkipHiddenVolumes];
        
        NSURL *homeDirectoryURL = [NSURL fileURLWithPath:NSHomeDirectoryForUser(NSUserName())];
        NSString *homeDirectoryDescription = [NSString stringWithFormat:@"%@'s home", NSUserName()];
        
        if (homeDirectoryURL) {
            input_item_t *homeDirItem = input_item_NewExt(homeDirectoryURL.absoluteString.UTF8String, homeDirectoryDescription.UTF8String, 0, ITEM_TYPE_DIRECTORY, ITEM_LOCAL);
            if (homeDirItem != NULL) {
                input_item_node_t *homeDirNode = input_item_node_Create(homeDirItem);
                if (homeDirNode) {
                    input_item_node_AppendNode(&(self->_p_mediaSource->tree->root), homeDirNode);
                }
                input_item_Release(homeDirItem);
                homeDirItem = NULL;
            }
        }
        
        for (NSURL *url in mountedVolumesUrls) {
            NSNumber *isVolume;
            NSNumber *isEjectable;
            NSNumber *isInternal;
            NSNumber *isLocal;

            NSString *localizedDescription;

            BOOL const getKeyResult = [url getResourceValue:&isVolume forKey:NSURLIsVolumeKey error:nil];
            if (unlikely(!getKeyResult || !isVolume.boolValue)) {
                continue;
            }

            [url getResourceValue:&isEjectable forKey:NSURLVolumeIsEjectableKey error:nil];
            [url getResourceValue:&isInternal forKey:NSURLVolumeIsInternalKey error:nil];
            [url getResourceValue:&isLocal forKey:NSURLVolumeIsLocalKey error:nil];
            [url getResourceValue:&localizedDescription forKey:NSURLVolumeLocalizedNameKey error:nil];
            
            const enum input_item_type_e inputType = isEjectable.boolValue ? ITEM_TYPE_DISC : ITEM_TYPE_DIRECTORY;
            const enum input_item_net_type netType = isLocal.boolValue ? ITEM_LOCAL : ITEM_NET;
            
            input_item_t *urlInputItem = input_item_NewExt(url.absoluteString.UTF8String, localizedDescription.UTF8String, 0, inputType, netType);
            if (urlInputItem != NULL) {
                input_item_node_t *urlNode = input_item_node_Create(urlInputItem);
                if (urlNode) {
                    input_item_node_AppendNode(&(self->_p_mediaSource->tree->root), urlNode);
                }
                input_item_Release(urlInputItem);
                urlInputItem = NULL;
            }
        }
        
        dispatch_async(dispatch_get_main_queue(), ^{
            [NSNotificationCenter.defaultCenter postNotificationName:VLCMediaSourceChildrenReset object:self];
            
            if (!self->_respondsToDiskChanges) {
                // We register the notifications here, as they are retrieved from the OS.
                // We need to avoid receiving a notification while the array is still being populated.
                NSNotificationCenter *workspaceNotificationCenter = NSWorkspace.sharedWorkspace.notificationCenter;
                [workspaceNotificationCenter addObserver:self
                                                selector:@selector(volumeIsMounted:)
                                                    name:NSWorkspaceDidMountNotification
                                                  object:nil];
                [workspaceNotificationCenter addObserver:self
                                                selector:@selector(volumeIsUnmounted:)
                                                    name:NSWorkspaceWillUnmountNotification
                                                  object:nil];
                
                self->_respondsToDiskChanges = YES;
            }
        });
    });
}

- (NSError *)generateChildNodesForDirectoryNode:(VLCInputNode *)directoryInputNode
                                        withUrl:(NSURL *)directoryUrl
{
    NSParameterAssert(directoryInputNode != NULL && directoryUrl != nil);
    [directoryInputNode clearChildrenCache];
    input_item_node_t * const directoryNode = directoryInputNode.vlcInputItemNode;

    @synchronized (self) {
        if (self.willStartGeneratingChildNodesForNodeHandler) {
            self.willStartGeneratingChildNodesForNodeHandler(directoryNode);
        }

        // Clear pre-existing child nodes
        while (directoryNode->i_children > 0) {
            input_item_node_t * const childNode = directoryNode->pp_children[0];
            input_item_node_RemoveNode(directoryNode, childNode);
            input_item_node_Delete(childNode);
        }

        NSError *error;
        const NSDirectoryEnumerationOptions options =
            NSDirectoryEnumerationSkipsHiddenFiles | NSDirectoryEnumerationSkipsSubdirectoryDescendants;
        NSArray<NSURLResourceKey> * const keys = @[NSURLIsDirectoryKey];
        NSArray<NSURL *> *children =
            [NSFileManager.defaultManager contentsOfDirectoryAtURL:directoryUrl
                                        includingPropertiesForKeys:keys
                                                        options:options
                                                            error:&error];

        if (error) {
            NSLog(@"Failed to get directories: %@.", error);
            if (self.didFinishGeneratingChildNodesForNodeHandler) {
                self.didFinishGeneratingChildNodesForNodeHandler(directoryNode);
            }
            NSDictionary * const userInfo = @{
                VLCMediaSourcePreparseInputItemKey: directoryInputNode.inputItem,
                VLCMediaSourcePreparseStatusKey: @(VLC_EGENERIC)
            };
            dispatch_async(dispatch_get_main_queue(), ^{
                [NSNotificationCenter.defaultCenter postNotificationName:VLCMediaSourcePreparsingEnded
                                                                  object:self
                                                                userInfo:userInfo];
            });
            return error;
        }

        children = [children sortedArrayUsingComparator:^NSComparisonResult(NSURL *url1, NSURL *url2) {
            NSNumber *isDirectory1 = nil;
            NSNumber *isDirectory2 = nil;
            [url1 getResourceValue:&isDirectory1 forKey:NSURLIsDirectoryKey error:NULL];
            [url2 getResourceValue:&isDirectory2 forKey:NSURLIsDirectoryKey error:NULL];

            if (isDirectory1.boolValue && !isDirectory2.boolValue) {
                return NSOrderedAscending;
            } else if (!isDirectory1.boolValue && isDirectory2.boolValue) {
                return NSOrderedDescending;
            }

            return [url1.lastPathComponent compare:url2.lastPathComponent
                                        options:NSCaseInsensitiveSearch];
        }];

        for (NSURL * const url in children) {
            NSNumber *isDirectory;
            NSNumber *isVolume;
            NSNumber *isEjectable;
            NSNumber *isInternal;
            NSNumber *isLocal;

            [url getResourceValue:&isDirectory forKey:NSURLIsDirectoryKey error:nil];
            [url getResourceValue:&isVolume forKey:NSURLIsVolumeKey error:nil];
            [url getResourceValue:&isEjectable forKey:NSURLVolumeIsEjectableKey error:nil];
            [url getResourceValue:&isInternal forKey:NSURLVolumeIsInternalKey error:nil];
            [url getResourceValue:&isLocal forKey:NSURLVolumeIsLocalKey error:nil];
            
            const enum input_item_type_e inputType = isDirectory.boolValue ? (isVolume.boolValue && isEjectable.boolValue) ? ITEM_TYPE_DISC : ITEM_TYPE_DIRECTORY : ITEM_TYPE_FILE;
            const enum input_item_net_type netType = isLocal.boolValue ? ITEM_LOCAL : ITEM_NET;

            const char * const psz_filename = url.absoluteString.UTF8String;
            const char * const psz_name = url.lastPathComponent.UTF8String;
            
            input_item_t *urlInputItem = input_item_NewExt(psz_filename, psz_name, 0, inputType, netType);
            if (urlInputItem != NULL && (inputType != ITEM_TYPE_FILE || input_item_Playable(psz_filename))) {
                input_item_node_t * const urlNode = input_item_node_Create(urlInputItem);
                if (urlNode) {
                    input_item_node_AppendNode(directoryNode, urlNode);
                }
                input_item_Release(urlInputItem);
                urlInputItem = NULL;
            }
        }

        if (self.didFinishGeneratingChildNodesForNodeHandler) {
            self.didFinishGeneratingChildNodesForNodeHandler(directoryNode);
        }
        NSDictionary * const userInfo = @{
            VLCMediaSourcePreparseInputItemKey: directoryInputNode.inputItem,
            VLCMediaSourcePreparseStatusKey: @(VLC_SUCCESS)
        };
        dispatch_async(dispatch_get_main_queue(), ^{
            [NSNotificationCenter.defaultCenter postNotificationName:VLCMediaSourcePreparsingEnded
                                                              object:self
                                                            userInfo:userInfo];
        });
    }

    return nil;
}

- (NSString *)mediaSourceDescription
{
    if (_p_mediaSource != NULL) {
        return toNSStr(_p_mediaSource->description);
    }
    return @"";
}

- (NSString *)description
{
    return [NSString stringWithFormat:@"%@ — %@", NSStringFromClass([self class]), self.mediaSourceDescription];
}

- (VLCInputNode *)rootNode
{
    if (_p_mediaSource == NULL) {
        return nil;
    }

    VLCInputNode *inputNode = nil;
    if (_p_mediaSource->description == localDevicesDescription || _p_mediaSource->description == myFoldersDescription) {
        // Since it is a manually constructed tree, we skip the locking
        inputNode = [[VLCInputNode alloc] initWithInputNode:&_p_mediaSource->tree->root];
    } else {
        vlc_media_tree_Lock(_p_mediaSource->tree);
        inputNode = [[VLCInputNode alloc] initWithInputNode:&_p_mediaSource->tree->root];
        vlc_media_tree_Unlock(_p_mediaSource->tree);
    }
    return inputNode;
}

- (NSString *)categoryDescription
{
    switch (self.category) {
        case SD_CAT_DEVICES:
            return _NS("Devices");
        case SD_CAT_LAN:
            return _NS("LAN");
        case SD_CAT_INTERNET:
            return _NS("Internet");
        case SD_CAT_MYCOMPUTER:
            return _NS("My Computer");
        default:
            return @"";
    }
}

#pragma mark - Local Media Items Methods
- (void)volumeIsMounted:(NSNotification *)aNotification
{
    NSURL *mountedUrl = [aNotification.userInfo valueForKey:NSWorkspaceVolumeURLKey];
    if (mountedUrl == nil) {
        return;
    }
        
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_BACKGROUND, 0), ^{
        
        NSNumber *isEjectable;
        NSNumber *isLocal;
        NSString *localizedDescription;

        [mountedUrl getResourceValue:&isEjectable forKey:NSURLVolumeIsEjectableKey error:nil];
        [mountedUrl getResourceValue:&isLocal forKey:NSURLVolumeIsLocalKey error:nil];
        [mountedUrl getResourceValue:&localizedDescription forKey:NSURLVolumeLocalizedNameKey error:nil];

        enum input_item_type_e const inputType = isEjectable.boolValue ? ITEM_TYPE_DISC : ITEM_TYPE_DIRECTORY;
        enum input_item_net_type const netType = isLocal.boolValue ? ITEM_LOCAL : ITEM_NET;
        
        input_item_t *urlInputItem = input_item_NewExt(mountedUrl.absoluteString.UTF8String, localizedDescription.UTF8String, 0, inputType, netType);
        if (urlInputItem != NULL) {
            input_item_node_t *urlNode = input_item_node_Create(urlInputItem);
            if (urlNode) {
                input_item_node_AppendNode(&(self->_p_mediaSource->tree->root), urlNode);
            }
            input_item_Release(urlInputItem);
            urlInputItem = NULL;
        }
        
        dispatch_async(dispatch_get_main_queue(), ^{
            [NSNotificationCenter.defaultCenter postNotificationName:VLCMediaSourceChildrenAdded
                                                                object:self];
        });
    });
}

- (void)volumeIsUnmounted:(NSNotification *)aNotification
{
    NSURL *unmountedUrl = [aNotification.userInfo valueForKey:NSWorkspaceVolumeURLKey];
    if (unmountedUrl == nil) {
        return;
    }
        
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_BACKGROUND, 0), ^{
        
        const char *const urlString = unmountedUrl.absoluteString.UTF8String;
        
        input_item_node_t *nodeToRemove = NULL;
        input_item_node_t **childrenNodes = self->_p_mediaSource->tree->root.pp_children;
        
        if (childrenNodes == NULL) {
            return;
        }
        
        for (int i = 0; i < self->_p_mediaSource->tree->root.i_children; ++i) {
            input_item_node_t *childNode = childrenNodes[i];
            if (childNode->p_item == NULL) {
                continue;
            }
            if (strcmp(urlString, childNode->p_item->psz_uri) == 0) {
                nodeToRemove = childNode;
                break;
            }
        }
        
        if (nodeToRemove == NULL) {
            return;
        }
        
        input_item_node_RemoveNode(&(self->_p_mediaSource->tree->root), nodeToRemove);
        input_item_node_Delete(nodeToRemove);
        
        dispatch_async(dispatch_get_main_queue(), ^{
            [NSNotificationCenter.defaultCenter postNotificationName:VLCMediaSourceChildrenRemoved
                                                                object:self];
        });
        
    });
}

@end
