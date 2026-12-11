/*
 * Runtime glue to droidmedia, the Sailfish OS bridge to Android's media
 * codecs. libdroidmedia.so is a bionic library, so it is loaded with
 * libhybris' android_dlopen instead of being linked. Every entry point is
 * resolved on first use; droid_glue_available() checks the whole set
 * once, so callers can fall back to software decoding instead of crashing.
 */

#include "droidglue.h"

/* the droidmedia headers declare some functions with () instead of (void) */
#pragma GCC diagnostic ignored "-Wmissing-prototypes"

#include <dlfcn.h>
#include <pthread.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>

#define DIAG(...) do { if (getenv("FLIMMER_DROID_DEBUG")) fprintf(stderr, "droidglue: " __VA_ARGS__); } while (0)

static void *(*p_android_dlopen)(const char *name, int flags);
static void *(*p_android_dlsym)(void *handle, const char *name);
static const char *(*p_android_dlerror)(void);
static void *g_handle;
static int g_ok;
static pthread_once_t g_once = PTHREAD_ONCE_INIT;

#define SYMS(X) \
    X(DroidMediaCodec *, droid_media_codec_create_decoder, (DroidMediaCodecDecoderMetaData *meta), (meta)) \
    X(bool, droid_media_codec_is_supported, (DroidMediaCodecMetaData *meta, bool encoder), (meta, encoder)) \
    X(void, droid_media_codec_set_callbacks, (DroidMediaCodec *c, DroidMediaCodecCallbacks *cb, void *data), (c, cb, data)) \
    X(void, droid_media_codec_set_data_callbacks, (DroidMediaCodec *c, DroidMediaCodecDataCallbacks *cb, void *data), (c, cb, data)) \
    X(bool, droid_media_codec_start, (DroidMediaCodec *c), (c)) \
    X(void, droid_media_codec_stop, (DroidMediaCodec *c), (c)) \
    X(void, droid_media_codec_destroy, (DroidMediaCodec *c), (c)) \
    X(void, droid_media_codec_queue, (DroidMediaCodec *c, DroidMediaCodecData *d, DroidMediaBufferCallbacks *cb), (c, d, cb)) \
    X(void, droid_media_codec_flush, (DroidMediaCodec *c), (c)) \
    X(void, droid_media_codec_drain, (DroidMediaCodec *c), (c)) \
    X(DroidMediaCodecLoopReturn, droid_media_codec_loop, (DroidMediaCodec *c), (c)) \
    X(void, droid_media_codec_get_output_info, (DroidMediaCodec *c, DroidMediaCodecMetaData *info, DroidMediaRect *crop), (c, info, crop)) \
    X(void, droid_media_colour_format_constants_init, (DroidMediaColourFormatConstants *c), (c)) \
    X(DroidMediaConvert *, droid_media_convert_create, (void), ()) \
    X(void, droid_media_convert_destroy, (DroidMediaConvert *c), (c)) \
    X(bool, droid_media_convert_to_i420, (DroidMediaConvert *c, DroidMediaData *in, void *out), (c, in, out)) \
    X(void, droid_media_convert_set_crop_rect, (DroidMediaConvert *c, DroidMediaRect r, int32_t w, int32_t h), (c, r, w, h)) \
    X(bool, droid_media_convert_is_i420, (DroidMediaConvert *c), (c))

#define DECLARE_PTR(ret, name, params, args) static ret (*p_##name) params;
SYMS(DECLARE_PTR)
/* the Android side exports _droid_media_init (void); droid_media_init()
 * only exists in the glibc-side glue, so it is defined below */
static void (*p__droid_media_init)(void);

static void load(void)
{
    void *hybris = dlopen("libhybris-common.so.1", RTLD_LAZY);
    if (!hybris) {
        DIAG("no libhybris-common: %s\n", dlerror());
        return;
    }
    p_android_dlopen = (void *(*)(const char *, int))dlsym(hybris, "android_dlopen");
    p_android_dlsym = (void *(*)(void *, const char *))dlsym(hybris, "android_dlsym");
    p_android_dlerror = (const char *(*)(void))dlsym(hybris, "android_dlerror");
    if (!p_android_dlopen || !p_android_dlsym)
        return;
    g_handle = p_android_dlopen("libdroidmedia.so", RTLD_NOW);
    if (!g_handle) {
        DIAG("android_dlopen(libdroidmedia.so) failed: %s\n", p_android_dlerror ? p_android_dlerror() : "?");
        return;
    }
#define RESOLVE(ret, name, params, args) \
    p_##name = (ret (*) params)p_android_dlsym(g_handle, #name); \
    if (!p_##name) { DIAG("missing symbol %s (handle %p): %s\n", #name, g_handle, p_android_dlerror ? p_android_dlerror() : "?"); return; }
    SYMS(RESOLVE)
    RESOLVE(void, _droid_media_init, (void), ())
    p__droid_media_init();
    g_ok = 1;
    DIAG("droidmedia ready\n");
}

int droid_glue_available(void)
{
    pthread_once(&g_once, load);
    return g_ok;
}

/* Wrappers: only called after droid_glue_available() returned true. */
#define DEFINE_WRAPPER(ret, name, params, args) \
    ret name params { return p_##name args; }
SYMS(DEFINE_WRAPPER)

bool droid_media_init(void)
{
    return droid_glue_available();
}
