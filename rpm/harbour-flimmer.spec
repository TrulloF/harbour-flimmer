Name:       harbour-flimmer
Summary:    Lean video player based on libmpv and FFmpeg
Version:    0.4.8
Release:    1
Group:      Qt/Qt
License:    GPLv3
URL:        https://github.com/TrulloF/harbour-flimmer

# Private copies of FFmpeg, libmpv, libass, dav1d, uchardet, libssh and libsmb2 live in
# %{_datadir}/%{name}/lib. Keep them out of the package's public provides and
# requires, so they never satisfy or demand dependencies of other packages.
%global __provides_exclude_from ^%{_datadir}/%{name}/lib/.*$
%global __requires_exclude ^lib(avcodec|avformat|avutil|avfilter|swscale|swresample|mpv|ass|dav1d|uchardet|ssh|smb2)\\.so.*$

Requires:   sailfishsilica-qt5 >= 0.10.9
Requires:   nemo-qml-plugin-configuration-qt5
Requires:   qt5-qtdocgallery
Requires:   libkeepalive
# folders and memory cards under "Dateien"
Requires:   nemo-qml-plugin-filemanager
Requires:   nemo-qml-plugin-systemsettings
Requires:   sailfish-components-filemanager

BuildRequires:  pkgconfig(sailfishapp) >= 1.0.2
BuildRequires:  pkgconfig(Qt5Core)
BuildRequires:  pkgconfig(Qt5Qml)
BuildRequires:  pkgconfig(mlite5)
BuildRequires:  pkgconfig(Qt5Quick)
BuildRequires:  desktop-file-utils
BuildRequires:  pkgconfig(sailfishsecrets)
# playback stack (3rdparty/build-deps.sh)
BuildRequires:  meson
BuildRequires:  ninja
BuildRequires:  cmake
BuildRequires:  pkgconfig(freetype2)
BuildRequires:  pkgconfig(fontconfig)
BuildRequires:  pkgconfig(harfbuzz)
BuildRequires:  pkgconfig(fribidi)
BuildRequires:  pkgconfig(openssl)
BuildRequires:  pkgconfig(zlib)
BuildRequires:  pkgconfig(libpulse)

%description
Flimmer plays almost any video format with its own FFmpeg and libmpv:
embedded and external subtitles (SRT, ASS/SSA, VTT, PGS, DVD/DVB),
audio and subtitle track selection, and playback from local files,
HTTP(S), HLS, SMB, WebDAV, FTP(S) and SFTP servers and DLNA media servers.

%define src_root %{_sourcedir}/..
%define privlib %{_datadir}/%{name}/lib

%prep
# Nothing to unpack - we build directly from the source tree

%build
bash %{src_root}/3rdparty/build-deps.sh
FLIMMER_DEPS=$(bash %{src_root}/3rdparty/build-deps.sh --prefix)
%qmake5 %{src_root}/harbour-flimmer.pro FLIMMER_DEPS=$FLIMMER_DEPS
%make_build
lrelease %{src_root}/harbour-flimmer.pro

%install
rm -rf %{buildroot}
FLIMMER_DEPS=$(bash %{src_root}/3rdparty/build-deps.sh --prefix)

mkdir -p %{buildroot}%{_bindir}
install -m 755 harbour-flimmer %{buildroot}%{_bindir}/

# private libraries (runtime .so files only, symlinks kept)
mkdir -p %{buildroot}%{privlib}
for lib in libavcodec libavformat libavutil libavfilter libswscale libswresample \
           libmpv libass libdav1d libuchardet libssh libsmb2; do
    cp -a $FLIMMER_DEPS/lib/$lib.so.* %{buildroot}%{privlib}/
done
chmod 755 %{buildroot}%{privlib}/*.so.*

# license texts: the app's own and those of the bundled libraries
mkdir -p %{buildroot}%{_datadir}/%{name}/licenses
install -m 644 -p %{src_root}/LICENSE %{buildroot}%{_datadir}/%{name}/licenses/
cp -r $FLIMMER_DEPS/share/licenses/. %{buildroot}%{_datadir}/%{name}/licenses/

# QML
mkdir -p %{buildroot}%{_datadir}/%{name}
cp -r %{src_root}/qml %{buildroot}%{_datadir}/%{name}/

# Translations
mkdir -p %{buildroot}%{_datadir}/%{name}/translations
install -m 644 -p %{src_root}/translations/%{name}-*.qm %{buildroot}%{_datadir}/%{name}/translations/

# Desktop file
mkdir -p %{buildroot}%{_datadir}/applications
install -m 644 -p %{src_root}/%{name}.desktop %{buildroot}%{_datadir}/applications/
desktop-file-install --delete-original       \
  --dir %{buildroot}%{_datadir}/applications  \
   %{buildroot}%{_datadir}/applications/*.desktop

# Icons
for size in 86x86 108x108 128x128 172x172; do
    mkdir -p %{buildroot}%{_datadir}/icons/hicolor/${size}/apps
    install -m 644 -p %{src_root}/icons/${size}/%{name}.png \
        %{buildroot}%{_datadir}/icons/hicolor/${size}/apps/
done


%files
%defattr(-,root,root,-)
%{_bindir}/%{name}
%{_datadir}/%{name}
%{_datadir}/applications/%{name}.desktop
%{_datadir}/icons/hicolor/*/apps/%{name}.png
