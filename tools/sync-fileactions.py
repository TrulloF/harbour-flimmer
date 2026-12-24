"""Copies the shared file actions (copy, move, delete) from Flimmer to the other apps.

Flimmer holds the master copy. Apps without translation files get the German
strings without qsTr() in QML (the C++ texts go through
QCoreApplication::translate, which shows them unchanged without a translation).
Run it after changing one of the shared files.
"""
import os
import re

FLIMMER = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REPOS = os.path.dirname(FLIMMER)
SOURCES = ["src/fileops.h", "src/fileops.cpp", "src/filejobs.h", "src/filejobs.cpp"]
QML = "qml/components/FileActions.qml"
APPS = {  # app: has qsTr translations
    "harbour-mattscheibe": False,
    "harbour-klangfont": True,
    "harbour-klangfaenger": True,
}


def read(path):
    with open(path, encoding="utf-8") as f:
        return f.read()


def update(path, text):
    if os.path.exists(path) and read(path) == text:
        return
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write(text)
    print("updated", os.path.relpath(path, REPOS))


for app, translated in APPS.items():
    for name in SOURCES:
        update(os.path.join(REPOS, app, name), read(os.path.join(FLIMMER, name)))
    qml = read(os.path.join(FLIMMER, QML))
    if not translated:
        qml = re.sub(r'qsTr\(("[^"]*")\)', r"\1", qml)
        assert "qsTr" not in qml
    update(os.path.join(REPOS, app, QML), qml)
print("done")
