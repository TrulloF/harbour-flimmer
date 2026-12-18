TEMPLATE = app
TARGET = filejobs-test
CONFIG += console c++11
QT = core
SOURCES += filejobs-test.cpp ../src/filejobs.cpp ../src/fileops.cpp
HEADERS += ../src/filejobs.h ../src/fileops.h
