// HDiffPatch v5.1.3 (MIT), single-threaded HPatch sources in hdiff/.
// Source archive SHA-256 435c46447e7a1ace0327b67da2ec50a06e7f02d19960a182b493ff2e3f91c2b0.
#define _FILE_OFFSET_BITS 64
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <unistd.h>
#include "hdiff/patch.h"

#ifdef __ANDROID__
#include <jni.h>
#endif

typedef struct {
    int fd;
    hpatch_StreamPos_t written;
#ifdef __ANDROID__
    JNIEnv *env;
    jobject engine;
    jmethodID progress;
#endif
} Output;

static hpatch_BOOL read_at(const hpatch_TStreamInput *stream, hpatch_StreamPos_t offset,
                           unsigned char *data, unsigned char *end) {
    if (offset > stream->streamSize || (size_t)(end - data) > stream->streamSize - offset) return 0;
    const int fd = *(int *)stream->streamImport;
    while (data < end) {
        const ssize_t count = pread(fd, data, end - data, (off_t)offset);
        if (count < 0 && errno == EINTR) continue;
        if (count <= 0) return 0;
        data += count;
        offset += count;
    }
    return 1;
}

static hpatch_BOOL append(const hpatch_TStreamOutput *stream, hpatch_StreamPos_t offset,
                          const unsigned char *data, const unsigned char *end) {
    Output *out = stream->streamImport;
    if (offset != out->written || offset > stream->streamSize ||
        (size_t)(end - data) > stream->streamSize - offset) return 0;
    while (data < end) {
        const ssize_t count = write(out->fd, data, end - data);
        if (count < 0 && errno == EINTR) continue;
        if (count <= 0) return 0;
        data += count;
        out->written += count;
    }
#ifdef __ANDROID__
    JNIEnv *env = out->env;
    jboolean active = (*env)->CallBooleanMethod(env, out->engine, out->progress, (jlong)out->written);
    return !(*env)->ExceptionCheck(env) && active;
#else
    return 1;
#endif
}

static int input(const char *path, int *fd, hpatch_TStreamInput *stream) {
    *fd = open(path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW);
    struct stat info;
    if (*fd < 0 || fstat(*fd, &info) || !S_ISREG(info.st_mode) || info.st_size <= 0) return 0;
    *stream = (hpatch_TStreamInput){.streamImport = fd, .streamSize = info.st_size, .read = read_at};
    return 1;
}

static int reconstruct(const char *source, const char *patch, const char *target, int64_t size, Output *out) {
    int source_fd = -1, patch_fd = -1, ok = 0;
    hpatch_TStreamInput original, delta;
    hpatch_singleCompressedDiffInfo header;
    if (size <= 0 || !input(source, &source_fd, &original) || !input(patch, &patch_fd, &delta)) goto done;
    if (!getSingleCompressedDiffInfo(&header, &delta, 0) || header.compressedSize || header.compressType[0] ||
        header.oldDataSize != original.streamSize || header.newDataSize != (uint64_t)size ||
        header.diffDataPos > delta.streamSize || header.uncompressedSize != delta.streamSize - header.diffDataPos ||
        header.stepMemSize > 256 * 1024 || !header.coverCount || header.coverCount > header.uncompressedSize) goto done;

    // No output file is opened until header bounds agree with the signed sizes.
    out->fd = open(target, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0600);
    if (out->fd < 0) goto done;
    const size_t capacity = (size_t)header.stepMemSize + 3 * 65536;
    unsigned char *cache = malloc(capacity);
    if (cache) {
        const hpatch_TStreamOutput output = {.streamImport = out, .streamSize = size, .write = append};
        ok = patch_single_stream_diff(&output, &original, &delta, header.diffDataPos, delta.streamSize,
            header.coverCount, (size_t)header.stepMemSize, cache, cache + capacity, NULL, hpatch_TRUE) &&
            out->written == output.streamSize && fsync(out->fd) == 0;
        free(cache);
    }
    if (close(out->fd)) ok = 0;
    if (!ok) unlink(target);
done:
    if (patch_fd >= 0) close(patch_fd);
    if (source_fd >= 0) close(source_fd);
    return ok;
}

#ifdef __ANDROID__
JNIEXPORT jint JNICALL Java_app_kumaanime_NativePatchEngine_version(JNIEnv *env, jobject engine) {
    (void)env;
    (void)engine;
    return 1;
}

JNIEXPORT jboolean JNICALL Java_app_kumaanime_NativePatchEngine_apply(
    JNIEnv *env, jobject engine, jstring source, jstring patch, jstring target, jlong size) {
    jclass cls = (*env)->GetObjectClass(env, engine);
    if (!cls) return JNI_FALSE;
    Output out = {.env = env, .engine = engine, .progress = (*env)->GetMethodID(env, cls, "progress", "(J)Z")};
    if (!out.progress) return JNI_FALSE;
    const char *old = (*env)->GetStringUTFChars(env, source, NULL);
    const char *diff = old ? (*env)->GetStringUTFChars(env, patch, NULL) : NULL;
    const char *next = diff ? (*env)->GetStringUTFChars(env, target, NULL) : NULL;
    int ok = next && reconstruct(old, diff, next, size, &out);
    if (next) (*env)->ReleaseStringUTFChars(env, target, next);
    if (diff) (*env)->ReleaseStringUTFChars(env, patch, diff);
    if (old) (*env)->ReleaseStringUTFChars(env, source, old);
    return ok ? JNI_TRUE : JNI_FALSE;
}
#else
int main(int argc, char **argv) {
    if (argc != 5) return 2;
    char *end;
    errno = 0;
    int64_t size = strtoll(argv[4], &end, 10);
    if (*end || errno || size <= 0) return 2;
    Output out = {0};
    return reconstruct(argv[1], argv[2], argv[3], size, &out) ? 0 : 1;
}
#endif
