#include "spatial.h"

#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdlib>
#include <ctime>
#include <new>

#if defined(__ARM_NEON)
#include <arm_neon.h>
#elif defined(__SSE2__)
#include <emmintrin.h>
#endif

namespace {
struct Direction {
    float itd;
    int16_t nearEar[64], farEar[64];
};
#include "saf_hrir.inc"

constexpr int taps = 192; // (64 + max ITD + fractional tail) at 96 kHz
constexpr int roomCapacity = 4096;
constexpr unsigned updated = 4;

int64_t nanos() {
    timespec now{};
    clock_gettime(CLOCK_MONOTONIC, &now);
    return static_cast<int64_t>(now.tv_sec) * 1000000000 + now.tv_nsec;
}
static_assert(std::atomic<unsigned>::is_always_lock_free);
struct Kernel {
    float direct[taps]{}, cross[taps]{};
    float dry = 1, early = 0, late = 0, feedback = 0;
};

float bounded(float v, float lo, float hi, float fallback) {
    return std::isfinite(v) ? std::clamp(v, lo, hi) : fallback;
}

// Control thread only. Windowed sinc reconstruction with an anti-alias cutoff
// when downsampling. Preserve FIR DC gain across sample rates.
float sample(const int16_t *ir, float pos, float cutoff) {
    const int left = int(std::floor(pos));
    float sum = 0;
    for (int i = std::max(0, left-7); i <= std::min(63, left+8); ++i) {
        float x = 3.14159265f * (pos - i);
        float sinc = std::abs(x) < 1e-5f ? cutoff : std::sin(x * cutoff) / x;
        sum += ir[i] * sinc * (0.5f + 0.5f * std::cos(x / 8));
    }
    return sum / 32767;
}

Kernel design(const float *v, int rate, int count) {
    Kernel k;
    float mix = bounded(v[0], 0, 1, 0);
    if (mix == 0) return k;
    float width = bounded(v[1], 0, 1.6f, 1);
    float size = bounded(v[2], 0, 1, 0);
    float room = bounded(v[3], 0, 0.35f, 0);
    float angle = (bounded(v[4], 15, 75, 30) - 15) / 5;
    float distance = bounded(v[5], 0.5f, 4, 1);
    float gain = std::pow(10.f, bounded(v[6], -12, 3, 0) / 20);
    int profile = int(bounded(v[7], 0, 2, 0));
    int a = std::min(11, int(angle));
    float frac = angle - a;
    const Direction &p = bank[a], &q = bank[a+1];
    float delay = p.itd + frac * (q.itd - p.itd);
    float step = 48000.f / rate, cutoff = std::min(1.f, 1 / step);
    float wet = mix * gain / std::sqrt(std::max(1.f, (1 + width*width) * 0.5f));
    float level = wet / (1 + 0.17f * (distance - 1));
    float previousNear = 0, previousFar = 0;
    for (int i = 0; i < count; ++i) {
        float t = i * step;
        float near = step * ((1-frac)*sample(p.nearEar, t, cutoff) + frac*sample(q.nearEar, t, cutoff));
        float far = step * ((1-frac)*sample(p.farEar, t-delay, cutoff) + frac*sample(q.farEar, t-delay, cutoff));
        // Broad high-frequency tilt, combined with air absorption; not device EQ calibration.
        float tilt = (profile == 1 ? 0.12f : profile == 2 ? -0.06f : 0.f) + 0.035f*(distance-1);
        float n = near + tilt*(previousNear-near), f = far + tilt*(previousFar-far);
        previousNear = near;
        previousFar = far;
        // Bake mid/side width into two symmetric speaker-to-ear FIRs.
        k.direct[i] = level * 0.5f * (n + f + width*(n - f));
        k.cross[i] = level * 0.5f * (n + f - width*(n - f));
    }
    k.dry = 1 - mix;
    float send = room * wet * (0.65f + 0.2f * distance);
    k.early = send * (0.85f - 0.5f * size);
    k.late = send * (0.15f + 0.5f * size);
    k.feedback = room > 0 ? 0.13f + 0.45f * size : 0;
    return k;
}

struct Stereo { float l, r; };
Stereo convolve(const Kernel &k, const float *l, const float *r, int count) {
#if defined(__ARM_NEON)
    float32x4_t left = vdupq_n_f32(0), right = left;
    for (int i=0; i<count; i+=4) {
        auto x = vld1q_f32(l+i), y = vld1q_f32(r+i);
        auto a = vld1q_f32(k.direct+i), b = vld1q_f32(k.cross+i);
        left = vmlaq_f32(vmlaq_f32(left,x,a),y,b);
        right = vmlaq_f32(vmlaq_f32(right,y,a),x,b);
    }
    auto lr = vpadd_f32(vadd_f32(vget_low_f32(left), vget_high_f32(left)),
                        vadd_f32(vget_low_f32(right), vget_high_f32(right)));
    return {vget_lane_f32(lr,0), vget_lane_f32(lr,1)};
#elif defined(__SSE2__)
    __m128 left = _mm_setzero_ps(), right = left;
    for (int i=0; i<count; i+=4) {
        auto x = _mm_loadu_ps(l+i), y = _mm_loadu_ps(r+i);
        auto a = _mm_loadu_ps(k.direct+i), b = _mm_loadu_ps(k.cross+i);
        left = _mm_add_ps(left, _mm_add_ps(_mm_mul_ps(x,a),_mm_mul_ps(y,b)));
        right = _mm_add_ps(right, _mm_add_ps(_mm_mul_ps(y,a),_mm_mul_ps(x,b)));
    }
    auto sum = [](__m128 x) {
        auto h = _mm_add_ps(x, _mm_movehl_ps(x,x));
        return _mm_cvtss_f32(_mm_add_ss(h, _mm_shuffle_ps(h,h,1)));
    };
    return {sum(left), sum(right)};
#else
    Stereo y{};
    for (int i=0; i<count; ++i) {
        y.l += l[i]*k.direct[i] + r[i]*k.cross[i];
        y.r += r[i]*k.direct[i] + l[i]*k.cross[i];
    }
    return y;
#endif
}

float softLimit(float x, float dry) {
    if (!std::isfinite(x)) return 0;
    const float knee = 0.88f + dry * 0.12f;
    const float excess = std::abs(x) - knee;
    const float range = 0.99f * (1.f - knee);
    return excess <= 0 ? x : std::copysign(knee + range * excess / (range + excess), x);
}
float decode(float v) { return std::isfinite(v) ? std::clamp(v, -4.f, 4.f) : 0; }
float decode(int16_t v) { return v / 32768.f; }
void store(float &out, float v) { out = v; }
void store(int16_t &out, float v) { out = int16_t(std::clamp(std::lrintf(v * 32768), -32768L, 32767L)); }
}

