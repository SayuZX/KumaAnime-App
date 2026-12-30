#include <jni.h>
#include "spatial.h"

#define JNI(name) Java_app_kumaanime_spatial_SpatialAudioProcessor_##name

extern "C" JNIEXPORT jlong JNICALL JNI(create)(JNIEnv *, jobject, jint rate, jint channels) {
    return reinterpret_cast<jlong>(nova_spatial_create(rate,channels));
}

extern "C" JNIEXPORT void JNICALL JNI(configure)(JNIEnv *env, jobject, jlong ptr, jfloatArray values) {
    if (!values || env->GetArrayLength(values) != 8) return;
    float params[8];
    env->GetFloatArrayRegion(values,0,8,params);
    nova_spatial_set(reinterpret_cast<NovaSpatial *>(ptr),params);
}

extern "C" JNIEXPORT void JNICALL JNI(flush)(JNIEnv *, jobject, jlong ptr) {
    nova_spatial_flush(reinterpret_cast<NovaSpatial *>(ptr));
}

extern "C" JNIEXPORT void JNICALL JNI(destroy)(JNIEnv *, jobject, jlong ptr) {
    nova_spatial_destroy(reinterpret_cast<NovaSpatial *>(ptr));
}

extern "C" JNIEXPORT jint JNICALL JNI(process)(JNIEnv *env, jobject, jlong ptr, jobject output, jint size) {
    if (size < 0 || size % 4 || env->GetDirectBufferCapacity(output) < size) return -1;
    auto pcm = static_cast<int16_t *>(env->GetDirectBufferAddress(output));
    return pcm ? nova_spatial_i16(reinterpret_cast<NovaSpatial *>(ptr),pcm,size/4) : -1;
}
