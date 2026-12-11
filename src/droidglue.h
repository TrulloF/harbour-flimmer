#ifndef DROIDGLUE_H
#define DROIDGLUE_H

#include <droidmedia.h>
#include <droidmediacodec.h>
#include <droidmediaconstants.h>
#include <droidmediaconvert.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Loads libdroidmedia through libhybris (once). Returns 1 when all
 * droid_media_* functions used by Flimmer are there and initialized. */
int droid_glue_available(void);

#ifdef __cplusplus
}
#endif

#endif /* DROIDGLUE_H */
