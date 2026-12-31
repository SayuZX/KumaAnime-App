#import "TogetherMedia.h"
#import <AVFoundation/AVFoundation.h>
#import <ReplayKit/ReplayKit.h>
#import <ImageIO/CGImageProperties.h>
#import <math.h>
#import <WebRTC/WebRTC.h>
#if __has_include(<flutter_webrtc/FlutterWebRTCPlugin.h>)
#import <flutter_webrtc/FlutterWebRTCPlugin.h>
#import <flutter_webrtc/AudioManager.h>
#else
@import flutter_webrtc;
#endif

// ReplayKit's in-app path captures Nova only. Never accept microphone or
// application audio buffers: the call already owns the microphone and playout.
@interface TogetherMedia () <RPScreenRecorderDelegate, ExternalAudioProcessingDelegate>
@property(atomic) float micGain;
@property(atomic) BOOL processing;
@property(nonatomic, strong) AudioProcessingAdapter *adapter;
@property(nonatomic, weak) FlutterViewController *controller;
@property(nonatomic, strong) FlutterMethodChannel *channel;
@property(atomic, copy) NSString *streamId;
@property(atomic) BOOL paused;
@property(nonatomic, strong) RTCVideoSource *source;
@property(nonatomic, strong) RTCVideoCapturer *capturer;
@end

@implementation TogetherMedia
- (instancetype)initWithController:(FlutterViewController *)controller {
  if ((self = [super init])) {
    _controller = controller;
    _micGain = 1;
    _channel = [FlutterMethodChannel methodChannelWithName:@"nova/together/media"
                                          binaryMessenger:controller.binaryMessenger];
    __weak TogetherMedia *weakSelf = self;
    [_channel setMethodCallHandler:^(FlutterMethodCall *call, FlutterResult result) {
      [weakSelf handle:call result:result];
    }];
  }
  return self;
}

- (void)handle:(FlutterMethodCall *)call result:(FlutterResult)result {
  RPScreenRecorder *recorder = RPScreenRecorder.sharedRecorder;
  if ([call.method isEqualToString:@"available"]) {
    result(@(recorder.available && !recorder.recording && !self.streamId));
  } else if ([call.method isEqualToString:@"sensitivity"]) {
    self.micGain = fminf(2.f, fmaxf(0.f, [call.arguments floatValue] * 2.f));
    if (!_adapter) {
      _adapter = AudioManager.sharedInstance.capturePostProcessingAdapter;
      [_adapter addProcessing:self];
      self.processing = YES;
    }
    result(@(_adapter != nil));
  } else if ([call.method isEqualToString:@"releaseAudio"]) {
    [_adapter removeProcessing:self];
    _adapter = nil;
    self.micGain = 1.f;
    self.processing = NO;
    result(nil);
  } else if ([call.method isEqualToString:@"capabilities"]) {
    if (@available(iOS 15.0, *)) {
      AVCaptureDevice *camera = [AVCaptureDevice defaultDeviceWithDeviceType:AVCaptureDeviceTypeBuiltInWideAngleCamera
                                                                   mediaType:AVMediaTypeVideo position:AVCaptureDevicePositionFront];
      result(@{@"sensitivity": @YES, @"portrait": @(camera.activeFormat.portraitEffectSupported),
               @"blurred": @(camera.portraitEffectActive),
               @"isolation": @YES,
               @"isolated": @(AVCaptureDevice.activeMicrophoneMode == AVCaptureMicrophoneModeVoiceIsolation)});
    } else {
      result(@{@"sensitivity": @YES});
    }
  } else if ([call.method isEqualToString:@"portrait"] || [call.method isEqualToString:@"isolation"]) {
    if (@available(iOS 15.0, *)) {
      [AVCaptureDevice showSystemUserInterface:[call.method isEqualToString:@"portrait"]
          ? AVCaptureSystemUserInterfaceVideoEffects : AVCaptureSystemUserInterfaceMicrophoneModes];
      result(@YES);
    } else {
      result(@NO);
    }
  } else if ([call.method isEqualToString:@"start"]) {
    [self start:call.arguments result:result];
  } else if ([call.method isEqualToString:@"pause"]) {
    if (![self.streamId isEqualToString:call.arguments[@"id"]]) { result(@NO); return; }
    self.paused = [call.arguments[@"paused"] boolValue];
    result(@YES);
  } else if ([call.method isEqualToString:@"stop"]) {
    if (![self.streamId isEqualToString:call.arguments]) { result(nil); return; }
    self.paused = YES;
    self.streamId = nil;
    recorder.delegate = nil;
    self.capturer = nil;
    self.source = nil;
    if (recorder.recording) {
      [recorder stopCaptureWithHandler:^(NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{ result(nil); });
      }];
    } else {
      result(nil);
    }
  } else {
    result(FlutterMethodNotImplemented);
  }
}

- (void)audioProcessingInitializeWithSampleRate:(size_t)rate channels:(size_t)channels {
  self.processing = rate > 0 && channels > 0;
}

- (void)audioProcessingRelease {
  self.processing = NO;
}

