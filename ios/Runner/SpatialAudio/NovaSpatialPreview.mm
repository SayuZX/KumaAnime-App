#import "NovaSpatialPreview.h"
#import <AVFoundation/AVFoundation.h>
#import <AudioToolbox/AUAudioUnitImplementation.h>

#include "../../../native/spatial/spatial.h"
#include <atomic>
#include <chrono>
#include <cmath>
#include <cstring>
#include <memory>

namespace {
using Clock = std::chrono::steady_clock;
static_assert(std::atomic<int64_t>::is_always_lock_free);
static_assert(std::atomic<unsigned>::is_always_lock_free);
static_assert(std::atomic<bool>::is_always_lock_free);

int64_t nowNanos() {
    return std::chrono::duration_cast<std::chrono::nanoseconds>(Clock::now().time_since_epoch()).count();
}

// One instance per player. AUAudioUnit may vend its block before resources
// are allocated; the block retains this state, never the engine or the unit.
struct RenderState {
    NovaSpatial *processor = nullptr;
    int rate = 0;
    AUAudioFrameCount capacity = 0;
    std::unique_ptr<float[]> scratch;
    std::atomic<int64_t> lastWet{0};
    std::atomic<unsigned> underruns{0};
    std::atomic<bool> failed{false};
    std::atomic<bool> inputLost{false};
    bool wasSilent = false;
    unsigned missingFrames = 0;

    ~RenderState() { nova_spatial_destroy(processor); }

    AUAudioUnitStatus render(AudioUnitRenderActionFlags *flags, const AudioTimeStamp *time,
                             AUAudioFrameCount count, AudioBufferList *out,
                             __unsafe_unretained AURenderPullInputBlock pull) {
        if (!pull || out->mNumberBuffers != 2 || count > capacity) {
            lastWet.store(0, std::memory_order_relaxed);
            failed.store(true, std::memory_order_relaxed);
            return kAudioUnitErr_InvalidParameter;
        }
        // A host may supply null destinations. The upstream node may also
        // replace our pointers, so always return the host's original storage.
        const UInt32 bytes = count * sizeof(float);
        float *dest[2];
        for (unsigned ch = 0; ch < 2; ++ch) {
            auto &b = out->mBuffers[ch];
            if (b.mData && b.mDataByteSize < bytes) return kAudioUnitErr_TooManyFramesToProcess;
            if (!b.mData) b.mData = scratch.get() + ch * capacity;
            b.mDataByteSize = bytes;
            dest[ch] = static_cast<float *>(b.mData);
        }
        const auto status = pull(flags, time, count, 0, out);
        bool missing = status != noErr || out->mNumberBuffers != 2;
        for (unsigned ch = 0; ch < 2 && !missing; ++ch) {
            const auto &b = out->mBuffers[ch];
            missing = !b.mData || b.mDataByteSize < bytes;
        }
        const bool silent = missing || (*flags & kAudioUnitRenderAction_OutputIsSilence);
        if (missing) {
            underruns.fetch_add(1, std::memory_order_relaxed);
            missingFrames += count;
        } else {
            missingFrames = 0;
        }
        out->mNumberBuffers = 2;
        for (unsigned ch = 0; ch < 2; ++ch) {
            auto &b = out->mBuffers[ch];
            if (silent) std::memset(dest[ch], 0, bytes);
            else if (b.mData != dest[ch]) std::memcpy(dest[ch], b.mData, bytes);
            b = {1, bytes, dest[ch]};
        }
        if (silent) {
            *flags |= kAudioUnitRenderAction_OutputIsSilence;
            wasSilent = true;
            lastWet.store(0, std::memory_order_relaxed);
            if (missingFrames >= static_cast<unsigned>(rate)) inputLost.store(true, std::memory_order_relaxed);
            return noErr;
        }
        if (wasSilent) {
            nova_spatial_flush(processor);
            wasSilent = false;
        }
        if (failed.load(std::memory_order_relaxed)) return noErr;
        float *pcm = scratch.get() + 2 * capacity;
        for (unsigned i = 0; i < count; ++i) {
            pcm[2*i] = dest[0][i];
            pcm[2*i+1] = dest[1][i];
        }
        const int result = nova_spatial_float(processor, pcm, static_cast<int>(count));
        if (result == 1) {
            for (unsigned i = 0; i < count; ++i) {
                dest[0][i] = pcm[2*i];
                dest[1][i] = pcm[2*i+1];
            }
        } else if (result < 0) {
            failed.store(true, std::memory_order_relaxed);
        }
        lastWet.store(result == 1 ? nowNanos() : 0, std::memory_order_relaxed);
        return noErr;
    }
};

constexpr AudioComponentDescription component = {kAudioUnitType_Effect, 'NvSp', 'Nova', 0, 0};
}

