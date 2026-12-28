TARGET = harbour-flimmer

CONFIG += sailfishapp
# AppSettings reads the old dconf settings once (MGConfItem)
PKGCONFIG += mlite5
CONFIG += sailfishapp_i18n c++11

# The version lives only in the spec (Version:). qmake runs in the build
# engine, so it can read the spec from the source tree (shown on the About page).
APP_VERSION = $$system("grep -m1 '^Version:' $$_PRO_FILE_PWD_/rpm/harbour-flimmer.spec | tr -s ' ' | cut -d' ' -f2 | tr -cd '[:alnum:].'")
isEmpty(APP_VERSION): error("Could not read Version: from rpm/harbour-flimmer.spec")
DEFINES += APP_VERSION=\\\"$$APP_VERSION\\\"
QT += quick concurrent dbus network

QMAKE_LFLAGS += -rdynamic

# Private playback stack built by 3rdparty/build-deps.sh.
# The spec passes FLIMMER_DEPS=<prefix>; for a manual qmake run, ask the script.
isEmpty(FLIMMER_DEPS): FLIMMER_DEPS = $$system(bash $$PWD/3rdparty/build-deps.sh --prefix)
FLIMMER_LIBDIR = /usr/share/harbour-flimmer/lib

INCLUDEPATH += $$FLIMMER_DEPS/include
LIBS += -L$$FLIMMER_DEPS/lib -lmpv -lavformat -lavcodec -lswscale -lavutil -lsmb2 -ldl
# Sailfish Secrets: plain LIBS (PKGCONFIG would disturb sailfishapp)
LIBS += -lsailfishsecrets
INCLUDEPATH += /usr/include/Sailfish
# DT_RPATH (not RUNPATH): also used for the libraries' own dependencies.
QMAKE_LFLAGS += -Wl,-rpath,$$FLIMMER_LIBDIR -Wl,--disable-new-dtags \
    -Wl,-rpath-link,$$FLIMMER_DEPS/lib

SOURCES += src/harbour-flimmer.cpp \
    src/appsettings.cpp \
    src/mpvobject.cpp \
    src/recentpictures.cpp \
    src/remotebrowser.cpp \
    src/smbclient.cpp \
    src/httpclient.cpp \
    src/secretstore.cpp \
    src/thumbnailer.cpp \
    src/mediainfo.cpp \
    src/filejobs.cpp \
    src/fileops.cpp \
    src/openrequests.cpp

HEADERS += src/mpvobject.h \
    src/appsettings.h \
    src/recentpictures.h \
    src/remotebrowser.h \
    src/mediaentry.h \
    src/smbclient.h \
    src/httpclient.h \
    src/secretstore.h \
    src/thumbnailer.h \
    src/mediainfo.h \
    src/filejobs.h \
    src/fileops.h \
    src/openrequests.h

DISTFILES += qml/harbour-flimmer.qml \
    qml/icons/*.svg \
    qml/cover/CoverPage.qml \
    qml/pages/*.qml \
    qml/components/*.qml \
    rpm/harbour-flimmer.spec \
    3rdparty/build-deps.sh \
    translations/*.ts \
    harbour-flimmer.desktop

SAILFISHAPP_ICONS = 86x86 108x108 128x128 172x172

TRANSLATIONS += translations/harbour-flimmer-de.ts \
    translations/harbour-flimmer-en.ts
