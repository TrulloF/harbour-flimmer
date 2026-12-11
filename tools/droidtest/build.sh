#!/bin/sh
# Build droidtest inside the Sailfish SDK build target:
#   sfdk build-shell sh tools/droidtest/build.sh
set -e
P=$(sh 3rdparty/build-deps.sh --prefix)
mkdir -p build-droidtest
gcc -O2 -Wall -o build-droidtest/droidtest tools/droidtest/droidtest.c src/droidglue.c \
    -Isrc -I3rdparty/droidmedia/include -I"$P/include" -L"$P/lib" \
    -lavformat -lavcodec -lavutil -ldl -lpthread \
    -Wl,-rpath,/usr/share/harbour-flimmer/lib -Wl,--disable-new-dtags -Wl,-rpath-link,"$P/lib"
echo built build-droidtest/droidtest
