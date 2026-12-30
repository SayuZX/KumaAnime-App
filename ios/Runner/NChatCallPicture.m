#import "NChatCallPicture.h"
#import <AVKit/AVKit.h>
#import <WebRTC/WebRTC.h>
#import <WebRTC/RTCYUVHelper.h>
#if __has_include(<flutter_webrtc/FlutterRTCVideoRenderer.h>)
#import <flutter_webrtc/FlutterRTCVideoRenderer.h>
#else
@import flutter_webrtc;
#endif

// AVKit requires a sample-buffer layer for video calls. Subscribe only while
// PiP is visible; consuming the Flutter texture itself would steal its frames.
@interface NChatVideoSink : NSObject <RTCVideoRenderer>
@property(nonatomic, strong) AVSampleBufferDisplayLayer *layer;
@property(nonatomic, weak) RTCVideoTrack *track;
@property(nonatomic, weak) AVPictureInPictureVideoCallViewController *content;
@end

@implementation NChatVideoSink {
  CVPixelBufferPoolRef _pool;
  CGSize _size;
  dispatch_semaphore_t _drawing;
}

- (instancetype)init {
  if ((self = [super init])) {
    _layer = [AVSampleBufferDisplayLayer layer];
    _layer.videoGravity = AVLayerVideoGravityResizeAspect;
    _drawing = dispatch_semaphore_create(1);
  }
  return self;
}

- (void)dealloc {
  if (_pool) CVPixelBufferPoolRelease(_pool);
}

- (void)setSize:(CGSize)size {
  if (size.width <= 0 || size.height <= 0) return;
  __weak typeof(self) weakSelf = self;
  dispatch_async(dispatch_get_main_queue(), ^{
    weakSelf.content.preferredContentSize = size;
  });
}

- (CVPixelBufferRef)copyBuffer:(RTCVideoFrame *)frame CF_RETURNS_RETAINED {
  if ([frame.buffer isKindOfClass:RTCCVPixelBuffer.class]) {
    return CVPixelBufferRetain(((RTCCVPixelBuffer *)frame.buffer).pixelBuffer);
  }
  id<RTCI420Buffer> source = [frame.buffer toI420];
  CGSize size = CGSizeMake(source.width, source.height);
  if (!_pool || !CGSizeEqualToSize(size, _size)) {
    if (_pool) CVPixelBufferPoolRelease(_pool);
    _pool = NULL;
    _size = size;
    NSDictionary *attributes = @{
      (id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange),
      (id)kCVPixelBufferWidthKey: @(source.width), (id)kCVPixelBufferHeightKey: @(source.height),
      (id)kCVPixelBufferIOSurfacePropertiesKey: @{}
    };
    if (CVPixelBufferPoolCreate(NULL, NULL, (__bridge CFDictionaryRef)attributes, &_pool) != kCVReturnSuccess) return NULL;
  }
  CVPixelBufferRef buffer = NULL;
  NSDictionary *options = @{(id)kCVPixelBufferPoolAllocationThresholdKey: @4};
  if (CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(NULL, _pool, (__bridge CFDictionaryRef)options, &buffer) != kCVReturnSuccess) return NULL;
  CVPixelBufferLockBaseAddress(buffer, 0);
  [RTCYUVHelper I420ToNV12:source.dataY srcStrideY:source.strideY
                      srcU:source.dataU srcStrideU:source.strideU
                      srcV:source.dataV srcStrideV:source.strideV
                      dstY:CVPixelBufferGetBaseAddressOfPlane(buffer, 0)
                dstStrideY:(int)CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
                     dstUV:CVPixelBufferGetBaseAddressOfPlane(buffer, 1)
               dstStrideUV:(int)CVPixelBufferGetBytesPerRowOfPlane(buffer, 1)
                     width:source.width height:source.height];
  CVPixelBufferUnlockBaseAddress(buffer, 0);
  return buffer;
}

