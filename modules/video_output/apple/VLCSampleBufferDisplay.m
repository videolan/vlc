/*****************************************************************************
 * VLCSampleBufferDisplay.m: video output display using
 * AVSampleBufferDisplayLayer on all Apple platforms
 *****************************************************************************
 * Copyright (C) 2023-2026 VLC authors and VideoLAN
 *
 * Authors: Maxime Chapelet <umxprime at videolabs dot io>
 *
 *
 * This program is free software; you can redistribute it and/or modify it
 * under the terms of the GNU Lesser General Public License as published by
 * the Free Software Foundation; either version 2.1 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
 * GNU Lesser General Public License for more details.
 *
 * You should have received a copy of the GNU Lesser General Public License
 * along with this program; if not, write to the Free Software Foundation,
 * Inc., 51 Franklin Street, Fifth Floor, Boston MA 02110-1301, USA.
 *****************************************************************************/

#ifdef HAVE_CONFIG_H
# include "config.h"
#endif

#include <stdatomic.h>

#include <vlc_common.h>
#include <vlc_filter.h>
#include <vlc_plugin.h>
#include <vlc_vout_display.h>
#include <vlc_modules.h>

#import "VLCDrawable.h"

#import <AVFoundation/AVFoundation.h>
#import <AVKit/AVKit.h>
#import <CoreImage/CoreImage.h>

#include "../../codec/vt_utils.h"
#include "vlc_pip_controller.h"

#import <VideoToolbox/VideoToolbox.h>

#if __is_target_os(ios)
#define IS_VT_ROTATION_API_AVAILABLE __IPHONE_OS_VERSION_MAX_ALLOWED >= 160000
#define IS_CA_EDR_API_AVAILABLE __IPHONE_OS_VERSION_MAX_ALLOWED >= 170000
#define IS_CA_DYNAMIC_RANGE_API_AVAILABLE __IPHONE_OS_VERSION_MAX_ALLOWED >= 260000
#elif __is_target_os(macos)
#define IS_VT_ROTATION_API_AVAILABLE __MAC_OS_X_VERSION_MAX_ALLOWED >= 130000
#define IS_CA_EDR_API_AVAILABLE __MAC_OS_X_VERSION_MAX_ALLOWED >= 140000
#define IS_CA_DYNAMIC_RANGE_API_AVAILABLE __MAC_OS_X_VERSION_MAX_ALLOWED >= 260000
#elif __is_target_os(tvos)
#define IS_VT_ROTATION_API_AVAILABLE __TV_OS_VERSION_MAX_ALLOWED >= 160000
#define IS_CA_EDR_API_AVAILABLE 0
#define IS_CA_DYNAMIC_RANGE_API_AVAILABLE __TV_OS_VERSION_MAX_ALLOWED >= 260000
#elif __is_target_os(visionos)
#define IS_VT_ROTATION_API_AVAILABLE __VISION_OS_VERSION_MAX_ALLOWED >= 10000
#define IS_CA_EDR_API_AVAILABLE 1
#define IS_CA_DYNAMIC_RANGE_API_AVAILABLE __VISION_OS_VERSION_MAX_ALLOWED >= 260000
#endif

typedef NS_ENUM(NSUInteger, VLCSampleBufferPixelRotation) {
    kVLCSampleBufferPixelRotation_0 = 0,
    kVLCSampleBufferPixelRotation_90CW,
    kVLCSampleBufferPixelRotation_180,
    kVLCSampleBufferPixelRotation_90CCW,
};

typedef NS_ENUM(NSUInteger, VLCSampleBufferPixelFlip) {
    kVLCSampleBufferPixelFlip_None = 0,
    kVLCSampleBufferPixelFlip_H = 1 << 0,
    kVLCSampleBufferPixelFlip_V = 1 << 1,
};

#pragma mark - VLCPixelBufferProvider

@interface VLCPixelBufferProvider : NSObject
- (CVPixelBufferRef)provideFromBuffer:(CVPixelBufferRef)pixelBuffer
                                width:(uint32_t)width
                               height:(uint32_t)height;
@end

@implementation VLCPixelBufferProvider
{
    CVPixelBufferPoolRef _pool;
}

- (BOOL)_validatePoolWithBuffer:(CVPixelBufferRef)pixelBuffer
                          width:(uint32_t)width
                         height:(uint32_t)height
{
    if (!_pool)
        return NO;

    uint32_t poolWidth, poolHeight, poolPixelFormat;
    uint32_t bufferPixelFormat = (uint32_t)CVPixelBufferGetPixelFormatType(pixelBuffer);

    CFDictionaryRef poolAttr = CVPixelBufferPoolGetPixelBufferAttributes(_pool);
    if (!poolAttr) {
        return NO;
    }
    CFTypeRef value;
    value = CFDictionaryGetValue(poolAttr, kCVPixelBufferWidthKey);
    if (!value || CFGetTypeID(value) != CFNumberGetTypeID()
        || !CFNumberGetValue(value, kCFNumberIntType, &poolWidth)
        || poolWidth != width)
    {
        return NO;
    }

    value = CFDictionaryGetValue(poolAttr, kCVPixelBufferHeightKey);
    if (!value || CFGetTypeID(value) != CFNumberGetTypeID()
        || !CFNumberGetValue(value, kCFNumberIntType, &poolHeight)
        || poolHeight != height)
    {
        return NO;
    }

    value = CFDictionaryGetValue(poolAttr, kCVPixelBufferPixelFormatTypeKey);
    if (!value || CFGetTypeID(value) != CFNumberGetTypeID()
        || !CFNumberGetValue(value, kCFNumberIntType, &poolPixelFormat)
        || poolPixelFormat != bufferPixelFormat)
    {
        return NO;
    }

    return YES;
}

- (CVPixelBufferRef)provideFromBuffer:(CVPixelBufferRef)pixelBuffer
                                width:(uint32_t)width
                               height:(uint32_t)height
{
    if (![self _validatePoolWithBuffer:pixelBuffer width:width height:height]) {
        CVPixelBufferPoolRelease(_pool);
        _pool = NULL;
    }

    if (!_pool) {
        CFTypeRef keys[] = {
            kCVPixelBufferPixelFormatTypeKey,
            kCVPixelBufferWidthKey,
            kCVPixelBufferHeightKey,
            kCVPixelBufferIOSurfacePropertiesKey,
            kCVPixelBufferMetalCompatibilityKey,
#if TARGET_OS_OSX
            kCVPixelBufferOpenGLCompatibilityKey,
#elif !defined(TARGET_OS_VISION) || !TARGET_OS_VISION
            kCVPixelBufferOpenGLESCompatibilityKey,
#endif
        };

        CFTypeRef values[] = {
            (__bridge CFNumberRef)(@(CVPixelBufferGetPixelFormatType(pixelBuffer))),
            (__bridge CFNumberRef)(@(width)),
            (__bridge CFNumberRef)(@(height)),
            (__bridge CFDictionaryRef)@{},
            kCFBooleanTrue,
#if !defined(TARGET_OS_VISION) || !TARGET_OS_VISION
            kCFBooleanTrue
#endif
        };
        _Static_assert(ARRAY_SIZE(keys) == ARRAY_SIZE(values),
            "Mismatch between keys and values array sizes");

        CFDictionaryRef poolAttr = CFDictionaryCreate(NULL, keys, values, ARRAY_SIZE(keys), &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);

        OSStatus status = CVPixelBufferPoolCreate(NULL, NULL, poolAttr, &_pool);
        CFRelease(poolAttr);
        if (status != noErr) {
            _pool = NULL;
            return NULL;
        }
    }

    CVPixelBufferRef providedBuffer;
    OSStatus status = CVPixelBufferPoolCreatePixelBuffer(NULL, _pool, &providedBuffer);
    if (status != noErr) {
        return NULL;
    }
    CFDictionaryRef attachments;
    if (@available(iOS 15.0, tvOS 15.0, macOS 12.0, *)) {
        attachments = CVBufferCopyAttachments(pixelBuffer, kCVAttachmentMode_ShouldPropagate);
    } else {
        attachments = CVBufferGetAttachments(pixelBuffer, kCVAttachmentMode_ShouldPropagate);
    }
    if (attachments) {
        CVBufferSetAttachments(providedBuffer, attachments, kCVAttachmentMode_ShouldPropagate);
        if (@available(iOS 15.0, tvOS 15.0, macOS 12.0, *)) {
            CFRelease(attachments);
        }
    }
    return providedBuffer;
}

- (void)dealloc
{
    CVPixelBufferPoolRelease(_pool);
}
@end

#pragma mark - VLCPixelBufferRotationContext

@protocol VLCPixelBufferRotationContext
@property(nonatomic) VLCSampleBufferPixelRotation rotation;
@property(nonatomic) VLCSampleBufferPixelFlip flip;
- (CVPixelBufferRef)rotate:(CVPixelBufferRef)pixelBuffer;
@end

#pragma mark - VLCPixelBufferRotationContextVT

#if IS_VT_ROTATION_API_AVAILABLE
API_AVAILABLE(ios(16.0), tvos(16.0), macosx(13.0))
@interface VLCPixelBufferRotationContextVT : NSObject <VLCPixelBufferRotationContext>

