#!/bin/bash
# Builds the private playback stack of Flimmer:
#   dav1d (AV1), uchardet (subtitle charset detection), libssh (SFTP),
#   libsmb2 (SMB shares, used by the app itself), libass (ASS/SSA subtitles),
#   FFmpeg (all decoders) and libmpv.
#
# Jolla's system FFmpeg is built with a decoder whitelist (no HEVC, no AV1
# via dav1d, no E-AC3/DTS/TrueHD, no VC-1/WMV, no DVD/DVB subtitles, no
# bitstream filters), so we build our own and ship it in
# /usr/share/harbour-flimmer/lib. The sonames (libavcodec.so.60 etc.) differ
# from the system ones (.so.59), so both can coexist.
#
# Runs inside the Sailfish SDK build engine (called from %build of the spec).
# Build trees and the install prefix live on the VM's own disk, not on the
# shared (OneDrive) folder. Each package has its own stamp, so a finished
# package is not rebuilt and an aborted build resumes where it stopped.
#
# Usage: build-deps.sh            build missing packages, print the prefix
#        build-deps.sh --prefix   only print the prefix

set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
TARBALLS=$HERE/tarballs
ARCH=$(uname -m)
WORK=${FLIMMER_DEPS_WORK:-/home/mersdk/flimmer-deps/$ARCH}
PREFIX=$WORK/prefix
BUILD=$WORK/build
RUNTIME_LIBDIR=${RUNTIME_LIBDIR:-/usr/share/harbour-flimmer/lib}
JOBS=${JOBS:-$(nproc)}

FFMPEG=ffmpeg-6.1.7
# bump when 3rdparty/ffmpeg-droid, 3rdparty/ffmpeg-patches or src/droidglue.*
# change, to rebuild FFmpeg
FFMPEG_STAMP=$FFMPEG-droid5
DAV1D=dav1d-1.4.3
LIBASS=libass-0.17.3
UCHARDET=uchardet-0.0.8
LIBSSH=libssh-0.11.5
LIBSMB2=libsmb2-6.3
MPV=mpv-0.36.0
# mpv is built again for every FFmpeg version; bump when 3rdparty/mpv-patches
# changes
MPV_STAMP=$MPV-$FFMPEG-p4

if [ "${1:-}" = "--prefix" ]; then
    echo "$PREFIX"
    exit 0
fi

mkdir -p "$PREFIX" "$BUILD"

export PKG_CONFIG_PATH=$PREFIX/lib/pkgconfig
export CFLAGS="-O2 -pipe -fPIC -I$PREFIX/include"
export CXXFLAGS="$CFLAGS"
# Absolute DT_RPATH (not RUNPATH) so the bundled libraries find each other
# without LD_LIBRARY_PATH, also when the app is started by the booster.
export LDFLAGS="-L$PREFIX/lib -Wl,-rpath,$RUNTIME_LIBDIR -Wl,--disable-new-dtags -Wl,-rpath-link,$PREFIX/lib"

log() { echo "==== [flimmer-deps] $*"; }

# unpack <tarball-basename-without-ext> -> cd into fresh source dir
unpack() {
    local name=$1 tb
    tb=$(ls "$TARBALLS/$name".tar.* 2>/dev/null | head -1)
    [ -n "$tb" ] || { echo "missing tarball for $name in $TARBALLS" >&2; exit 1; }
    rm -rf "${BUILD:?}/$name"
    mkdir -p "$BUILD/$name"
    tar -xf "$tb" -C "$BUILD/$name" --strip-components=1
    cd "$BUILD/$name"
}

# done_pkg <name> [stamp]: mark finished and free the VM disk
done_pkg() {
    cd "$BUILD"
    rm -rf "${BUILD:?}/$1"
    touch "$PREFIX/.stamp-${2:-$1}"
    log "$1 installed"
}

need() { [ ! -e "$PREFIX/.stamp-$1" ]; }

# drop_old <library>...: remove files of an earlier version; the specs pack
# every lib*.so.* they find
drop_old() {
    local l
    for l in "$@"; do rm -f "${PREFIX:?}/lib/$l".so*; done
}