@interface NovaSpatialUnit : AUAudioUnit {
@public
    std::shared_ptr<RenderState> state;
}
@end

@implementation NovaSpatialUnit {
    AUAudioUnitBusArray *_inputs;
    AUAudioUnitBusArray *_outputs;
}

- (instancetype)initWithComponentDescription:(AudioComponentDescription)description
                                    options:(AudioComponentInstantiationOptions)options
                                      error:(NSError **)error {
    self = [super initWithComponentDescription:description options:options error:error];
    if (!self) return nil;
    AVAudioFormat *format = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:48000 channels:2];
    AUAudioUnitBus *input = [[AUAudioUnitBus alloc] initWithFormat:format error:error];
    if (!input) return nil;
    AUAudioUnitBus *output = [[AUAudioUnitBus alloc] initWithFormat:format error:error];
    if (!output) return nil;
    input.supportedChannelCounts = @[@2];
    output.supportedChannelCounts = @[@2];
    _inputs = [[AUAudioUnitBusArray alloc] initWithAudioUnit:self busType:AUAudioUnitBusTypeInput busses:@[input]];
    _outputs = [[AUAudioUnitBusArray alloc] initWithAudioUnit:self busType:AUAudioUnitBusTypeOutput busses:@[output]];
    state = std::make_shared<RenderState>();
    return self;
}

- (AUAudioUnitBusArray *)inputBusses { return _inputs; }
- (AUAudioUnitBusArray *)outputBusses { return _outputs; }
- (NSArray<NSNumber *> *)channelCapabilities { return @[@2, @2]; }
- (BOOL)canProcessInPlace { return YES; }

- (BOOL)allocateRenderResourcesAndReturnError:(NSError **)error {
    AVAudioFormat *format = _inputs[0].format;
    if (!state->processor || !format.standard || format.channelCount != 2 ||
        format.sampleRate != state->rate || ![format isEqual:_outputs[0].format]) {
        if (error) *error = [NSError errorWithDomain:NSOSStatusErrorDomain code:kAudioUnitErr_FormatNotSupported userInfo:nil];
        return NO;
    }
    state->capacity = self.maximumFramesToRender;
    state->scratch.reset(new (std::nothrow) float[4ull * state->capacity]{});
    if (!state->scratch) {
        if (error) *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:ENOMEM userInfo:nil];
        return NO;
    }
    return [super allocateRenderResourcesAndReturnError:error];
}

- (void)deallocateRenderResources {
    [super deallocateRenderResources];
    state->lastWet.store(0, std::memory_order_relaxed);
    state->scratch.reset();
    state->capacity = 0;
}

- (AUInternalRenderBlock)internalRenderBlock {
    const auto stream = state;
    return ^AUAudioUnitStatus(AudioUnitRenderActionFlags *flags, const AudioTimeStamp *time,
                              AUAudioFrameCount count, NSInteger, AudioBufferList *out,
                              const AURenderEvent *, __unsafe_unretained AURenderPullInputBlock pull) {
        return stream->render(flags, time, count, out, pull);
    };
}
@end

@implementation NovaSpatialPreview {
    AVAudioFile *_file;
    AVAudioPlayerNode *_player;
    NovaSpatialUnit *_unit;
    BOOL _dryFallback;
}