@end

@implementation VLCPixelBufferRotationContextVT
{
    VLCPixelBufferProvider *_bufferProvider;
    VTPixelRotationSessionRef _rotationSession;
}

@synthesize rotation = _rotation, flip = _flip;

- (instancetype)init
{
    self = [super init];
    if (self) {
        if (@available(iOS 16.0, tvOS 16.0, macOS 13.0, *)) {
            OSStatus status = VTPixelRotationSessionCreate(NULL, &_rotationSession);
            if (status != noErr)
                return nil;
        } else {
            return nil;
        }
    }
    return self;
}

- (void)setRotation:(VLCSampleBufferPixelRotation)rotation {
    if (_rotation == rotation)
        return;
    _rotation = rotation;
    switch (rotation) {
        case kVLCSampleBufferPixelRotation_90CW:
            VTSessionSetProperty(_rotationSession, kVTPixelRotationPropertyKey_Rotation, kVTRotation_CW90);
            break;
        case kVLCSampleBufferPixelRotation_180:
            VTSessionSetProperty(_rotationSession, kVTPixelRotationPropertyKey_Rotation, kVTRotation_180);
            break;
        case kVLCSampleBufferPixelRotation_90CCW:
            VTSessionSetProperty(_rotationSession, kVTPixelRotationPropertyKey_Rotation, kVTRotation_CCW90);
            break;
        case kVLCSampleBufferPixelRotation_0:
        default:
            VTSessionSetProperty(_rotationSession, kVTPixelRotationPropertyKey_Rotation, kVTRotation_0);
            break;
    }
}

- (void)setFlip:(VLCSampleBufferPixelFlip)flip {
    if (_flip == flip)
        return;
    _flip = flip;
    VTSessionSetProperty(_rotationSession, kVTPixelRotationPropertyKey_FlipHorizontalOrientation, flip & kVLCSampleBufferPixelFlip_H ? kCFBooleanTrue : kCFBooleanFalse);
    VTSessionSetProperty(_rotationSession, kVTPixelRotationPropertyKey_FlipVerticalOrientation, flip & kVLCSampleBufferPixelFlip_V ? kCFBooleanTrue : kCFBooleanFalse);
}

- (CVPixelBufferRef)rotate:(CVPixelBufferRef)pixelBuffer {
    if (!_bufferProvider)
        _bufferProvider = [VLCPixelBufferProvider new];

    bool swapsDimensions = _rotation == kVLCSampleBufferPixelRotation_90CW || _rotation == kVLCSampleBufferPixelRotation_90CCW;
    uint32_t sourceWidth = (uint32_t)CVPixelBufferGetWidth(pixelBuffer);
    uint32_t sourceHeight = (uint32_t)CVPixelBufferGetHeight(pixelBuffer);

    CVPixelBufferRef rotated;
    rotated = [_bufferProvider provideFromBuffer:pixelBuffer
                                           width:swapsDimensions ? sourceHeight : sourceWidth
                                          height:swapsDimensions ? sourceWidth : sourceHeight];
    if (!rotated)
        return NULL;

    OSStatus status = VTPixelRotationSessionRotateImage(_rotationSession, pixelBuffer, rotated);
    if (status != noErr) {
        CFRelease(rotated);
        return NULL;
    }

    return rotated;
}

- (void)dealloc
{
    if (_rotationSession) {
        VTPixelRotationSessionInvalidate(_rotationSession);
        CFRelease(_rotationSession);
    }
}

@end

#endif // IS_VT_ROTATION_API_AVAILABLE

#pragma mark - VLCPixelBufferRotationContextCI

@interface VLCPixelBufferRotationContextCI : NSObject <VLCPixelBufferRotationContext>

@end

@implementation VLCPixelBufferRotationContextCI
{
    VLCPixelBufferProvider *_bufferProvider;
    CIContext *_rotationContext;
    CGImagePropertyOrientation _orientation;
}

@synthesize rotation = _rotation, flip = _flip;

- (instancetype)init
{
    self = [super init];
    if (self) {
        _rotationContext = [[CIContext alloc] initWithOptions:nil];
        if (!_rotationContext)
            return nil;
    }
    return self;
}

- (void)_updateOrientation {
    switch (_rotation) {
        case kVLCSampleBufferPixelRotation_90CW:
        {
            if (_flip == kVLCSampleBufferPixelFlip_None)
                _orientation = kCGImagePropertyOrientationRight;
            if (_flip == kVLCSampleBufferPixelFlip_H)
                _orientation = kCGImagePropertyOrientationLeftMirrored;
            if (_flip == kVLCSampleBufferPixelFlip_V)
                _orientation = kCGImagePropertyOrientationRightMirrored;
            if (_flip == (kVLCSampleBufferPixelFlip_H | kVLCSampleBufferPixelFlip_V))
                _orientation = kCGImagePropertyOrientationLeft;
            break;
        }
        case kVLCSampleBufferPixelRotation_180:
        {
            if (_flip == kVLCSampleBufferPixelFlip_None)
                _orientation = kCGImagePropertyOrientationDown;
            if (_flip == kVLCSampleBufferPixelFlip_H)
                _orientation = kCGImagePropertyOrientationDownMirrored;
            if (_flip == kVLCSampleBufferPixelFlip_V)
                _orientation = kCGImagePropertyOrientationUpMirrored;
            if (_flip == (kVLCSampleBufferPixelFlip_H | kVLCSampleBufferPixelFlip_V))
                _orientation = kCGImagePropertyOrientationUp;
            break;
        }
        case kVLCSampleBufferPixelRotation_90CCW:
        {
            if (_flip == kVLCSampleBufferPixelFlip_None)
                _orientation = kCGImagePropertyOrientationLeft;
            if (_flip == kVLCSampleBufferPixelFlip_H)
                _orientation = kCGImagePropertyOrientationRightMirrored;
            if (_flip == kVLCSampleBufferPixelFlip_V)
                _orientation = kCGImagePropertyOrientationLeftMirrored;
            if (_flip == (kVLCSampleBufferPixelFlip_H | kVLCSampleBufferPixelFlip_V))
                _orientation = kCGImagePropertyOrientationRight;
            break;
        }
        case kVLCSampleBufferPixelRotation_0:
        default:
        {
            if (_flip == kVLCSampleBufferPixelFlip_None)
                _orientation = kCGImagePropertyOrientationUp;
            if (_flip == kVLCSampleBufferPixelFlip_H)
                _orientation = kCGImagePropertyOrientationUpMirrored;
            if (_flip == kVLCSampleBufferPixelFlip_V)
                _orientation = kCGImagePropertyOrientationDownMirrored;
            if (_flip == (kVLCSampleBufferPixelFlip_H | kVLCSampleBufferPixelFlip_V))
                _orientation = kCGImagePropertyOrientationDown;
            break;
        }
    }
}

- (void)setRotation:(VLCSampleBufferPixelRotation)rotation {
    if (_rotation == rotation)
        return;
    _rotation = rotation;
    [self _updateOrientation];
}

- (void)setFlip:(VLCSampleBufferPixelFlip)flip {
    if (_flip == flip)
        return;
    _flip = flip;
    [self _updateOrientation];
}

- (CVPixelBufferRef)rotate:(CVPixelBufferRef)pixelBuffer {
    if (!_bufferProvider)
        _bufferProvider = [VLCPixelBufferProvider new];

    bool swapsDimensions = _rotation == kVLCSampleBufferPixelRotation_90CW || _rotation == kVLCSampleBufferPixelRotation_90CCW;
    uint32_t sourceWidth = (uint32_t)CVPixelBufferGetWidth(pixelBuffer);
    uint32_t sourceHeight = (uint32_t)CVPixelBufferGetHeight(pixelBuffer);

    CVPixelBufferRef rotated;
    rotated = [_bufferProvider provideFromBuffer:pixelBuffer
                                           width:swapsDimensions ? sourceHeight : sourceWidth
                                          height:swapsDimensions ? sourceWidth : sourceHeight];
    if (!rotated)
        return NULL;

    CIImage *image = [[CIImage alloc] initWithCVPixelBuffer:pixelBuffer];
    image = [image imageByApplyingOrientation:_orientation];
    [_rotationContext render:image toCVPixelBuffer:rotated];

    return rotated;
}

@end

static vlc_decoder_device * CVPXHoldDecoderDevice(vlc_object_t *o, void *sys)
{
    VLC_UNUSED(o);
    vout_display_t *vd = sys;
    vlc_decoder_device *device =
        vlc_decoder_device_Create(VLC_OBJECT(vd), vd->cfg->window);
    static const struct vlc_decoder_device_operations ops =
    {
        NULL,
    };
    device->ops = &ops;
    device->type = VLC_DECODER_DEVICE_VIDEOTOOLBOX;
    return device;
}