if need $DAV1D; then
    log "building $DAV1D"
    unpack $DAV1D
    meson setup _build --prefix="$PREFIX" --libdir=lib --buildtype=release \
        -Ddefault_library=shared -Denable_tools=false -Denable_tests=false \
        -Denable_examples=false
    ninja -C _build -j"$JOBS" install
    done_pkg $DAV1D
fi

if need $UCHARDET; then
    log "building $UCHARDET"
    unpack $UCHARDET
    cmake -S . -B _build -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_INSTALL_PREFIX="$PREFIX" -DCMAKE_INSTALL_LIBDIR=lib \
        -DBUILD_BINARY=OFF -DBUILD_STATIC=OFF \
        -DCMAKE_SHARED_LINKER_FLAGS="$LDFLAGS"
    make -C _build -j"$JOBS" install
    done_pkg $UCHARDET
fi

if need $LIBSSH; then
    log "building $LIBSSH"
    unpack $LIBSSH
    cmake -S . -B _build -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_INSTALL_PREFIX="$PREFIX" -DCMAKE_INSTALL_LIBDIR=lib \
        -DWITH_GSSAPI=OFF -DWITH_SERVER=OFF -DWITH_EXAMPLES=OFF \
        -DUNIT_TESTING=OFF -DWITH_PCAP=OFF -DWITH_SFTP=ON -DWITH_ZLIB=ON \
        -DCMAKE_SHARED_LINKER_FLAGS="$LDFLAGS"
    make -C _build -j"$JOBS"
    drop_old libssh
    make -C _build install
    done_pkg $LIBSSH
fi

if need $LIBSMB2; then
    log "building $LIBSMB2"
    unpack $LIBSMB2
    cmake -S . -B _build -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_INSTALL_PREFIX="$PREFIX" -DCMAKE_INSTALL_LIBDIR=lib \
        -DINSTALL_LIB_DIR="$PREFIX/lib" -DINSTALL_CMAKE_DIR="$PREFIX/lib/cmake/libsmb2" \
        -DINSTALL_PKGCONFIG_DIR="$PREFIX/lib/pkgconfig" \
        -DBUILD_SHARED_LIBS=ON -DENABLE_EXAMPLES=OFF \
        -DENABLE_LIBKRB5=OFF -DENABLE_GSSAPI=OFF \
        -DCMAKE_SHARED_LINKER_FLAGS="$LDFLAGS"
    make -C _build -j"$JOBS"
    drop_old libsmb2
    make -C _build install
    done_pkg $LIBSMB2
fi

if need $LIBASS; then
    log "building $LIBASS"
    unpack $LIBASS
    ./configure --prefix="$PREFIX" --libdir="$PREFIX/lib" \
        --enable-shared --disable-static --enable-fontconfig
    make -j"$JOBS" install
    done_pkg $LIBASS
fi

# Adds the droidmedia hardware decoders (h264_droid, hevc_droid, vp9_droid)
# to the unpacked FFmpeg tree. configure picks decoders up from allcodecs.c.
patch_ffmpeg_droid() {
    cp "$HERE/ffmpeg-droid/droidmediadec.c" "$HERE/../src/droidglue.c" \
       "$HERE/../src/droidglue.h" libavcodec/
    sed -i '/^extern const FFCodec ff_h264_mediacodec_decoder;/i\
extern const FFCodec ff_h264_droid_decoder;\
extern const FFCodec ff_hevc_droid_decoder;\
extern const FFCodec ff_vp9_droid_decoder;' libavcodec/allcodecs.c
    grep -q ff_hevc_droid_decoder libavcodec/allcodecs.c
    cat >> libavcodec/Makefile <<'MK'
OBJS-$(CONFIG_H264_DROID_DECODER)      += droidmediadec.o droidglue.o
OBJS-$(CONFIG_HEVC_DROID_DECODER)      += droidmediadec.o droidglue.o
OBJS-$(CONFIG_VP9_DROID_DECODER)       += droidmediadec.o droidglue.o
MK
    sed -i '/^h264_mediacodec_decoder_deps=/i\
h264_droid_decoder_select="h264_mp4toannexb_bsf"\
hevc_droid_decoder_select="hevc_mp4toannexb_bsf"' configure
}