struct NovaSpatial {
    explicit NovaSpatial(int hz) : rate(hz), count(std::min(taps, ((96*hz/48000+3)/4)*4)),
        ramp(hz/40), shortTime(hz*13/1000), longTime(hz*37/1000) {}
    const int rate, count, ramp, shortTime, longTime;
    // Producer, mailbox, consumer own distinct slots, even on rapid slider changes.
    Kernel slots[3], from;
    unsigned writing = 0, reading = 2;
    std::atomic<unsigned> mailbox{1};
    std::atomic<bool> overload{false};
    int remaining = 0, misses = 0, head = 0, write = 0, filled = 0;
    float left[taps*2]{}, right[taps*2]{};
    Stereo room[roomCapacity]{};

    void accept() {
        if (!(mailbox.load(std::memory_order_acquire) & updated)) return;
        const auto &k = slots[reading];
        if (remaining == 0) from = k;
        else {
            const float alpha = 1.f - float(remaining)/ramp;
            auto blend = [alpha](float &v, float end) { v += alpha*(end-v); };
            for (int i=0; i<count; ++i) {
                blend(from.direct[i], k.direct[i]);
                blend(from.cross[i], k.cross[i]);
            }
            blend(from.dry,k.dry); blend(from.early,k.early);
            blend(from.late,k.late); blend(from.feedback,k.feedback);
        }
        reading = mailbox.exchange(reading, std::memory_order_acq_rel) & ~updated;
        remaining = (from.dry == 1 && slots[reading].dry == 1) ? 0 : ramp;
    }

