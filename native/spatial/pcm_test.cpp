#include "spatial.h"
#include <algorithm>
#include <array>
#include <cassert>
#include <chrono>
#include <cmath>
#include <cstdio>
#include <limits>
#include <thread>

constexpr float cinema[] = {.72f,1.18f,.75f,.17f,52,1.6f,-.5f,0};
constexpr float off[8]{};
using Block = std::array<float,512>;

static void impulse(int rate) {
    auto s = nova_spatial_create(rate,2);
    assert(s);
    Block l{}, r{};
    l[0] = r[1] = .5f;
    auto original = l;
    assert(nova_spatial_float(s,l.data(),256) == 0 && l == original);
    nova_spatial_set(s,cinema);
    nova_spatial_flush(s);
    assert(nova_spatial_float(s,l.data(),256) == 1);
    nova_spatial_flush(s);
    nova_spatial_float(s,r.data(),256);
    double ipsi = 0, contra = 0;
    int crossPeak = 0;
    for (int i=0; i<256; ++i) {
        assert(l[2*i] == r[2*i+1] && l[2*i+1] == r[2*i]);
        ipsi += l[2*i]*l[2*i];
        contra += l[2*i+1]*l[2*i+1];
        if (std::abs(l[2*i+1]) > std::abs(l[2*crossPeak+1])) crossPeak = i;
    }
    assert(ipsi > contra && contra > 1e-4 && l[0] > .1f);
    assert(crossPeak > rate * .0002 && crossPeak < rate * .0009);
    printf("%d Hz: near %.6f, far %.6f energy; far peak %d frames (%.3f ms)\n",rate,ipsi,contra,crossPeak,1000.*crossPeak/rate);
    Block tail{};
    float room = 0;
    for (int b=0; b<rate/256/10; ++b) {
        tail.fill(0);
        nova_spatial_float(s,tail.data(),256);
        for (float v:tail) room += v*v;
    }
    assert(room > .0001f && room < .01f);
    nova_spatial_flush(s);
    tail.fill(0);
    nova_spatial_float(s,tail.data(),256);
    for (float v:tail) assert(v == 0);
    nova_spatial_set(s,off);
    for (int b=0; b<12; ++b) nova_spatial_float(s,tail.data(),256);
    assert(nova_spatial_float(s,original.data(),256)==0 && original[0]==.5f);
    nova_spatial_destroy(s);
}

static void transition() {
    auto s = nova_spatial_create(48000,2);
    float last = .15f, maxStep = 0;
    Block data;
    for (int b=0; b<36; ++b) {
        if (b == 0 || b == 5 || b == 12) nova_spatial_set(s,cinema);
        if (b == 3 || b == 10 || b == 25) nova_spatial_set(s,off);
        data.fill(.15f);
        nova_spatial_float(s,data.data(),256);
        for (float v : data) {
            maxStep = std::max(maxStep,std::abs(v-last));
            last = v;
        }
    }
    printf("transition max step %.6f\n",maxStep);
    assert(maxStep < .01f && last == .15f);
    int clipped = 0;
    float peak = 0;
    float loud[] = {1,1.6f,1,.35f,75,.5f,3,2};
    nova_spatial_set(s,loud);
    nova_spatial_flush(s);
    for (int b=0; b<100; ++b) {
        for (int i=0; i<512; ++i) data[i] = std::sin((b*512+i)*.27f);
        data[0] = std::numeric_limits<float>::quiet_NaN();
        nova_spatial_float(s,data.data(),256);
        for (float v : data) {
            assert(std::isfinite(v));
            if (std::abs(v) >= 1) ++clipped;
            peak = std::max(peak, std::abs(v));
        }
    }
    printf("full scale: peak %.5f, %d clipped in 51200 samples\n",peak,clipped);
    assert(clipped==0 && peak>.8f);
    nova_spatial_overload(s);
    std::array<int16_t,8> ints{32767,-32768,1,2,3,4,5,6};
    auto orig = ints;
    assert(nova_spatial_i16(s,ints.data(),4)==-1 && ints == orig);
    nova_spatial_destroy(s);
}

static void stress() {
    auto s = nova_spatial_create(48000,2);
    std::thread update([s]{ for (int i=0;i<250;++i) nova_spatial_set(s,i%3?cinema:off); });
    std::array<int16_t,384> pcm{};
    for (int i=0;i<1500;++i) {
        pcm.fill(5000);
        nova_spatial_i16(s,pcm.data(),192);
    }
    update.join();
    nova_spatial_set(s,cinema);
    nova_spatial_flush(s);
    pcm.fill(0); pcm[0] = 10000;
    assert(nova_spatial_i16(s,pcm.data(),192)==1 && pcm[0]!=10000 && pcm[0]!=0);
    nova_spatial_destroy(s);
}

static void bench(bool enabled) {
    auto s = nova_spatial_create(48000,2);
    if (enabled) nova_spatial_set(s,cinema);
    nova_spatial_flush(s);
    using Clock = std::chrono::steady_clock;
    constexpr int blocks = 1000;
    std::array<double,blocks> usec{};
    Block pcm;
    double total = 0;
    int missed = 0;
    for (auto &us : usec) {
        pcm.fill(.1f);
        auto start = Clock::now();
        auto result = nova_spatial_float(s,pcm.data(),256);
        us = std::chrono::duration<double,std::micro>(Clock::now()-start).count();
        assert(result == int(enabled));
        if (us > 256e6/48000) ++missed;
        total += us;
    }
    std::sort(usec.begin(),usec.end());
    printf("%s: %.3f us/block, p99 %.3f us, %.4f%% time budget, %d missed deadlines\n",
           enabled?"cinema":"off",total/blocks,usec[990],total*48000/(blocks*256e4),missed);
    nova_spatial_destroy(s);
}
int main() {
    assert(!nova_spatial_create(8000,2) && !nova_spatial_create(192000,2));
    assert(!nova_spatial_create(48000,1) && !nova_spatial_create(48000,6));
    for (int rate : {32000,44100,48000,88200,96000}) impulse(rate);
    transition(); stress(); bench(false); bench(true);
}