if need $FFMPEG_STAMP; then
    log "building $FFMPEG"
    unpack $FFMPEG
    patch_ffmpeg_droid
    # backports and fixes (HLS WebVTT subtitles, SFTP host keys, FTPS), applied in name order
    for p in "$HERE"/ffmpeg-patches/*.patch; do
        log "applying $(basename "$p")"
        patch -p1 --no-backup-if-mismatch < "$p"
    done
    ./configure --prefix="$PREFIX" --libdir="$PREFIX/lib" \
        --enable-shared --disable-static --enable-pic \
        --disable-programs --disable-doc --disable-debug \
        --enable-version3 --enable-network \
        --enable-openssl --enable-libdav1d --enable-libssh \
        --disable-avdevice --disable-postproc \
        --disable-encoders --enable-encoder=png,mjpeg \
        --disable-muxers \
        --disable-indevs --disable-outdevs \
        --disable-vulkan --disable-vaapi --disable-vdpau \
        --disable-xlib --disable-libxcb --disable-sdl2 \
        --extra-cflags="-I$PREFIX/include -I$HERE/droidmedia/include" \
        --extra-ldflags="$LDFLAGS"
    grep -q "CONFIG_HEVC_DROID_DECODER 1" config_components.h
    make -j"$JOBS"
    drop_old libavcodec libavformat libavutil libavfilter libswscale libswresample
    make install
    done_pkg $FFMPEG $FFMPEG_STAMP
fi

if need $MPV_STAMP; then
    log "building $MPV"
    unpack $MPV
    for p in "$HERE"/mpv-patches/*.patch; do
        log "applying $(basename "$p")"
        patch -p1 --no-backup-if-mismatch < "$p"
    done
    meson setup _build --prefix="$PREFIX" --libdir=lib --buildtype=release \
        -Dlibmpv=true -Dcplayer=false -Dtests=false -Dbuild-date=false \
        -Dgl=enabled -Dplain-gl=enabled -Dpulse=enabled \
        -Duchardet=enabled -Diconv=enabled -Dzlib=enabled \
        -Dlua=disabled -Djavascript=disabled -Dlibarchive=disabled \
        -Dlibbluray=disabled -Ddvdnav=disabled -Dcdda=disabled \
        -Ddvbin=disabled -Dlibavdevice=disabled -Drubberband=disabled \
        -Dvapoursynth=disabled -Dzimg=disabled -Dlcms2=disabled \
        -Djpeg=disabled -Dsdl2=disabled -Dsdl2-audio=disabled \
        -Dsdl2-video=disabled -Dsdl2-gamepad=disabled \
        -Dalsa=disabled -Djack=disabled -Dopenal=disabled \
        -Dpipewire=disabled -Doss-audio=disabled -Dopensles=disabled \
        -Dx11=disabled -Dwayland=disabled -Ddrm=disabled -Dgbm=disabled \
        -Degl=disabled -Dvulkan=disabled -Dlibplacebo=disabled \
        -Dshaderc=disabled -Dspirv-cross=disabled -Dvaapi=disabled \
        -Dvdpau=disabled -Dcaca=disabled -Dsixel=disabled \
        -Dcplugins=disabled -Dmanpage-build=disabled \
        -Dhtml-build=disabled -Dpdf-build=disabled
    ninja -C _build -j"$JOBS" install
    done_pkg $MPV $MPV_STAMP
fi

# License texts of the bundled libraries, packed by the specs of Flimmer and
# Mattscheibe into /usr/share/<app>/licenses. Cheap, so done on every run.
LICDIR=$PREFIX/share/licenses
rm -rf "$LICDIR"
for name in $FFMPEG $DAV1D $LIBASS $UCHARDET $LIBSSH $LIBSMB2 $MPV; do
    tb=$(ls "$TARBALLS/$name".tar.* 2>/dev/null | head -1)
    [ -n "$tb" ] || continue
    mkdir -p "$LICDIR/$name"
    tar -xf "$tb" -C "$LICDIR/$name" --strip-components=1 \
        --wildcards --no-wildcards-match-slash \
        '*/COPYING*' '*/LICENSE*' '*/LICENCE*' '*/Copyright' 2>/dev/null || true
done
log "license texts in $LICDIR"

log "all dependencies present in $PREFIX"