static filter_t *
CreateCVPXConverter(vout_display_t *vd, const video_format_t *fmt)
{
    filter_t *converter = vlc_object_create(vd, sizeof(filter_t));
    if (!converter)
        return NULL;

    static const struct filter_video_callbacks cbs =
    {
        .buffer_new = NULL,
        .hold_device = CVPXHoldDecoderDevice,
    };
    converter->owner.video = &cbs;
    converter->owner.sys = vd;

    es_format_InitFromVideo(&converter->fmt_in, fmt);
    es_format_InitFromVideo(&converter->fmt_out, fmt);

    vlc_fourcc_t chroma;
    switch (fmt->i_chroma)
    {
        case VLC_CODEC_I420:
        case VLC_CODEC_NV12:
            chroma = VLC_CODEC_CVPX_NV12;
            break;
        case VLC_CODEC_I420_10L:
        case VLC_CODEC_P010:
            chroma = VLC_CODEC_CVPX_P010;
            break;
        default:
            chroma = VLC_CODEC_CVPX_BGRA;
            break;
    }

    converter->fmt_out.video.i_chroma =
    converter->fmt_out.i_codec = chroma;
    memset(&converter->fmt_out.video.dovi, 0,
           sizeof(converter->fmt_out.video.dovi));

    converter->p_module = vlc_filter_LoadModule(converter, "video converter", NULL, false);
    if (!converter->p_module)
    {
        vlc_object_delete(converter);
        return NULL;
    }
    assert( converter->ops != NULL );

    return converter;
}


static void DeleteCVPXConverter( filter_t * p_converter )
{
    if (!p_converter)
        return;

    vlc_filter_UnloadModule( p_converter );

    es_format_Clean( &p_converter->fmt_in );
    es_format_Clean( &p_converter->fmt_out );

    vlc_object_delete(p_converter);
}

static pip_controller_t * CreatePipController( vout_display_t *vd, void *cbs_opaque );
static void DeletePipController( pip_controller_t * pipcontroller );

#pragma mark -
@class VLCSampleBufferSubpicture, VLCSampleBufferDisplay;

@interface VLCSampleBufferSubpictureRegion: NSObject
@property (nonatomic, weak) VLCSampleBufferSubpicture *subpicture;
@property (nonatomic) CGRect backingFrame;
@property (nonatomic) CGImageRef image;
@property (nonatomic) CGFloat    alpha;
@property (nonatomic) BOOL       hdr;
@property (nonatomic) CGFloat    referenceWhiteSignal;
/* Last drawn content */
@property (nonatomic) CFDataRef pixels;
@end

@implementation VLCSampleBufferSubpictureRegion
- (void)dealloc {
    CGImageRelease(_image);
    if (_pixels != NULL)
        CFRelease(_pixels);
}
@end

#pragma mark -

@interface VLCSampleBufferSubpicture: NSObject
@property (nonatomic, weak) VLCSampleBufferDisplay *sys;
@property (atomic) NSArray<VLCSampleBufferSubpictureRegion *> *regions;
@property (nonatomic) int64_t order;
@end

@implementation VLCSampleBufferSubpicture

@end

#pragma mark - VLCSubpictureCompositor

static CGRect ClampRectIntoSize(CGRect rect, CGSize size)
{
    if (CGRectGetMaxX(rect) > size.width)
        rect.origin.x = size.width - CGRectGetWidth(rect);
    if (CGRectGetMinX(rect) < 0.f)
        rect.origin.x = 0.f;
    if (CGRectGetMaxY(rect) > size.height)
        rect.origin.y = size.height - CGRectGetHeight(rect);
    if (CGRectGetMinY(rect) < 0.f)
        rect.origin.y = 0.f;
    return rect;
}

static bool IsPixelFormatCompositable(OSType pixelFormat)
{
    switch (pixelFormat) {
        case kCVPixelFormatType_32BGRA:
        case kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange:
        case kCVPixelFormatType_420YpCbCr8BiPlanarFullRange:
        case kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange:
        case kCVPixelFormatType_420YpCbCr10BiPlanarFullRange:
            return true;
        default:
            return false;
    }
}

static CGRect AlignRectToChromaBlocks(CGRect rect, CGSize size)
{
    CGFloat minX = MAX(floor(CGRectGetMinX(rect) / 2.f) * 2.f, 0.f);
    CGFloat minY = MAX(floor(CGRectGetMinY(rect) / 2.f) * 2.f, 0.f);
    CGFloat maxX = MIN(ceil(CGRectGetMaxX(rect) / 2.f) * 2.f, size.width);
    CGFloat maxY = MIN(ceil(CGRectGetMaxY(rect) / 2.f) * 2.f, size.height);
    return CGRectMake(minX, minY, maxX - minX, maxY - minY);
}

static void CopyPlaneRows(const uint8_t *source, size_t sourceBytesPerRow,
                          uint8_t *destination, size_t destinationBytesPerRow,
                          size_t height)
{
    size_t rowLength = MIN(sourceBytesPerRow, destinationBytesPerRow);
    for (size_t row = 0; row < height; row++)
        memcpy(destination + row * destinationBytesPerRow,
               source + row * sourceBytesPerRow, rowLength);
}

static bool CopyPixelBufferContents(CVPixelBufferRef source, CVPixelBufferRef destination)
{
    if (CVPixelBufferLockBaseAddress(source, kCVPixelBufferLock_ReadOnly) != kCVReturnSuccess)
        return false;
    if (CVPixelBufferLockBaseAddress(destination, 0) != kCVReturnSuccess) {
        CVPixelBufferUnlockBaseAddress(source, kCVPixelBufferLock_ReadOnly);
        return false;
    }

    size_t planeCount = CVPixelBufferGetPlaneCount(source);
    if (planeCount == 0) {
        CopyPlaneRows(CVPixelBufferGetBaseAddress(source),
                      CVPixelBufferGetBytesPerRow(source),
                      CVPixelBufferGetBaseAddress(destination),
                      CVPixelBufferGetBytesPerRow(destination),
                      CVPixelBufferGetHeight(source));
    } else {
        for (size_t planeIndex = 0; planeIndex < planeCount; planeIndex++)
            CopyPlaneRows(CVPixelBufferGetBaseAddressOfPlane(source, planeIndex),
                          CVPixelBufferGetBytesPerRowOfPlane(source, planeIndex),
                          CVPixelBufferGetBaseAddressOfPlane(destination, planeIndex),
                          CVPixelBufferGetBytesPerRowOfPlane(destination, planeIndex),
                          CVPixelBufferGetHeightOfPlane(source, planeIndex));
    }

    CVPixelBufferUnlockBaseAddress(destination, 0);
    CVPixelBufferUnlockBaseAddress(source, kCVPixelBufferLock_ReadOnly);
    return true;
}

static CGFloat ReferenceWhiteSignalForTransferFunction(CFTypeRef transferFunction)
{
    if (transferFunction == NULL)
        return 1.f;

    if (@available(iOS 11.0, tvOS 11.0, macOS 10.13, *)) {
        if (CFEqual(transferFunction, kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ))
            return 0.58f;
        if (CFEqual(transferFunction, kCVImageBufferTransferFunction_ITU_R_2100_HLG))
            return 0.75f;
    }
    return 1.f;
}

static CGFloat ReferenceWhiteSignalForBuffer(CVPixelBufferRef pixelBuffer)
{
    CFTypeRef transferFunction;
    if (@available(iOS 15.0, tvOS 15.0, macOS 12.0, *)) {
        transferFunction = CVBufferCopyAttachment(pixelBuffer, kCVImageBufferTransferFunctionKey, NULL);
    } else {
        transferFunction = CVBufferGetAttachment(pixelBuffer, kCVImageBufferTransferFunctionKey, NULL);
    }
    if (transferFunction == NULL)
        return 1.f;

    const CGFloat referenceWhiteSignal =
        ReferenceWhiteSignalForTransferFunction(transferFunction);

    if (@available(iOS 15.0, tvOS 15.0, macOS 12.0, *)) {
        CFRelease(transferFunction);
    }
    return referenceWhiteSignal;
}

@interface VLCSubpictureCompositor : NSObject
- (CVPixelBufferRef)compositeSubpicture:(VLCSampleBufferSubpicture *)subpicture
                             ontoBuffer:(CVPixelBufferRef)pixelBuffer
                                  place:(const vout_display_place_t *)place
                            displaySize:(CGSize)displaySize;
@end

@implementation VLCSubpictureCompositor
{
    VLCPixelBufferProvider *_bufferProvider;
    CIContext *_compositingContext;
}

- (instancetype)init
{
    self = [super init];
    if (self) {
        _compositingContext = [[CIContext alloc] initWithOptions:@{
            kCIContextWorkingColorSpace: [NSNull null]
        }];
        if (!_compositingContext)
            return nil;
    }
    return self;
}