- (void)audioProcessingProcess:(RTCAudioBuffer *)buffer {
  const float gain = self.micGain;
  if (!self.processing || gain == 1.f) return;
  const size_t frames = buffer.frames;
  for (size_t channel = 0; channel < buffer.channels; channel++) {
    float *samples = [buffer rawBufferForChannel:channel];
    for (size_t i = 0; i < frames; i++) {
      samples[i] = fminf(32767.f, fmaxf(-32768.f, samples[i] * gain));
    }
  }
}

- (void)start:(NSDictionary *)args result:(FlutterResult)result {
  RPScreenRecorder *recorder = RPScreenRecorder.sharedRecorder;
  FlutterWebRTCPlugin *plugin = [FlutterWebRTCPlugin instanceForMessenger:_controller.binaryMessenger];
  NSString *streamId = args[@"id"];
  RTCMediaStream *stream = plugin.localStreams[streamId];
  RTCPeerConnectionFactory *factory = plugin.peerConnectionFactory;
  if (self.streamId || recorder.recording || !recorder.available || !stream || !factory || [args[@"audio"] boolValue]) {
    result(@NO);
    return;
  }
  self.streamId = streamId;
  self.paused = NO;
  RTCVideoSource *source = [factory videoSourceForScreenCast:YES];
  RTCVideoCapturer *capturer = [[RTCVideoCapturer alloc] initWithDelegate:source];
  self.source = source;
  self.capturer = capturer;
  int target = [args[@"height"] intValue];
  int fps = [args[@"fps"] intValue];
  __block size_t lastWidth = 0, lastHeight = 0;
  recorder.microphoneEnabled = NO;
  recorder.delegate = self;
  __weak TogetherMedia *weakSelf = self;
  [recorder startCaptureWithHandler:^(CMSampleBufferRef sample, RPSampleBufferType type, NSError *error) {
    TogetherMedia *owner = weakSelf;
    if (owner.paused || ![owner.streamId isEqualToString:streamId]) return;
    if (error) {
      dispatch_async(dispatch_get_main_queue(), ^{ [owner ended:streamId]; });
      return;
    }
    if (type != RPSampleBufferTypeVideo || !sample || !CMSampleBufferIsValid(sample) || !CMSampleBufferDataIsReady(sample)) return;
    CVPixelBufferRef pixels = CMSampleBufferGetImageBuffer(sample);
    if (!pixels) return;
    size_t w = CVPixelBufferGetWidth(pixels), h = CVPixelBufferGetHeight(pixels);
    if (!w || !h) return;
    if (w != lastWidth || h != lastHeight) {
      double scale = MIN(1., MIN((double)target / MIN(w, h), target * 16. / (9. * MAX(w, h))));
      [source adaptOutputFormatToWidth:MAX(2, ((int)(w * scale)) & ~1)
                                 height:MAX(2, ((int)(h * scale)) & ~1) fps:fps];
      lastWidth = w;
      lastHeight = h;
    }
    NSNumber *orientation = (__bridge NSNumber *)CMGetAttachment(sample, (__bridge CFStringRef)RPVideoSampleOrientationKey, NULL);
    RTCVideoRotation rotation = RTCVideoRotation_0;
    switch (orientation.intValue) {
      case kCGImagePropertyOrientationRight: rotation = RTCVideoRotation_90; break;
      case kCGImagePropertyOrientationDown: rotation = RTCVideoRotation_180; break;
      case kCGImagePropertyOrientationLeft: rotation = RTCVideoRotation_270; break;
    }
    CMTime timestamp = CMTimeConvertScale(CMSampleBufferGetPresentationTimeStamp(sample), NSEC_PER_SEC, kCMTimeRoundingMethod_Default);
    RTCVideoFrame *frame = [[RTCVideoFrame alloc] initWithBuffer:[[RTCCVPixelBuffer alloc] initWithPixelBuffer:pixels]
                                                       rotation:rotation timeStampNs:timestamp.value];
    [source capturer:capturer didCaptureVideoFrame:frame];
  } completionHandler:^(NSError *error) {
    dispatch_async(dispatch_get_main_queue(), ^{
      if (error || ![weakSelf.streamId isEqualToString:streamId]) {
        if (!error && recorder.recording) [recorder stopCaptureWithHandler:^(NSError *ignored) {}];
        result(@NO);
        return;
      }
      [stream addVideoTrack:[factory videoTrackWithSource:source trackId:NSUUID.UUID.UUIDString]];
      result(@YES);
    });
  }];
}

- (void)ended:(NSString *)streamId {
  if (![self.streamId isEqualToString:streamId]) return;
  self.paused = YES;
  [_channel invokeMethod:@"ended" arguments:streamId];
}

- (void)screenRecorder:(RPScreenRecorder *)recorder didStopRecordingWithPreviewViewController:(RPPreviewViewController *)preview error:(NSError *)error {
  NSString *streamId = self.streamId;
  dispatch_async(dispatch_get_main_queue(), ^{ [self ended:streamId]; });
}
@end
