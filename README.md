# Flimmer

A lean video player for Sailfish OS, based on **libmpv** with its **own FFmpeg**.

Sailfish OS's system FFmpeg is built with a decoder whitelist: no HEVC/H.265,
no AV1 via dav1d, no E-AC3, DTS or TrueHD, no VC-1/WMV, no DVD/DVB subtitles
and no bitstream filters. Every player that uses it (including mpv from Chum)
inherits these gaps. Flimmer ships a full FFmpeg and libmpv privately in
`/usr/share/harbour-flimmer/lib`. Their sonames (`libavcodec.so.60`, …) differ
from the system ones (`.so.59`), so nothing on the system is replaced.

## Features

- Hardware decoding of H.264, HEVC and VP9 (8-bit) through the phone's
  Android decoders (droidmedia), with automatic software fallback
- Practically every container and codec FFmpeg knows: HEVC, AV1 (dav1d), VP9,
  H.264, MPEG-2/4, VC-1, WMV, E-AC3, DTS, TrueHD, FLAC, Opus …
- Subtitles: embedded and external SRT, ASS/SSA (full libass styling), WebVTT,
  PGS, DVD/DVB, with charset detection (uchardet), delay, size and position.
  External files with the same name next to the video are loaded automatically,
  also on servers.
- "Recently played" list with preview picture and how far each video was played
- Audio and subtitle track selection, preferring the system language, then English
- Sources: local files (media library or file browser), HTTP(S), HLS, DASH,
  FTP(S), SFTP, RTSP, RTMP, UDP; a browser for SMB, WebDAV, FTP(S) and
  SFTP servers (saved) and for DLNA/UPnP media servers (found by themselves);
  "Open with" from other apps
- Resumes each file where you stopped (with its track choices)
- Chapters, playback speed, fit/fill/stretch, double tap or swipe to seek, previous,
  next and auto-next within a folder, cover play/pause, screen kept on while playing

## Layout

| Path | Contents |
|---|---|
| `3rdparty/build-deps.sh` | builds dav1d, uchardet, libssh, libsmb2, libass, FFmpeg 6.1 and libmpv 0.36 |
| `3rdparty/tarballs/` | source tarballs (not in git, see below) |
| `3rdparty/ffmpeg-patches/` | patches applied to FFmpeg (HLS WebVTT subtitles, SFTP host key check, FTPS, HLS defaults for mpv) |
| `3rdparty/mpv-patches/` | patches applied to mpv (subtitles stay on the screen when the video is cropped, image subtitles after seeking in Matroska files) |
| `3rdparty/ffmpeg-droid/`, `src/droidglue.*` | FFmpeg decoders that use the phone's Android hardware decoders through droidmedia |
| `3rdparty/droidmedia/include/` | droidmedia headers (Apache 2.0) |
| `src/mpvobject.*` | QML item `MpvPlayer`: libmpv + OpenGL render API in a `QQuickFramebufferObject` |
| `src/remotebrowser.*` | QML model `RemoteBrowser`: folders on servers; FTP(S)/SFTP with FFmpeg's `avio_open_dir` |
| `src/smbclient.*` | SMB 2/3 with libsmb2: shares, folders, and files for mpv (`mpv_stream_cb`) |
| `src/httpclient.*` | WebDAV and DLNA folders, search for media servers (`MediaServers`) |
| `src/secretstore.*` | server passwords in Sailfish Secrets |
| `src/thumbnailer.*`, `src/mediainfo.*` | previews and durations for the media library |
| `src/fileops.*`, `src/filejobs.*` | copy, move and delete |
| `qml/` | Silica UI |
| `tests/` | tests for the file operations |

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
curl -L -o libsmb2-6.3.tar.gz https://github.com/sahlberg/libsmb2/archive/refs/tags/libsmb2-6.3.tar.gz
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

- Zero-copy rendering of hardware-decoded frames (they are copied today)
- MPRIS, so headset buttons and the lock screen controls work

## License

Flimmer is free software under the GNU General Public License v3 (see `LICENSE`).

It ships its own builds of these libraries; their license texts are installed
to `/usr/share/harbour-flimmer/licenses`, and `3rdparty/build-deps.sh` with the
patches in `3rdparty/` is the complete recipe to build them from the upstream
sources listed above:

- [mpv](https://mpv.io) 0.36 (GPL-2.0-or-later)
- [FFmpeg](https://ffmpeg.org) 6.1 (LGPL-3.0-or-later as configured, with own patches)
- [libass](https://github.com/libass/libass) (ISC), [dav1d](https://code.videolan.org/videolan/dav1d) (BSD-2-Clause),
  [uchardet](https://www.freedesktop.org/wiki/Software/uchardet/) (MPL-1.1/GPL/LGPL), [libssh](https://www.libssh.org) (LGPL-2.1),
  [libsmb2](https://github.com/sahlberg/libsmb2) (LGPL-2.1)
- [droidmedia](https://github.com/sailfishos/droidmedia) headers (Apache-2.0, Jolla Ltd.)