- (CIImage *)_imageForRegion:(VLCSampleBufferSubpictureRegion *)region
                 destination:(CGRect)destination
        referenceWhiteSignal:(CGFloat)referenceWhiteSignal
{
    CIImage *image = [CIImage imageWithCGImage:region.image];
    if (!image)
        return nil;

    CGRect extent = image.extent;
    if (CGRectIsEmpty(extent) || CGRectIsInfinite(extent))
        return nil;

    if (region.alpha < 1.f || referenceWhiteSignal != 1.f) {
        CIFilter *colorMatrixFilter = [CIFilter filterWithName:@"CIColorMatrix"];
        if (!colorMatrixFilter)
            return nil;
        [colorMatrixFilter setValue:image forKey:kCIInputImageKey];
        [colorMatrixFilter setValue:[CIVector vectorWithX:referenceWhiteSignal Y:0.f Z:0.f W:0.f]
                             forKey:@"inputRVector"];
        [colorMatrixFilter setValue:[CIVector vectorWithX:0.f Y:referenceWhiteSignal Z:0.f W:0.f]
                             forKey:@"inputGVector"];
        [colorMatrixFilter setValue:[CIVector vectorWithX:0.f Y:0.f Z:referenceWhiteSignal W:0.f]
                             forKey:@"inputBVector"];
        [colorMatrixFilter setValue:[CIVector vectorWithX:0.f Y:0.f Z:0.f W:region.alpha]
                             forKey:@"inputAVector"];
        image = colorMatrixFilter.outputImage;
        if (!image)
            return nil;
    }

    CGAffineTransform transform =
        CGAffineTransformMakeTranslation(CGRectGetMinX(destination),
                                         CGRectGetMinY(destination));
    transform = CGAffineTransformScale(
        transform,
        CGRectGetWidth(destination) / CGRectGetWidth(extent),
        CGRectGetHeight(destination) / CGRectGetHeight(extent)
    );
    transform = CGAffineTransformTranslate(transform,
                                           -CGRectGetMinX(extent),
                                           -CGRectGetMinY(extent));

    return [image imageByApplyingTransform:transform];
}

- (CVPixelBufferRef)compositeSubpicture:(VLCSampleBufferSubpicture *)subpicture
                             ontoBuffer:(CVPixelBufferRef)pixelBuffer
                                  place:(const vout_display_place_t *)place
                            displaySize:(CGSize)displaySize
{
    if (pixelBuffer == NULL || subpicture.regions.count == 0)
        return NULL;

    if (!IsPixelFormatCompositable(CVPixelBufferGetPixelFormatType(pixelBuffer)))
        return NULL;

    if (place->width == 0 || place->height == 0)
        return NULL;

    CGSize bufferSize = CGSizeMake(CVPixelBufferGetWidth(pixelBuffer),
                                   CVPixelBufferGetHeight(pixelBuffer));
    if (bufferSize.width == 0.f || bufferSize.height == 0.f)
        return NULL;

    CIImage *composition = [CIImage imageWithCVPixelBuffer:pixelBuffer];
    if (!composition)
        return NULL;

    const CGFloat horizontalScale = bufferSize.width / place->width;
    const CGFloat verticalScale = bufferSize.height / place->height;
    const CGFloat placeBottom = displaySize.height - place->y - place->height;
    const CGFloat referenceWhiteSignal = ReferenceWhiteSignalForBuffer(pixelBuffer);

    NSMutableArray<CIVector *> *renderBounds = [NSMutableArray array];
    VLCSampleBufferSubpictureRegion *region;
    for (region in subpicture.regions) {
        CGRect backingFrame = region.backingFrame;
        CGRect destination = CGRectMake(
            (CGRectGetMinX(backingFrame) - place->x) * horizontalScale,
            (CGRectGetMinY(backingFrame) - placeBottom) * verticalScale,
            CGRectGetWidth(backingFrame) * horizontalScale,
            CGRectGetHeight(backingFrame) * verticalScale
        );
        if (CGRectIsEmpty(destination))
            continue;

        destination = ClampRectIntoSize(destination, bufferSize);

        CIImage *regionImage = [self _imageForRegion:region
                                         destination:destination
                                referenceWhiteSignal:referenceWhiteSignal / region.referenceWhiteSignal];
        if (!regionImage)
            continue;

        composition = [regionImage imageByCompositingOverImage:composition];
        CGRect regionBounds = AlignRectToChromaBlocks(regionImage.extent, bufferSize);
        [renderBounds addObject:[CIVector vectorWithCGRect:regionBounds]];
    }

    if (renderBounds.count == 0)
        return NULL;

    if (!_bufferProvider)
        _bufferProvider = [VLCPixelBufferProvider new];

    CVPixelBufferRef composited =
        [_bufferProvider provideFromBuffer:pixelBuffer
                                     width:(uint32_t)CVPixelBufferGetWidth(pixelBuffer)
                                    height:(uint32_t)CVPixelBufferGetHeight(pixelBuffer)];
    if (!composited)
        return NULL;

    if (!CopyPixelBufferContents(pixelBuffer, composited)) {
        CVPixelBufferRelease(composited);
        return NULL;
    }

    for (CIVector *bounds in renderBounds)
        [_compositingContext render:composition
                    toCVPixelBuffer:composited
                             bounds:bounds.CGRectValue
                         colorSpace:NULL];

    return composited;
}

@end

#pragma mark -

@interface VLCSampleBufferSubpictureView: VLCView
- (void)drawSubpicture:(VLCSampleBufferSubpicture *)subpicture;
@end

@implementation VLCSampleBufferSubpictureView

- (instancetype)init {
    self = [super init];
    if (!self)
        return nil;
#if TARGET_OS_OSX
    self.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    self.wantsLayer = YES;
#else
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.layer.geometryFlipped = YES;
#endif
    return self;
}

#if TARGET_OS_OSX
- (BOOL)wantsUpdateLayer {
    return YES;
}
#endif

- (void)drawSubpicture:(VLCSampleBufferSubpicture *)subpicture {
    VLCView *superview = self.superview;
    if (!superview)
        return;

    [CATransaction begin];
    [CATransaction setDisableActions:YES];

    CALayer *layer = self.layer;
    layer.sublayers = nil;

#if !TARGET_OS_OSX
    const CGFloat scale = superview.contentScaleFactor;
#endif
    VLCSampleBufferSubpictureRegion *region;
    for (region in subpicture.regions) {
        CALayer *regionLayer = [CALayer layer];
        regionLayer.contents = (__bridge id)region.image;
        regionLayer.opacity = region.alpha;
#if TARGET_OS_OSX
        regionLayer.frame = [self convertRectFromBacking:region.backingFrame];
#else
        const CGRect backingFrame = region.backingFrame;
        regionLayer.frame = CGRectMake(
            CGRectGetMinX(backingFrame) / scale,
            CGRectGetMinY(backingFrame) / scale,
            CGRectGetWidth(backingFrame) / scale,
            CGRectGetHeight(backingFrame) / scale);
#endif
        if (region.hdr) {
#if IS_CA_DYNAMIC_RANGE_API_AVAILABLE
            if (@available(macOS 26.0, iOS 26.0, tvOS 26.0, visionOS 26.0, *)) {
                regionLayer.preferredDynamicRange = CADynamicRangeHigh;
                regionLayer.contentsHeadroom = kCGDefaultHDRImageContentHeadroom;
            } else
#endif
            {
#if IS_CA_EDR_API_AVAILABLE
                if (@available(macOS 14.0, iOS 17.0, *))
                    regionLayer.wantsExtendedDynamicRangeContent = YES;
#endif
            }
        }
        [layer addSublayer:regionLayer];
    }

    [CATransaction commit];
}

@end

#pragma mark -

@interface VLCSampleBufferDisplayView: VLCView <CALayerDelegate>
- (AVSampleBufferDisplayLayer *)displayLayer;
@end

@implementation VLCSampleBufferDisplayView

- (instancetype)init {
    self = [super init];
    if (!self)
        return nil;
#if TARGET_OS_OSX
    self.autoresizingMask = NSViewNotSizable;
    self.wantsLayer = YES;
#else
    self.autoresizingMask = UIViewAutoresizingNone;
#endif
    return self;
}

#if TARGET_OS_OSX
- (CALayer *)makeBackingLayer {
    AVSampleBufferDisplayLayer *layer;
    layer = [AVSampleBufferDisplayLayer new];
    layer.delegate = self;
    layer.videoGravity = AVLayerVideoGravityResizeAspect;
    [CATransaction lock];
    layer.needsDisplayOnBoundsChange = YES;
    layer.autoresizingMask = kCALayerWidthSizable | kCALayerHeightSizable;
    layer.opaque = 1.0;
    layer.hidden = NO;
    [CATransaction unlock];
    return layer;
}
#else
+ (Class)layerClass {
    return [AVSampleBufferDisplayLayer class];
}
#endif

- (AVSampleBufferDisplayLayer *)displayLayer {
    return (AVSampleBufferDisplayLayer *)self.layer;
}

#if TARGET_OS_OSX
/* Layer delegate method that ensures the layer always get the
 * correct contentScale based on whether the view is on a HiDPI
 * display or not, and when it is moved between displays.
 */
- (BOOL)layer:(CALayer *)layer
shouldInheritContentsScale:(CGFloat)newScale
   fromWindow:(NSWindow *)window
{
    return YES;
}
#endif

/*
 * General properties
 */

- (BOOL)isOpaque
{
    return YES;
}

- (BOOL)acceptsFirstResponder
{
    return YES;
}

@end

#pragma mark -

