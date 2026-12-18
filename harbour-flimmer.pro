TARGET = harbour-flimmer

CONFIG += sailfishapp
CONFIG += sailfishapp_i18n c++11
QT += quick concurrent

QMAKE_LFLAGS += -rdynamic

# Private playback stack built by 3rdparty/build-deps.sh.
# The spec passes FLIMMER_DEPS=<prefix>; for a manual qmake run, ask the script.
isEmpty(FLIMMER_DEPS): FLIMMER_DEPS = $$system(bash $$PWD/3rdparty/build-deps.sh --prefix)
FLIMMER_LIBDIR = /usr/share/harbour-flimmer/lib

INCLUDEPATH += $$FLIMMER_DEPS/include
LIBS += -L$$FLIMMER_DEPS/lib -lmpv -lavformat -lavcodec -lswscale -lavutil -ldl
# Sailfish Secrets: plain LIBS (PKGCONFIG would disturb sailfishapp)
LIBS += -lsailfishsecrets
INCLUDEPATH += /usr/include/Sailfish
# DT_RPATH (not RUNPATH): also used for the libraries' own dependencies.
QMAKE_LFLAGS += -Wl,-rpath,$$FLIMMER_LIBDIR -Wl,--disable-new-dtags \
    -Wl,-rpath-link,$$FLIMMER_DEPS/lib

SOURCES += src/harbour-flimmer.cpp \
    src/mpvobject.cpp \
    src/remotebrowser.cpp \
    src/secretstore.cpp \
    src/thumbnailer.cpp \
    src/mediainfo.cpp \
    src/filejobs.cpp \
    src/fileops.cpp

HEADERS += src/mpvobject.h \
    src/remotebrowser.h \
    src/secretstore.h \
    src/thumbnailer.h \
    src/mediainfo.h \
    src/filejobs.h \
    src/fileops.h

DISTFILES += qml/harbour-flimmer.qml \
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