- (void)renderFrame:(RTCVideoFrame *)frame {
  if (!frame || dispatch_semaphore_wait(_drawing, DISPATCH_TIME_NOW)) return;
  CVPixelBufferRef buffer = [self copyBuffer:frame];
  CMVideoFormatDescriptionRef format = NULL;
  CMSampleBufferRef sample = NULL;
  if (buffer && CMVideoFormatDescriptionCreateForImageBuffer(NULL, buffer, &format) == noErr) {
    CMSampleTimingInfo timing = {kCMTimeInvalid, CMClockGetTime(CMClockGetHostTimeClock()), kCMTimeInvalid};
    CMSampleBufferCreateReadyWithImageBuffer(NULL, buffer, format, &timing, &sample);
    CFRelease(format);
  }
  if (buffer) CVPixelBufferRelease(buffer);
  if (!sample) {
    dispatch_semaphore_signal(_drawing);
    return;
  }
  CFArrayRef attachments = CMSampleBufferGetSampleAttachmentsArray(sample, true);
  CFDictionarySetValue((CFMutableDictionaryRef)CFArrayGetValueAtIndex(attachments, 0),
                       kCMSampleAttachmentKey_DisplayImmediately, kCFBooleanTrue);
  RTCVideoRotation rotation = frame.rotation;
  dispatch_async(dispatch_get_main_queue(), ^{
    AVSampleBufferDisplayLayer *layer = self.layer;
    if (layer.status == AVQueuedSampleBufferRenderingStatusFailed) [layer flush];
    if (self.track && layer.readyForMoreMediaData) {
      [CATransaction begin];
      [CATransaction setDisableActions:YES];
      layer.affineTransform = CGAffineTransformMakeRotation(rotation * M_PI / 180.0);
      layer.frame = layer.superlayer.bounds;
      [CATransaction commit];
      [layer enqueueSampleBuffer:sample];
    }
    CFRelease(sample);
    dispatch_semaphore_signal(self->_drawing);
  });
}
@end

@interface NChatCallPicture () <AVPictureInPictureControllerDelegate>
@end

@implementation NChatCallPicture {
  __weak FlutterViewController *_source;
  AVPictureInPictureVideoCallViewController *_content;
  AVPictureInPictureController *_pip;
  RTCVideoTrack *_track;
  NChatVideoSink *_sink;
}

- (instancetype)initWithController:(FlutterViewController *)controller {
  if ((self = [super init])) _source = controller;
  return self;
}

- (BOOL)supported {
  return AVPictureInPictureController.isPictureInPictureSupported;
}

- (void)setTexture:(NSNumber *)texture {
  if (!texture || !_source || !self.supported) { [self stop]; return; }
  FlutterWebRTCPlugin *plugin = [FlutterWebRTCPlugin instanceForMessenger:_source.binaryMessenger];
  RTCVideoTrack *track = plugin.renders[texture].videoTrack;
  if (!track) { [self stop]; return; }
  if (!_pip) {
    _content = [AVPictureInPictureVideoCallViewController new];
    _content.preferredContentSize = CGSizeMake(300, 400);
    AVPictureInPictureControllerContentSource *source = [[AVPictureInPictureControllerContentSource alloc]
        initWithActiveVideoCallSourceView:_source.view contentViewController:_content];
    _pip = [[AVPictureInPictureController alloc] initWithContentSource:source];
    _pip.delegate = self;
    _pip.canStartPictureInPictureAutomaticallyFromInline = YES;
  }
  if (_track != track) {
    [self detach];
    _track = track;
    if (_pip.pictureInPictureActive) [self attach];
  }
}

- (BOOL)enter {
  if (!_pip.pictureInPicturePossible || !_track) return NO;
  [_pip startPictureInPicture];
  return YES;
}

- (void)attach {
  if (_sink || !_track) return;
  _sink = [NChatVideoSink new];
  _sink.track = _track;
  _sink.content = _content;
  _sink.layer.frame = _content.view.bounds;
  [_content.view.layer addSublayer:_sink.layer];
  [_track addRenderer:_sink];
}

- (void)detach {
  if (!_sink) return;
  [_track removeRenderer:_sink];
  _sink.track = nil;
  [_sink.layer flushAndRemoveImage];
  [_sink.layer removeFromSuperlayer];
  _sink = nil;
}

- (void)stop {
  if (_pip.pictureInPictureActive && self.visibilityChanged) self.visibilityChanged(NO);
  _pip.delegate = nil;
  [_pip stopPictureInPicture];
  [self detach];
  _track = nil;
  _pip = nil;
  _content = nil;
}

- (void)pictureInPictureControllerWillStartPictureInPicture:(AVPictureInPictureController *)controller {
  [self attach];
}

- (void)pictureInPictureControllerDidStartPictureInPicture:(AVPictureInPictureController *)controller {
  if (controller == _pip && self.visibilityChanged) self.visibilityChanged(YES);
}

- (void)pictureInPictureControllerDidStopPictureInPicture:(AVPictureInPictureController *)controller {
  if (controller != _pip) return;
  [self detach];
  if (self.visibilityChanged) self.visibilityChanged(NO);
}

- (void)pictureInPictureController:(AVPictureInPictureController *)controller
 failedToStartPictureInPictureWithError:(NSError *)error {
  [self detach];
}

- (void)pictureInPictureController:(AVPictureInPictureController *)controller
 restoreUserInterfaceForPictureInPictureStopWithCompletionHandler:(void (^)(BOOL))completion {
  BOOL available = controller == _pip && _source.view.window != nil;
  if (available && self.restoreCall) self.restoreCall();
  completion(available);
}
@end