@interface VLCDisplayCriteriaMatcher : NSObject
- (instancetype)initWithWindow:(VLCView *)window;
- (void)prepare;
- (void)matchVideoFormat:(const video_format_t *)format;
- (void)matchFormatDescription:(CMVideoFormatDescriptionRef)formatDescription;
- (void)close;
@end

#if TARGET_OS_TV || (defined(TARGET_OS_VISION) && TARGET_OS_VISION)
API_AVAILABLE(tvos(17.0), visionos(1.0))
@interface VLCDisplayCriteriaMatcher ()
@property (nonatomic, weak) VLCView *window;
@property (nonatomic) AVDisplayManager *displayManager;
@property (nonatomic) float refreshRate;
@property (nonatomic, copy) NSString *matrix;
@property (nonatomic, copy) NSString *primaries;
@property (nonatomic, copy) NSString *transfer;
@property (nonatomic) BOOL dolbyVision;
@property (nonatomic) BOOL installedDisplayCriteria;
@property (nonatomic) AVDisplayCriteria *pendingDisplayCriteria;
@end

@implementation VLCDisplayCriteriaMatcher

- (instancetype)initWithWindow:(VLCView *)window
{
    self = [super init];
    if (self)
        _window = window;
    return self;
}

- (void)installDisplayCriteria:(AVDisplayCriteria *)criteria
    API_AVAILABLE(tvos(17.0), visionos(1.0))
{
    if (@available(tvOS 17.0, visionOS 1.0, *)) {
        AVDisplayManager *displayManager = self.displayManager;
        if (displayManager == nil) {
            displayManager = self.window.window.avDisplayManager;
            self.displayManager = displayManager;
        }

        if (criteria == nil)
            return;

        if (displayManager == nil) {
            self.pendingDisplayCriteria = criteria;
            return;
        }

        self.pendingDisplayCriteria = nil;
        if (displayManager.isDisplayCriteriaMatchingEnabled) {
            displayManager.preferredDisplayCriteria = criteria;
            self.installedDisplayCriteria = YES;
        }
    }
}

- (void)prepare
{
    if (@available(tvOS 17.0, visionOS 1.0, *))
        [self installDisplayCriteria:self.pendingDisplayCriteria];
}

- (void)matchFormatDescription:(CMVideoFormatDescriptionRef)formatDescription
{
    if (formatDescription == NULL || self.dolbyVision)
        return;

    NSDictionary *extensions = (__bridge NSDictionary *)
        CMFormatDescriptionGetExtensions(formatDescription);
    NSString *matrix =
        extensions[(__bridge NSString *)kCVImageBufferYCbCrMatrixKey];
    NSString *primaries =
        extensions[(__bridge NSString *)kCVImageBufferColorPrimariesKey];
    NSString *transfer =
        extensions[(__bridge NSString *)kCVImageBufferTransferFunctionKey];
    if (matrix == nil || primaries == nil || transfer == nil)
        return;

    [self matchFormatDescription:formatDescription
                     refreshRate:self.refreshRate
                          matrix:matrix
                       primaries:primaries
                        transfer:transfer
                     dolbyVision:NO];
}

- (void)matchVideoFormat:(const video_format_t *)format
{
    if (format == NULL || format->i_visible_width == 0 ||
        format->i_visible_height == 0 ||
        format->i_frame_rate == 0 || format->i_frame_rate_base == 0)
        return;

    OSType pixelFormat =
        cvpx_map_vlc_chroma_to_cv_pixel_format(format->i_chroma);
    if (pixelFormat == 0)
        return;

    CFMutableDictionaryRef extensions = cfdict_create(4);
    if (extensions == NULL)
        return;

    CFStringRef matrix = cvpx_map_YCbCrMatrix_from_vcs(format->space);
    if (matrix != NULL)
        CFDictionarySetValue(extensions, kCVImageBufferYCbCrMatrixKey, matrix);

    CFStringRef primaries = cvpx_map_ColorPrimaries_from_vcp(format->primaries);
    if (primaries != NULL)
        CFDictionarySetValue(extensions, kCVImageBufferColorPrimariesKey,
                             primaries);

    CFStringRef transfer = cvpx_map_TransferFunction_from_vtf(format->transfer);
    if (transfer != NULL)
        CFDictionarySetValue(extensions, kCVImageBufferTransferFunctionKey,
                             transfer);

    if (format->dovi.rpu_present) {
        CFMutableDictionaryRef atoms = cfdict_create(1);
        if (atoms == NULL || !cfdict_set_dovi_config(atoms, format)) {
            if (atoms != NULL)
                CFRelease(atoms);
            CFRelease(extensions);
            return;
        }
        CFDictionarySetValue(extensions,
            kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms,
            atoms);
        CFRelease(atoms);
    }

    CMVideoFormatDescriptionRef formatDescription = NULL;
    OSStatus status = CMVideoFormatDescriptionCreate(
        kCFAllocatorDefault,
        format->dovi.rpu_present ? kCMVideoCodecType_DolbyVisionHEVC
                                 : pixelFormat,
        format->i_visible_width, format->i_visible_height, extensions,
        &formatDescription);
    CFRelease(extensions);
    if (status != noErr)
        return;

    [self matchFormatDescription:formatDescription
                     refreshRate:(float)format->i_frame_rate /
                                 (float)format->i_frame_rate_base
                          matrix:(__bridge NSString *)matrix
                       primaries:(__bridge NSString *)primaries
                        transfer:(__bridge NSString *)transfer
                     dolbyVision:format->dovi.rpu_present];
    CFRelease(formatDescription);
}

- (void)matchFormatDescription:(CMVideoFormatDescriptionRef)formatDescription
                    refreshRate:(float)refreshRate
                         matrix:(NSString *)matrix
                      primaries:(NSString *)primaries
                       transfer:(NSString *)transfer
                    dolbyVision:(BOOL)dolbyVision
{
    if (@available(tvOS 17.0, visionOS 1.0, *)) {
        if (refreshRate == 0.f || formatDescription == NULL)
            return;

        if (self.refreshRate == refreshRate &&
            self.dolbyVision == dolbyVision &&
            [self.matrix isEqualToString:matrix] &&
            [self.primaries isEqualToString:primaries] &&
            [self.transfer isEqualToString:transfer])
            return;

        AVDisplayCriteria *criteria =
            [[AVDisplayCriteria alloc] initWithRefreshRate:refreshRate
                                         formatDescription:formatDescription];
        if (criteria == nil)
            return;

        self.refreshRate = refreshRate;
        self.dolbyVision = dolbyVision;
        self.matrix = matrix;
        self.primaries = primaries;
        self.transfer = transfer;

        dispatch_async(dispatch_get_main_queue(), ^{
            [self installDisplayCriteria:criteria];
        });
    }
}

- (void)close
{
    if (@available(tvOS 17.0, visionOS 1.0, *)) {
        dispatch_async(dispatch_get_main_queue(), ^{
            AVDisplayManager *displayManager = self.displayManager;
            self.pendingDisplayCriteria = nil;
            if (self.installedDisplayCriteria)
                displayManager.preferredDisplayCriteria = nil;
            self.installedDisplayCriteria = NO;
        });
    }
}

@end

#else

@implementation VLCDisplayCriteriaMatcher

- (instancetype)initWithWindow:(VLCView *)window
{
    self = [super init];
    VLC_UNUSED(window);
    return nil;
}

- (void)matchVideoFormat:(const video_format_t *)format
{
    VLC_UNUSED(format);
}

- (void)prepare {}

- (void)matchFormatDescription:(CMVideoFormatDescriptionRef)formatDescription
{
    VLC_UNUSED(formatDescription);
}
- (void)close {}

@end
#endif

@interface VLCSampleBufferDisplay: NSObject
{
    @public
    filter_t *converter;
    atomic_bool isPictureInPictureActive;
    atomic_bool hasLoggedCompositingFailure;
}
    @property (nonatomic, readonly, weak) VLCView *window;
    @property (nonatomic, readonly) vout_display_t *vd;
    @property (nonatomic) VLCSampleBufferDisplayView *displayView;
    @property (nonatomic) AVSampleBufferDisplayLayer *displayLayer;
    @property (nonatomic) VLCSampleBufferSubpictureView *spuView;
    @property (atomic) VLCSampleBufferSubpicture *subpicture;
    @property (nonatomic) id<VLCPixelBufferRotationContext> rotationContext;
    @property (nonatomic) VLCSubpictureCompositor *subpictureCompositor;
    @property (nonatomic) VLCDisplayCriteriaMatcher *displayModeMatcher;

    @property (nonatomic, readonly) pip_controller_t *pipcontroller;

    - (instancetype)init NS_UNAVAILABLE;
    + (instancetype)new NS_UNAVAILABLE;
    - (instancetype)initWithVoutDisplay:(vout_display_t *)vd;
    - (void)placeVideo:(vout_display_place_t)newPlace;
    - (void)attachHDRMetadataFromFormat:(const video_format_t *)format
                          toPixelBuffer:(CVPixelBufferRef)pixelBuffer
                          API_AVAILABLE(ios(11.0));
    - (void)pictureInPictureStateChanged:(BOOL)isActive;
