# Flimmer

A lean video player for Sailfish OS, based on **libmpv** with its **own FFmpeg**.

Sailfish OS's system FFmpeg is built with a decoder whitelist: no HEVC/H.265,
no AV1 via dav1d, no E-AC3, DTS or TrueHD, no VC-1/WMV, no DVD/DVB subtitles
and no bitstream filters. Every player that uses it (including mpv from Chum)
inherits these gaps. Flimmer ships a full FFmpeg and libmpv privately in
`/usr/share/harbour-flimmer/lib`. Their sonames (`libavcodec.so.60`, …) differ
from the system ones (`.so.59`), so nothing on the system is replaced.

## Features

- Practically every container and codec FFmpeg knows: HEVC, AV1 (dav1d), VP9,
  H.264, MPEG-2/4, VC-1, WMV, E-AC3, DTS, TrueHD, FLAC, Opus …
- Subtitles: embedded and external SRT, ASS/SSA (full libass styling), WebVTT,
  PGS, DVD/DVB, with charset detection (uchardet), delay, size and position.
  External files with the same name next to the video are loaded automatically,
  also on FTP/SFTP.
- Audio and subtitle track selection, preferring the system language, then English
- Sources: local files (media library or file browser), HTTP(S), HLS, DASH,
  FTP, SFTP, RTSP, RTMP, UDP; an FTP/SFTP browser with saved servers;
  "Open with" from other apps
- Resumes each file where you stopped (with its track choices)
- Chapters, playback speed, fit/fill/stretch, double tap to seek, playlist of
  a folder with auto-next, cover play/pause, screen kept on while playing

## Layout

| Path | Contents |
|---|---|
| `3rdparty/build-deps.sh` | builds dav1d, uchardet, libssh, libass, FFmpeg 6.1 and libmpv 0.36 |
| `3rdparty/tarballs/` | source tarballs (not in git, see below) |
| `src/mpvobject.*` | QML item `MpvPlayer`: libmpv + OpenGL render API in a `QQuickFramebufferObject` |
| `src/remotebrowser.*` | QML model `RemoteBrowser`: FTP/SFTP listing with FFmpeg's `avio_open_dir` |
| `qml/` | Silica UI |

mpv 0.36 is the last release that does not require libplacebo.

## Building

Get the tarballs once:

```bash
cd 3rdparty/tarballs
curl -LO https://ffmpeg.org/releases/ffmpeg-6.1.7.tar.xz
curl -L -o dav1d-1.4.3.tar.bz2 https://code.videolan.org/videolan/dav1d/-/archive/1.4.3/dav1d-1.4.3.tar.bz2
curl -LO https://github.com/libass/libass/releases/download/0.17.3/libass-0.17.3.tar.xz
curl -LO https://www.freedesktop.org/software/uchardet/releases/uchardet-0.0.8.tar.xz
curl -LO https://www.libssh.org/files/0.11/libssh-0.11.5.tar.xz
curl -L -o mpv-0.36.0.tar.gz https://github.com/mpv-player/mpv/archive/refs/tags/v0.36.0.tar.gz
```

Then build the RPM:

```bash
/c/SailfishOS/bin/sfdk build
```

The first build compiles the libraries inside the build engine (about half an
hour). They are built and installed on the VM's own disk
(`/home/mersdk/flimmer-deps/<arch>`) and are not rebuilt afterwards. Delete that
folder, or one of its `prefix/.stamp-*` files, to rebuild.

## Not yet done

- Hardware decoding. Everything is decoded in software (NEON optimised). That
  is fine for 1080p H.264/HEVC on current devices, but costs battery. Planned:
  a hwdec path through droidmedia (the Android codecs that gst-droid uses).
- SMB and DLNA/UPnP sources
- MPRIS, so headset buttons and the lock screen controls work