- (instancetype)initWithURL:(NSURL *)url {
    self = [super init];
    if (!self || !url.isFileURL) return nil;
    NSNumber *regular = nil;
    if (![url getResourceValue:&regular forKey:NSURLIsRegularFileKey error:nil] || !regular.boolValue) return nil;
    // AVAudioFile decodes a local Core Audio file, not an AVAsset, playlist or streaming URL.
    _file = [[AVAudioFile alloc] initForReading:url error:nil];
    if (!_file || _file.length <= 0) return nil;
    // Confirm the codec can actually decode this source before taking focus.
    AVAudioPCMBuffer *probe = [[AVAudioPCMBuffer alloc] initWithPCMFormat:_file.processingFormat frameCapacity:1];
    if (!probe || ![_file readIntoBuffer:probe error:nil] || !probe.frameLength) return nil;
    _file.framePosition = 0;
    AVAudioFormat *format = _file.processingFormat;
    if (format.sampleRate <= 0 || format.sampleRate > INT_MAX || !format.channelCount ||
        !std::isfinite(format.sampleRate)) return nil;
    _rate = static_cast<NSInteger>(format.sampleRate);
    _channels = format.channelCount;
    _unsupported = _channels != 2 || !format.standard || format.sampleRate != _rate ||
        _rate < 32000 || _rate > 96000 || (_file.fileFormat.channelCount != 2) ||
        (format.channelLayout && format.channelLayout.layoutTag != kAudioChannelLayoutTag_Stereo);
    return self;
}

- (void)configure:(NSArray<NSNumber *> *)settings {
    if (!_unit || settings.count != 8) return;
    float values[8];
    for (NSUInteger i = 0; i < 8; ++i) values[i] = settings[i].floatValue;
    nova_spatial_set(_unit->state->processor, values);
}

- (AVAudioEngine *)newEngine { return [[AVAudioEngine alloc] init]; }

- (BOOL)openGraphWithEffect:(BOOL)effect settings:(NSArray<NSNumber *> *)settings {
    _engine = [self newEngine];
    _player = [[AVAudioPlayerNode alloc] init];
    [_engine attachNode:_player];
    AVAudioFormat *format = _file.processingFormat;
    AVAudioNode *tail = _player;
    if (effect) {
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            [AUAudioUnit registerSubclass:NovaSpatialUnit.class asComponentDescription:component
                                    name:@"Nova: Spatial" version:1];
        });
        AVAudioUnitEffect *node = [[AVAudioUnitEffect alloc] initWithAudioComponentDescription:component];
        if (![node.AUAudioUnit isKindOfClass:NovaSpatialUnit.class]) return NO;
        _unit = (NovaSpatialUnit *)node.AUAudioUnit;
        _unit->state->rate = static_cast<int>(_rate);
        _unit->state->processor = nova_spatial_create(static_cast<int>(_rate), 2);
        if (!_unit->state->processor) return NO;
        [self configure:settings];
        [_engine attachNode:node];
        [_engine connect:_player to:node format:format];
        tail = node;
    }
    [_engine connect:tail to:_engine.mainMixerNode format:format];
    return [_engine startAndReturnError:nil];
}

- (BOOL)startWithSettings:(NSArray<NSNumber *> *)settings completion:(void (^)(void))completion {
    // AVFAudio raises exceptions for some failed connections (e.g. a vanishing route).
    // Rebuild without the effect only when the effect graph failed before scheduling.
    BOOL effect = !_unsupported;
    for (;;) {
        @try {
            if ([self openGraphWithEffect:effect settings:settings]) break;
        } @catch (NSException *exception) {
            NSLog(@"Nova preview graph rejected: %@", exception.name);
        }
        [self stop];
        if (!effect) return NO;
        effect = NO;
        _dryFallback = YES;
    }
    @try {
        [_player scheduleFile:_file atTime:nil completionCallbackType:AVAudioPlayerNodeCompletionDataPlayedBack
            completionHandler:^(AVAudioPlayerNodeCompletionCallbackType) { completion(); }];
        [_player play];
        return self.playing;
    } @catch (NSException *exception) {
        NSLog(@"Nova preview playback rejected: %@", exception.name);
        [self stop];
        return NO;
    }
}

- (BOOL)playing { return _engine.running && _player.playing; }
- (BOOL)inputLost { return _unit && _unit->state->inputLost.load(std::memory_order_relaxed); }
- (BOOL)failed { return _dryFallback || (_unit && _unit->state->failed.load(std::memory_order_relaxed)); }
- (unsigned)underruns { return _unit ? _unit->state->underruns.load(std::memory_order_relaxed) : 0; }
- (BOOL)processing {
    if (!_unit || !self.playing || self.failed) return NO;
    const auto wet = _unit->state->lastWet.load(std::memory_order_relaxed);
    return wet != 0 && nowNanos() - wet < 200000000;
}

- (void)stop {
    [_engine stop];
    [_player stop];
    _engine = nil;
    _player = nil;
    _unit = nil;
}
@end