@end

@implementation VLCSampleBufferDisplay

- (id<VLCPixelBufferRotationContext>)rotationContext
{
    if (_rotationContext)
        return _rotationContext;
#if IS_VT_ROTATION_API_AVAILABLE
    if (@available(iOS 16.0, tvOS 16.0, macOS 13.0, *))
        _rotationContext = [VLCPixelBufferRotationContextVT new];
#endif
    if (!_rotationContext)
        _rotationContext = [VLCPixelBufferRotationContextCI new];
    return _rotationContext;
}

- (VLCSubpictureCompositor *)subpictureCompositor
{
    if (!_subpictureCompositor)
        _subpictureCompositor = [VLCSubpictureCompositor new];
    return _subpictureCompositor;
}

- (instancetype)initWithVoutDisplay:(vout_display_t *)vd
{
    self = [super init];
    if (!self)
        return nil;

    if (vd->cfg->window->type != VLC_WINDOW_TYPE_NSOBJECT)
        return nil;

    VLCView *window = (__bridge VLCView *)vd->cfg->window->handle.nsobject;
    if (!window) {
        msg_Err(vd, "No window found!");
        return nil;
    }

    _window = window;

    _pipcontroller = CreatePipController(vd, (__bridge void *)self);

    _vd = vd;

#if TARGET_OS_TV || (defined(TARGET_OS_VISION) && TARGET_OS_VISION)
    if (@available(tvOS 17.0, visionOS 1.0, *))
        _displayModeMatcher = [[VLCDisplayCriteriaMatcher alloc]
            initWithWindow:window];
#endif

    return self;
}

- (void)preparePictureInPicture {
    if ( !_pipcontroller)
        return;

    if ( _pipcontroller->ops->set_display_layer ) {
        _pipcontroller->ops->set_display_layer(
            _pipcontroller,
            (__bridge void*)_displayView.displayLayer
        );
    }
}

- (CGRect)frameForPlace:(const vout_display_place_t *)place
{
    VLCView *window = self.window;
    CGRect frame = CGRectMake(place->x, place->y, place->width, place->height);
#if TARGET_OS_OSX
    frame = [window convertRectFromBacking:frame];
    frame.origin.y = window.bounds.size.height - frame.origin.y - frame.size.height;
#else
    CGFloat scale = window.contentScaleFactor;
    frame.origin.x /= scale;
    frame.origin.y /= scale;
    frame.size.width /= scale;
    frame.size.height /= scale;
#endif
    return frame;
}

- (void)prepareDisplay {
    @synchronized(_displayLayer) {
        if (_displayLayer)
            return;
    }

    VLCSampleBufferDisplay *sys = self;
    vout_display_place_t place = *_vd->place;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (sys.displayView)
            return;

        VLCSampleBufferDisplayView *displayView;
        VLCSampleBufferSubpictureView *spuView;
        VLCView *window = sys.window;

        displayView = [[VLCSampleBufferDisplayView alloc] init];
        spuView = [VLCSampleBufferSubpictureView new];
        [window addSubview:displayView];
        [window addSubview:spuView];
        [sys.displayModeMatcher prepare];

        displayView.frame = [sys frameForPlace:&place];
        [spuView setFrame:[window bounds]];

        sys.displayView = displayView;
        sys.spuView = spuView;
        @synchronized(sys.displayLayer) {
            sys.displayLayer = displayView.displayLayer;
        }
        [sys observeDisplayLayerFailures];
        [sys preparePictureInPicture];
    });
}

- (void)observeDisplayLayerFailures {
    NSNotificationCenter *notificationCenter = [NSNotificationCenter defaultCenter];

#if !TARGET_OS_OSX
    [notificationCenter addObserver:self
                           selector:@selector(applicationDidBecomeActive:)
                               name:UIApplicationDidBecomeActiveNotification
                             object:nil];
#endif

    if (@available(iOS 14.0, tvOS 14.0, macOS 11.0, *)) {
        [notificationCenter addObserver:self
                               selector:@selector(displayLayerRequiresFlushDidChange:)
                                   name:AVSampleBufferDisplayLayerRequiresFlushToResumeDecodingDidChangeNotification
                                 object:self.displayLayer];
    }
}

- (void)applicationDidBecomeActive:(NSNotification *)notification {
    [self flushToResumeDecoding];
}

- (void)displayLayerRequiresFlushDidChange:(NSNotification *)notification {
    [self flushToResumeDecoding];
}

- (void)flushToResumeDecoding {
    AVSampleBufferDisplayLayer * const displayLayer = self.displayLayer;
    @synchronized(displayLayer) {
        if (displayLayer.status != AVQueuedSampleBufferRenderingStatusFailed)
            return;

        /* only a failure caused by revoked decoder resources is recoverable */
        if (@available(iOS 14.0, tvOS 14.0, macOS 11.0, *)) {
            if (!displayLayer.requiresFlushToResumeDecoding) {
                msg_Err(_vd, "display layer failed permanently: %s",
                        displayLayer.error.localizedDescription.UTF8String);
                return;
            }
        }

        [displayLayer flush];
    }
}

- (void)placeVideo:(vout_display_place_t)newPlace {
    self.displayView.frame = [self frameForPlace:&newPlace];
}

- (void)attachHDRMetadataFromFormat:(const video_format_t *)format
                      toPixelBuffer:(CVPixelBufferRef)pixelBuffer {
    if (format->mastering.max_luminance) {
        struct {
            uint16_t primaries[6];
            uint16_t white_point[2];
            uint32_t max_luminance;
            uint32_t min_luminance;
        } __attribute__((packed)) mastering;
        _Static_assert(sizeof(mastering) == 24,
            "Mismatch with the mastering display color volume size");
        for (size_t i = 0; i < ARRAY_SIZE(mastering.primaries); i++)
            mastering.primaries[i] = hton16(format->mastering.primaries[i]);
        for (size_t i = 0; i < ARRAY_SIZE(mastering.white_point); i++)
            mastering.white_point[i] = hton16(format->mastering.white_point[i]);
        mastering.max_luminance = hton32(format->mastering.max_luminance);
        mastering.min_luminance = hton32(format->mastering.min_luminance);

        NSData *data = [[NSData alloc] initWithBytes:&mastering
                                              length:sizeof(mastering)];
        CVBufferSetAttachment(pixelBuffer,
                              kCVImageBufferMasteringDisplayColorVolumeKey,
                              (__bridge CFDataRef)data,
                              kCVAttachmentMode_ShouldPropagate);
    }

    if (format->lighting.MaxCLL || format->lighting.MaxFALL) {
        struct {
            uint16_t max_cll;
            uint16_t max_fall;
        } __attribute__((packed)) lighting = {
            hton16(format->lighting.MaxCLL),
            hton16(format->lighting.MaxFALL),
        };
        _Static_assert(sizeof(lighting) == 4,
            "Mismatch with the content light level info size");

        NSData *data = [[NSData alloc] initWithBytes:&lighting
                                              length:sizeof(lighting)];
        CVBufferSetAttachment(pixelBuffer,
                              kCVImageBufferContentLightLevelInfoKey,
                              (__bridge CFDataRef)data,
                              kCVAttachmentMode_ShouldPropagate);
    }
}

- (void)pictureInPictureStateChanged:(BOOL)isActive {
    if (isActive)
        atomic_store(&hasLoggedCompositingFailure, false);
    atomic_store(&isPictureInPictureActive, isActive);

    self.spuView.hidden = isActive;
    if (!isActive)
        [self.spuView drawSubpicture:self.subpicture];

    msg_Dbg(_vd, "picture in picture %s",
            isActive ? "started" : "stopped");
}

- (void)close {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [self.displayModeMatcher close];

    VLCSampleBufferDisplay *sys = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        [sys.displayView removeFromSuperview];
        [sys.spuView removeFromSuperview];
    });
    DeletePipController(_pipcontroller);
    _pipcontroller = NULL;
}

@end

#pragma mark -
#pragma mark Module functions

static void Close(vout_display_t *vd)
{
    VLCSampleBufferDisplay *sys;
    sys = (__bridge_transfer VLCSampleBufferDisplay*)vd->sys;

    DeleteCVPXConverter(sys->converter);

    [sys close];
}

