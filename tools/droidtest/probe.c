/* probe: tries ways of loading libdroidmedia through libhybris */
#include <dlfcn.h>
#include <stdio.h>
int main(int argc, char **argv)
{
    const char *lib = argc > 1 ? argv[1] : "libdroidmedia.so";
    int flags = argc > 2 ? 1 : 2; /* any 2nd arg: RTLD_LAZY */
    void *h = dlopen("libhybris-common.so.1", RTLD_LAZY);
    void *(*o)(const char *, int) = dlsym(h, "android_dlopen");
    void *(*s)(void *, const char *) = dlsym(h, "android_dlsym");
    const char *(*e)(void) = dlsym(h, "android_dlerror");
    printf("hybris %p open %p sym %p err %p\n", h, (void *)o, (void *)s, (void *)e);
    void *dm = o(lib, flags);
    printf("dlopen(%s, %d) = %p err=%s\n", lib, flags, dm, e ? e() : "");
    const char *names[] = { "droid_media_init", "droid_media_codec_start", "droid_media_camera_get_number_of_cameras" };
    for (int i = 0; i < 3; i++) {
        void *p = s(dm, names[i]);
        printf("  %s = %p err=%s\n", names[i], p, e ? e() : "");
    }
    void *lc = o("libc.so", 2);
    printf("libc %p, malloc=%p\n", lc, lc ? s(lc, "malloc") : NULL);
    return 0;
}
