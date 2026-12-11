Public C headers of droidmedia (https://github.com/sailfishos/droidmedia,
commit 05f1439f4746fb75e75bfdf92b2955c12fed5364), Apache License 2.0,
Copyright (C) 2014-2015 Jolla Ltd.

Only the headers are used. The library itself is a bionic (Android) library
on the device (`/usr/libexec/droid-hybris/system/lib64/libdroidmedia.so`);
Flimmer loads it at runtime through libhybris (`android_dlopen`), see
`src/droidglue.c`.