static void RenderPicture(vout_display_t *vd, picture_t *pic, vlc_tick_t date) {
    VLCSampleBufferDisplay *sys;
    sys = (__bridge VLCSampleBufferDisplay*)vd->sys;

    switch (vd->fmt->orientation) {
    case ORIENT_HFLIPPED:
        sys.rotationContext.flip = kVLCSampleBufferPixelFlip_H;
        sys.rotationContext.rotation = kVLCSampleBufferPixelRotation_0;
        break;
    case ORIENT_VFLIPPED:
        sys.rotationContext.flip = kVLCSampleBufferPixelFlip_V;
        sys.rotationContext.rotation = kVLCSampleBufferPixelRotation_0;
        break;
    case ORIENT_ROTATED_90:
        sys.rotationContext.flip = kVLCSampleBufferPixelFlip_None;
        sys.rotationContext.rotation = kVLCSampleBufferPixelRotation_90CW;
        break;
    case ORIENT_ROTATED_180:
        sys.rotationContext.flip = kVLCSampleBufferPixelFlip_None;
        sys.rotationContext.rotation = kVLCSampleBufferPixelRotation_180;
        break;
    case ORIENT_ROTATED_270:
        sys.rotationContext.flip = kVLCSampleBufferPixelFlip_None;
        sys.rotationContext.rotation = kVLCSampleBufferPixelRotation_90CCW;
        break;
    case ORIENT_TRANSPOSED:
        sys.rotationContext.flip = kVLCSampleBufferPixelFlip_H;
        sys.rotationContext.rotation = kVLCSampleBufferPixelRotation_90CW;
        break;
    case ORIENT_ANTI_TRANSPOSED:
        sys.rotationContext.flip = kVLCSampleBufferPixelFlip_V;
        sys.rotationContext.rotation = kVLCSampleBufferPixelRotation_90CW;
        break;
    case ORIENT_NORMAL:
    default:
        sys.rotationContext = nil;
        break;
    }

    @synchronized(sys.displayLayer) {
        if (sys.displayLayer == nil)
            return;
        if (sys.displayLayer.status == AVQueuedSampleBufferRenderingStatusFailed)
            return;
    }

    picture_Hold(pic);

    picture_t *dst = pic;
    if (sys->converter) {
        dst = sys->converter->ops->filter_video(sys->converter, pic);
    }

    CVPixelBufferRef pixelBuffer = cvpxpic_get_ref(dst);
    CVPixelBufferRetain(pixelBuffer);
    picture_Release(dst);

    if (pixelBuffer == NULL) {
        msg_Err(vd, "No pixelBuffer ref attached to pic!");
        return;
    }

    if (vd->fmt->orientation != ORIENT_NORMAL) {
        CVPixelBufferRef rotated = [sys.rotationContext rotate:pixelBuffer];
        if (rotated) {
            CVPixelBufferRelease(pixelBuffer);
            pixelBuffer = rotated;
        }
    }

    if (atomic_load(&sys->isPictureInPictureActive)) {
        @autoreleasepool {
            CGSize displaySize = CGSizeMake(vd->cfg->display.width,
                                            vd->cfg->display.height);
            CVPixelBufferRef composited =
                [sys.subpictureCompositor compositeSubpicture:sys.subpicture
                                                   ontoBuffer:pixelBuffer
                                                        place:vd->place
                                                  displaySize:displaySize];
            if (composited) {
                CVPixelBufferRelease(pixelBuffer);
                pixelBuffer = composited;
            } else if (sys.subpicture.regions.count > 0
                       && !atomic_load(&sys->hasLoggedCompositingFailure)) {
                OSType pixelFormat = CVPixelBufferGetPixelFormatType(pixelBuffer);
                if (!IsPixelFormatCompositable(pixelFormat)) {
                    OSType pixelFormatCode = CFSwapInt32HostToBig(pixelFormat);
                    msg_Warn(vd, "Subpictures not drawn in picture in picture: unsupported pixel format %4.4s",
                             (const char *)&pixelFormatCode);
                } else {
                    msg_Warn(vd, "Subpicture compositing failed, rendering without subpictures");
                }
                atomic_store(&sys->hasLoggedCompositingFailure, true);
            }
        }
    }

    id aspectRatio = @{
        (__bridge NSString*)kCVImageBufferPixelAspectRatioHorizontalSpacingKey:
            @(vd->source->i_sar_num),
        (__bridge NSString*)kCVImageBufferPixelAspectRatioVerticalSpacingKey:
            @(vd->source->i_sar_den)
    };

    CVBufferSetAttachment(
        pixelBuffer,
        kCVImageBufferPixelAspectRatioKey,
        (__bridge CFDictionaryRef)aspectRatio,
        kCVAttachmentMode_ShouldPropagate
    );

    if (@available(iOS 11.0, *))
        [sys attachHDRMetadataFromFormat:&pic->format toPixelBuffer:pixelBuffer];

    CMSampleBufferRef sampleBuffer = NULL;
    CMVideoFormatDescriptionRef formatDesc = NULL;
    OSStatus err = CMVideoFormatDescriptionCreateForImageBuffer(kCFAllocatorDefault, pixelBuffer, &formatDesc);
    if (err != noErr) {
        msg_Err(vd, "Image buffer format desciption creation failed!");
        CVPixelBufferRelease(pixelBuffer);
        return;
    }

    [sys.displayModeMatcher matchFormatDescription:formatDesc];

    vlc_tick_t now = vlc_tick_now();
    CFTimeInterval ca_now = CACurrentMediaTime();
    vlc_tick_t ca_now_ts = vlc_tick_from_sec(ca_now);
    vlc_tick_t diff = date - now;
    CFTimeInterval ca_date = secf_from_vlc_tick(ca_now_ts + diff);
    CMSampleTimingInfo sampleTimingInfo = {
        .decodeTimeStamp = kCMTimeInvalid,
        .duration = kCMTimeInvalid,
        .presentationTimeStamp = CMTimeMakeWithSeconds(ca_date, 1000000)
    };

    err = CMSampleBufferCreateReadyWithImageBuffer(kCFAllocatorDefault, pixelBuffer, formatDesc, &sampleTimingInfo, &sampleBuffer);
    CFRelease(formatDesc);
    CVPixelBufferRelease(pixelBuffer);
    if (err != noErr) {
        msg_Err(vd, "Image buffer creation failed!");
        return;
    }

    @synchronized(sys.displayLayer) {
        [sys.displayLayer enqueueSampleBuffer:sampleBuffer];
    }

    CFRelease(sampleBuffer);
}

static CGRect RegionBackingFrame(unsigned display_height,
                                 const struct subpicture_region_rendered *r)
{
    // Invert y coords for CoreGraphics
    const int y = display_height - r->place.height - r->place.y;

    return CGRectMake(
        r->place.x,
        y,
        r->place.width,
        r->place.height
    );
}

static void UpdateSubpictureRegions(vout_display_t *vd,
                                    const vlc_render_subpicture *subpicture)
{
    VLCSampleBufferDisplay *sys;
    sys = (__bridge VLCSampleBufferDisplay*)vd->sys;

    if (sys.subpicture == nil || subpicture == NULL)
        return;

    NSMutableArray *regions = [NSMutableArray new];
    const struct subpicture_region_rendered *r;
    vlc_vector_foreach(r, &subpicture->regions) {
        CGColorSpaceRef space = NULL;
        if (@available(iOS 14.0, tvOS 14.0, macOS 11.0, *)) {
            if (r->p_picture->format.transfer == TRANSFER_FUNC_SMPTE_ST2084)
                space = CGColorSpaceCreateWithName(kCGColorSpaceITUR_2100_PQ);
            else if (r->p_picture->format.transfer == TRANSFER_FUNC_HLG)
                space = CGColorSpaceCreateWithName(kCGColorSpaceITUR_2100_HLG);
        }
        const BOOL hdr = space != NULL;
        if (!hdr)
            space = CGColorSpaceCreateDeviceRGB();

        CFIndex length = r->p_picture->format.i_height * r->p_picture->p->i_pitch;
        const size_t pixels_offset =
                r->p_picture->format.i_y_offset * r->p_picture->p->i_pitch +
                r->p_picture->format.i_x_offset * r->p_picture->p->i_pixel_pitch;

        CFDataRef data = CFDataCreate(
            NULL,
            r->p_picture->p->p_pixels + pixels_offset,
            length - pixels_offset);
        CGDataProviderRef provider = CGDataProviderCreateWithCFData(data);
        CGImageRef image = CGImageCreate(
            r->p_picture->format.i_visible_width, r->p_picture->format.i_visible_height,
            8, 32, r->p_picture->p->i_pitch,
            space, kCGBitmapByteOrderDefault | kCGImageAlphaFirst,
            provider, NULL, true, kCGRenderingIntentDefault
            );
        CGColorSpaceRelease(space);
        VLCSampleBufferSubpictureRegion *region;
        region = [VLCSampleBufferSubpictureRegion new];
        region.subpicture = sys.subpicture;
        region.image = image;
        region.alpha = r->i_alpha / 255.f;
        region.hdr = hdr;
        region.referenceWhiteSignal = ReferenceWhiteSignalForTransferFunction(
            cvpx_map_TransferFunction_from_vtf(r->p_picture->format.transfer));
        region.pixels = data; /* owned by the region */

        region.backingFrame = RegionBackingFrame(vd->cfg->display.height, r);
        [regions addObject:region];
        CGDataProviderRelease(provider);
    }

    sys.subpicture.regions = regions;
}