    void clear() {
        head = write = filled = 0;
        std::fill_n(left, 2*taps, 0.f);
        std::fill_n(right, 2*taps, 0.f);
    }

    template<class T> int process(T *pcm, int frames) {
        if (overload.load(std::memory_order_relaxed)) return -1;
        accept();
        const auto &k = slots[reading];
        if (!remaining && k.dry == 1) return 0;
        const auto start = frames >= 64 ? nanos() : 0;
        for (int i=0; i<frames; ++i, pcm+=2) {
            float l = decode(pcm[0]), r = decode(pcm[1]);
            head = head ? head-1 : count-1;
            left[head] = left[head+count] = l;
            right[head] = right[head+count] = r;
            Stereo out = convolve(k, left+head, right+head, count);
            float dry = k.dry, early = k.early, late = k.late, feedback = k.feedback;
            if (remaining) {
                const auto old = convolve(from, left+head, right+head, count);
                float t = float(--remaining)/ramp;
                out.l += (old.l-out.l)*t; out.r += (old.r-out.r)*t;
                dry += (from.dry-dry)*t; early += (from.early-early)*t;
                late += (from.late-late)*t; feedback += (from.feedback-feedback)*t;
                if (!remaining && k.dry == 1) { clear(); break; }
            }
            if (early > 0 || late > 0) {
                auto tap = [this](int offset) -> Stereo {
                    return filled < offset ? Stereo{} : room[(write-offset) & (roomCapacity-1)];
                };
                auto a = tap(shortTime), b = tap(longTime);
                room[write] = {l + feedback*(0.65f*b.r + 0.25f*a.l), r + feedback*(0.65f*b.l + 0.25f*a.r)};
                write = (write+1) & (roomCapacity-1);
                if (filled < longTime) ++filled;
                out.l += early*a.r + late*b.l;
                out.r += early*a.l + late*b.r;
            } else {
                filled = 0;
            }
            auto emit = [dry](T &sample, float orig, float wet) {
                float y = dry*orig + wet;
                // Blend the limiter too, so a full-scale dry signal has no edge at bypass.
                store(sample, softLimit(y, dry));
            };
            emit(pcm[0], l, out.l);
            emit(pcm[1], r, out.r);
        }
        if (frames >= 64) {
            misses = (nanos()-start)*rate > 750000000LL*frames ? misses+1 : 0;
            if (misses >= 4) overload.store(true, std::memory_order_relaxed);
        }
        return 1;
    }
};

NovaSpatial *nova_spatial_create(int rate, int channels) {
    if (channels != 2 || rate < 32000 || rate > 96000) return nullptr;
    // Placement construction avoids pulling libc++'s throwing allocator and
    // exception unwinder into the standalone Android library.
    auto storage = std::malloc(sizeof(NovaSpatial));
    return storage ? new(storage) NovaSpatial(rate) : nullptr;
}
void nova_spatial_destroy(NovaSpatial *s) {
    if (s) s->~NovaSpatial();
    std::free(s);
}
void nova_spatial_set(NovaSpatial *s, const float *values) {
    if (!s || !values) return;
    s->slots[s->writing] = design(values,s->rate,s->count);
    s->writing = s->mailbox.exchange(s->writing | updated, std::memory_order_acq_rel) & ~updated;
}
void nova_spatial_flush(NovaSpatial *s) {
    if (!s) return;
    s->clear();
    s->accept();
    s->remaining = 0;
}
int nova_spatial_float(NovaSpatial *s, float *samples, int frames) {
    return s && samples && frames>0 ? s->process(samples,frames) : 0;
}
int nova_spatial_i16(NovaSpatial *s, int16_t *samples, int frames) {
    return s && samples && frames>0 ? s->process(samples,frames) : 0;
}
void nova_spatial_overload(NovaSpatial *s) {
    if (s) s->overload.store(true, std::memory_order_relaxed);
}
