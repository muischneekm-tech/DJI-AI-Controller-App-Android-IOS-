//
//  DroneGuardCompat.m
//  DroneGuard
//

#import "DroneGuardCompat.h"

#pragma mark - YUV -> CVPixelBuffer

/// Kopiert die YUV-Ebenen eines Frames in einen bi-planaren YUV420-Buffer.
///
/// Annahmen (aus `DJIStreamCommon.h`):
/// - Planar (FrameType 0): Y in `luma`, U in `chromaB`, V in `chromaR`.
/// - Semi-planar (FrameType 1): Y in `luma`, CrCb verschachtelt in `chromaB`.
/// - Die Ebenen sind dicht gepackt, die Zeilenlaenge entspricht der
///   Bildbreite. `lumaSlice`/`chromaBSlice`/`chromaRSlice` beschreiben die
///   Slicing-Info des Decoders, nicht den Zeilenabstand.
static BOOL DGCopyFrameToPixelBuffer(VideoFrameYUV *frame,
                                     CVPixelBufferRef buffer,
                                     int width,
                                     int height) {
    const uint8_t *srcY = frame->luma;
    if (srcY == NULL) { return NO; }

    void *dstY = CVPixelBufferGetBaseAddressOfPlane(buffer, 0);
    const size_t dstYStride = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0);
    if (dstY == NULL) { return NO; }

    for (int row = 0; row < height; row++) {
        memcpy((uint8_t *)dstY + (size_t)row * dstYStride, srcY + (size_t)row * width, (size_t)width);
    }

    void *dstUV = CVPixelBufferGetBaseAddressOfPlane(buffer, 1);
    const size_t dstUVStride = CVPixelBufferGetBytesPerRowOfPlane(buffer, 1);
    if (dstUV == NULL) { return NO; }

    const int chromaWidth = width / 2;
    const int chromaHeight = height / 2;

    if (frame->chromaR != NULL && frame->chromaB != NULL) {
        // Planar: Zielformat ist CbCr, also U (=Cb) zuerst, dann V (=Cr).
        const uint8_t *srcU = frame->chromaB;
        const uint8_t *srcV = frame->chromaR;
        for (int row = 0; row < chromaHeight; row++) {
            uint8_t *out = (uint8_t *)dstUV + (size_t)row * dstUVStride;
            const uint8_t *u = srcU + (size_t)row * chromaWidth;
            const uint8_t *v = srcV + (size_t)row * chromaWidth;
            for (int col = 0; col < chromaWidth; col++) {
                out[col * 2 + 0] = u[col];
                out[col * 2 + 1] = v[col];
            }
        }
        return YES;
    }

    if (frame->chromaB != NULL) {
        // Semi-planar: DJI legt CrCb ab, das Zielformat will CbCr.
        // Daher wird jedes Paar vertauscht.
        const uint8_t *src = frame->chromaB;
        for (int row = 0; row < chromaHeight; row++) {
            uint8_t *out = (uint8_t *)dstUV + (size_t)row * dstUVStride;
            const uint8_t *in = src + (size_t)row * width;
            for (int col = 0; col < chromaWidth; col++) {
                out[col * 2 + 0] = in[col * 2 + 1];
                out[col * 2 + 1] = in[col * 2 + 0];
            }
        }
        return YES;
    }

    return NO;
}

static CVPixelBufferRef DGCreatePixelBufferFromFrame(VideoFrameYUV *frame) {
    if (frame == NULL) { return NULL; }

    const int width = frame->width & ~1;   // YUV420 braucht gerade Kanten
    const int height = frame->height & ~1;
    if (width <= 0 || height <= 0) { return NULL; }

    CVPixelBufferRef buffer = NULL;
    const OSType format = kCVPixelFormatType_420YpCbCr8BiPlanarFullRange;
    if (CVPixelBufferCreate(kCFAllocatorDefault,
                            (size_t)width,
                            (size_t)height,
                            format,
                            NULL,
                            NULL,
                            &buffer) != kCVReturnSuccess) {
        return NULL;
    }

    if (CVPixelBufferLockBaseAddress(buffer, 0) != kCVReturnSuccess) {
        CVPixelBufferRelease(buffer);
        return NULL;
    }

    const BOOL copied = DGCopyFrameToPixelBuffer(frame, buffer, width, height);

    CVPixelBufferUnlockBaseAddress(buffer, 0);

    if (!copied) {
        CVPixelBufferRelease(buffer);
        return NULL;
    }
    return buffer;
}

#pragma mark - DGFrameBridge

@interface DGFrameBridge ()
@property (nonatomic, copy) void (^handler)(CVPixelBufferRef, int32_t, int32_t, uint8_t);
@end

@implementation DGFrameBridge

- (instancetype)initWithHandler:(void (^)(CVPixelBufferRef, int32_t, int32_t, uint8_t))handler {
    self = [super init];
    if (self) {
        _handler = [handler copy];
    }
    return self;
}

#pragma mark VideoFrameProcessor

- (BOOL)videoProcessorEnabled {
    return YES;
}

- (void)videoProcessFrame:(VideoFrameYUV *)frame {
    if (frame == NULL || self.handler == nil) { return; }

    CVPixelBufferRef buffer = DGCreatePixelBufferFromFrame(frame);
    if (buffer == NULL) { return; }

    self.handler(buffer, (int32_t)frame->width, (int32_t)frame->height, frame->frameType);

    CVPixelBufferRelease(buffer);
}

@end

#pragma mark - DroneGuardCompat

@implementation DroneGuardCompat

+ (nonnull DJIGimbalRotation *)makeGimbalRotationWithPitch:(nullable NSNumber *)pitch
                                                     roll:(nullable NSNumber *)roll
                                                      yaw:(nullable NSNumber *)yaw
                                                     time:(NSTimeInterval)time
                                                     mode:(NSInteger)mode
                                                   ignore:(BOOL)ignore {
    return [DJIGimbalRotation gimbalRotationWithPitchValue:pitch
                                                rollValue:roll
                                                 yawValue:yaw
                                                     time:time
                                                     mode:(DJIGimbalRotationMode)mode
                                                   ignore:ignore];
}

+ (void)rotateGimbal:(nonnull DJIGimbal *)gimbal
           rotation:(nonnull DJIGimbalRotation *)rotation
          completion:(nullable DJICompletionBlock)completion {
    [gimbal rotateWithRotation:rotation withCompletion:completion];
}

+ (void)sendVirtualStickData:(DJIVirtualStickFlightControlData)data
                  toController:(nonnull DJIFlightController *)controller
                   completion:(nullable DJICompletionBlock)completion {
    [controller sendVirtualStickFlightControlData:data withCompletion:completion];
}

+ (void)startGoHomeWithController:(nonnull DJIFlightController *)controller
                       completion:(nullable DJICompletionBlock)completion {
    [controller startGoHomeWithCompletion:completion];
}

+ (void)cancelGoHomeWithController:(nonnull DJIFlightController *)controller
                         completion:(nullable DJICompletionBlock)completion {
    [controller cancelGoHomeWithCompletion:completion];
}

+ (void)startShootPhotoWithCamera:(nonnull DJICamera *)camera
                         completion:(nullable DJICompletionBlock)completion {
    [camera startShootPhotoWithCompletion:completion];
}

@end