/* Same alpha and pixels as last drawn */
static bool IsSubpictureRegionUnchanged(VLCSampleBufferSubpictureRegion *region,
                                        const struct subpicture_region_rendered *r)
{
    const picture_t *pic = r->p_picture;
    const plane_t *plane = &pic->p[0];

    if (region.pixels == NULL || region.image == NULL
     || region.alpha != r->i_alpha / 255.f
     || CGImageGetWidth(region.image) != pic->format.i_visible_width
     || CGImageGetHeight(region.image) != pic->format.i_visible_height
     || CGImageGetBytesPerRow(region.image) != (size_t)plane->i_pitch)
        return false;

    const uint8_t *drawn = CFDataGetBytePtr(region.pixels);
    const uint8_t *shown = plane->p_pixels
                         + pic->format.i_y_offset * plane->i_pitch
                         + pic->format.i_x_offset * plane->i_pixel_pitch;
    const size_t row_size = pic->format.i_visible_width * plane->i_pixel_pitch;

    for (unsigned y = 0; y < pic->format.i_visible_height; y++)
    {
        const size_t offset = y * plane->i_pitch;
        if (memcmp(drawn + offset, shown + offset, row_size) != 0)
            return false;
    }
    return true;
}

static bool IsSubpictureDrawNeeded(vout_display_t *vd, const vlc_render_subpicture *subpicture)
{
    VLCSampleBufferDisplay *sys;
    sys = (__bridge VLCSampleBufferDisplay*)vd->sys;

    if (subpicture == NULL)
    {
        if (sys.subpicture == nil)
            return false;
        sys.subpicture = nil;
        /* Need to draw one last time in order to clear the current subpicture */
        return true;
    }

    size_t count = subpicture->regions.size;
    const struct subpicture_region_rendered *r;

    if (!sys.subpicture || subpicture->i_order != sys.subpicture.order)
    {
        /* Subpicture content is different */
        sys.subpicture = [VLCSampleBufferSubpicture new];
        sys.subpicture.sys = sys;
        sys.subpicture.order = subpicture->i_order;
        UpdateSubpictureRegions(vd, subpicture);
        return true;
    }

    bool draw = false;

    if (count == sys.subpicture.regions.count)
    {
        size_t i = 0;
        vlc_vector_foreach(r, &subpicture->regions)
        {
            VLCSampleBufferSubpictureRegion *region =
                sys.subpicture.regions[i++];

            CGRect newRegion = RegionBackingFrame(vd->cfg->display.height, r);

            if ( !CGRectEqualToRect(region.backingFrame, newRegion) )
            {
                /* Subpicture regions are different */
                draw = true;
                break;
            }

            if ( !IsSubpictureRegionUnchanged(region, r) )
            {
                draw = true;
                break;
            }
        }
    }
    else
    {
        /* Subpicture region count is different */
        draw = true;
    }

    if (!draw)
        return false;

    /* Store the current subpicture regions in order to compare then later.
     */

    UpdateSubpictureRegions(vd, subpicture);
    return true;
}

static void RenderSubpicture(vout_display_t *vd, const vlc_render_subpicture *spu)
{
    if (!IsSubpictureDrawNeeded(vd, spu))
        return;

    VLCSampleBufferDisplay *sys;
    sys = (__bridge VLCSampleBufferDisplay*)vd->sys;

    dispatch_async(dispatch_get_main_queue(), ^{
        [sys.spuView drawSubpicture:sys.subpicture];
    });
}

static void PrepareDisplay (vout_display_t *vd) {
    VLCSampleBufferDisplay *sys;
    sys = (__bridge VLCSampleBufferDisplay*)vd->sys;

    [sys prepareDisplay];
}

static void Prepare (vout_display_t *vd, picture_t *pic,
                     const vlc_render_subpicture *subpicture, vlc_tick_t date)
{
    PrepareDisplay(vd);
    RenderSubpicture(vd, subpicture);

    if (pic) {
        RenderPicture(vd, pic, date);
    }
}

static void Display(vout_display_t *vd, picture_t *pic)
{
    // kept as the core is not properly pacing the calls to Prepare without this callback
}

static int PlacementChanged(vout_display_t *vd, const vout_display_place_t *place)
{
    VLCSampleBufferDisplay *sys;
    sys = (__bridge VLCSampleBufferDisplay*)vd->sys;

    vout_display_place_t newPlace = *place;
    dispatch_async(dispatch_get_main_queue(), ^{
        [sys placeVideo:newPlace];
    });

    return VLC_SUCCESS;
}

static void PipControllerStateChanged( void *opaque, bool is_active )
{
    VLCSampleBufferDisplay *sys = (__bridge VLCSampleBufferDisplay *)opaque;

    [sys pictureInPictureStateChanged:is_active];
}

static pip_controller_t * CreatePipController( vout_display_t *vd, void *cbs_opaque )
{
    pip_controller_t *pip_controller = vlc_object_create(vd, sizeof(pip_controller_t));

    static const struct pip_controller_display_callbacks display_cbs = {
        PipControllerStateChanged
    };

    pip_controller->display_cbs = &display_cbs;
    pip_controller->display_opaque = cbs_opaque;

    module_t **mods;
    ssize_t total = vlc_module_match("pictureinpicture", NULL, false, &mods, NULL);
    for (ssize_t i = 0; i < total; ++i)
    {
        int (*open)(pip_controller_t *) = vlc_module_map(vd->obj.logger, mods[i]);

        if (open && open(pip_controller) == VLC_SUCCESS)
        {
            free(mods);
            return pip_controller;
        }
    }

    free(mods);
    vlc_object_delete(pip_controller);
    return NULL;
}

static void DeletePipController( pip_controller_t * pip_controller )
{
    if (pip_controller == NULL)
        return;

    if( pip_controller->ops->close )
    {
        pip_controller->ops->close(pip_controller);
    }

    vlc_object_delete(pip_controller);
}

static int UpdateFormat(vout_display_t *vd, const video_format_t *fmt,
                        vlc_video_context *vctx)
{
    VLCSampleBufferDisplay *sys = (__bridge VLCSampleBufferDisplay*)vd->sys;

    // Display will only work with CVPX video context
    filter_t *converter = NULL;
    if (!vlc_video_context_GetPrivate(vctx, VLC_VIDEO_CONTEXT_CVPX)) {
        converter = CreateCVPXConverter(vd, fmt);
        if (!converter)
            return VLC_EGENERIC;
    }

    DeleteCVPXConverter(sys->converter);
    sys->converter = converter;

    const video_format_t *displayFormat =
        converter != NULL ? &converter->fmt_out.video : fmt;
    [sys.displayModeMatcher matchVideoFormat:displayFormat];
    return VLC_SUCCESS;
}

static int Open (vout_display_t *vd,
                 video_format_t *fmt, vlc_video_context *context)
{
    if (var_InheritBool(vd, "force-darwin-legacy-display")) {
        return VLC_EGENERIC;
    }
    // Display isn't compatible with 360 content hence opening with this kind
    // of projection should fail if display use isn't forced
    if (!vd->obj.force && fmt->projection_mode != PROJECTION_MODE_RECTANGULAR) {
        return VLC_EGENERIC;
    }

    // Display will only work with CVPX video context
    filter_t *converter = NULL;
    if (!vlc_video_context_GetPrivate(context, VLC_VIDEO_CONTEXT_CVPX)) {
        converter = CreateCVPXConverter(vd, fmt);
        if (!converter)
            return VLC_EGENERIC;
    }

    @autoreleasepool {
        VLCSampleBufferDisplay *sys =
            [[VLCSampleBufferDisplay alloc] initWithVoutDisplay:vd];

        if (sys == nil) {
            DeleteCVPXConverter(converter);
            return VLC_ENOMEM;
        }

        sys->converter = converter;

        const video_format_t *displayFormat =
            converter != NULL ? &converter->fmt_out.video : fmt;
        [sys.displayModeMatcher matchVideoFormat:displayFormat];

        vd->sys = (__bridge_retained void*)sys;

        static const struct vlc_display_operations ops = {
            .close = Close,
            .prepare = Prepare,
            .display = Display,
            .update_format = UpdateFormat,
            .video_place_changed = PlacementChanged,
        };

        vd->ops = &ops;

        static const vlc_fourcc_t subfmts[] = {
            VLC_CODEC_ARGB,
            0
        };

        vd->info.subpicture_chromas = subfmts;

        return VLC_SUCCESS;
    }
}

/*
 * Module descriptor
 */

#define FORCE_LEGACY_DISPLAY_TEXT N_("Force fallback to legacy display")
#define FORCE_LEGACY_DISPLAY_LONGTEXT N_( \
    "Triggers an initialization failure to allow fallback to any other legacy display.")

#define HELP_TEXT N_("This display handles hardware decoded pixel buffers "\
                     "and renders them in a view/layer. "\
                     "It can also convert and display software decoded frame buffers. "\
                     "This is the default display for Apple platforms. "\
                     "--force-darwin-legacy-display option can be used to abort the "\
                     "display's initialization and allows fallback to legacy displays like "\
                     "other OpenGL/ES based video outputs.")

vlc_module_begin()
    set_description(N_("CoreMedia sample buffers based video output display"))
    set_subcategory(SUBCAT_VIDEO_VOUT)
    add_bool("force-darwin-legacy-display", false,
             FORCE_LEGACY_DISPLAY_TEXT, FORCE_LEGACY_DISPLAY_LONGTEXT)
        change_volatile()
    set_help(HELP_TEXT)
    set_callback_display(Open, 600)
vlc_module_end()
