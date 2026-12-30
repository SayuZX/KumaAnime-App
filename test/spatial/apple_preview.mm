#import <AVFoundation/AVFoundation.h>
#import "../../ios/Runner/SpatialAudio/NovaSpatialPreview.h"
#include <cassert>
#include <cmath>
#include <cstdio>

// Use the shipping graph and real file decoder without opening audio hardware.
@interface OfflinePreview : NovaSpatialPreview
@end

@implementation OfflinePreview
- (AVAudioEngine *)newEngine {
    AVAudioEngine *engine = [[AVAudioEngine alloc] init];
    AVAudioFormat *format = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:self.rate channels:self.channels];
    BOOL enabled = [engine enableManualRenderingMode:AVAudioEngineManualRenderingModeOffline
                                             format:format maximumFrameCount:512 error:nil];
    if (!enabled) abort();
    return engine;
}
@end

static void check(int rate, unsigned channels, bool supported) {
    NSString *name = [NSUUID.UUID.UUIDString stringByAppendingPathExtension:@"caf"];
    NSURL *url = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:name]];
    AVAudioFormat *format = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:rate channels:channels];
    AVAudioPCMBuffer *input = [[AVAudioPCMBuffer alloc] initWithPCMFormat:format frameCapacity:8192];
    input.frameLength = input.frameCapacity;
    for (unsigned i = 0; i < input.frameLength; ++i) {
        for (unsigned c = 0; c < channels; ++c) {
            input.floatChannelData[c][i] = c == 0 ? 0.4f * std::sin(0.059f * i) : 0.f;
        }
    }
    @autoreleasepool {
        AVAudioFormat *disk = [[AVAudioFormat alloc] initWithCommonFormat:AVAudioPCMFormatFloat32
                                                              sampleRate:rate channels:channels interleaved:YES];
        AVAudioFile *writer = [[AVAudioFile alloc] initForWriting:url settings:disk.settings error:nil];
        if (![writer writeFromBuffer:input error:nil]) abort();
    }
    OfflinePreview *preview = [[OfflinePreview alloc] initWithURL:url];
    assert(preview && preview.unsupported == !supported && !preview.processing);
    NSArray *dry = @[@0, @1, @0.3, @0.1, @35, @1, @0, @0];
    NSArray *wet = @[@1, @1, @0.3, @0.1, @35, @1, @0, @0];
    if (![preview startWithSettings:dry completion:^{}]) abort();
    assert(preview.engine.isInManualRenderingMode && !preview.failed);
    AVAudioPCMBuffer *out = [[AVAudioPCMBuffer alloc] initWithPCMFormat:format frameCapacity:512];
    float peakCrossfeed = 0;
    for (unsigned block = 0; block < 15; ++block) {
        if (block == 1) [preview configure:wet];
        if (block == 8) [preview configure:dry];
        auto result = [preview.engine renderOffline:512 toBuffer:out error:nil];
        assert(result == AVAudioEngineManualRenderingStatusSuccess && out.frameLength == 512);
        assert(!preview.failed && !preview.underruns);
        if (block == 6) assert(preview.processing == supported);
        if (!supported || block == 0 || block >= 14) {
            assert(!preview.processing);
            for (unsigned c = 0; c < channels; ++c) {
                for (unsigned i = 0; i < out.frameLength; ++i) {
                    assert(out.floatChannelData[c][i] == input.floatChannelData[c][block * 512 + i]);
                }
            }
        } else if (block < 8) {
            for (unsigned i = 0; i < out.frameLength; ++i) {
                peakCrossfeed = std::fmax(peakCrossfeed, std::fabs(out.floatChannelData[1][i]));
            }
        }
    }
    assert(!supported || peakCrossfeed > 0.001f);
    [preview stop];
    assert(!preview.playing && !preview.processing && !preview.engine);
    [NSFileManager.defaultManager removeItemAtURL:url error:nil];
    std::printf("%d Hz, %u ch: peak crossfeed %.6f, original PCM restored\n", rate, channels, peakCrossfeed);
}

int main() {
    @autoreleasepool {
        check(48000, 2, true);
        check(44100, 2, true);
        check(96000, 2, true);
        check(48000, 1, false);
        check(22050, 2, false);
    }
}
