import QtQuick 2.0
import Sailfish.Silica 1.0

// FileActions with a stand-in for fileJobs: nothing touches any file
ApplicationWindow {
    id: app
    property real t0: Date.now()
    property Item first
    property var steps: []
    property int step: 0
    function say(m) { console.log("T " + ((Date.now() - t0) / 1000).toFixed(1) + " " + m) }
    function tops() {
        return fileActions.bars.map(function(b) { return b.path + "@" + Math.round(b.mapToItem(first, 0, 0).y) }).join(" ")
    }

    QtObject {
        id: fileJobs
        property bool busy: false
        property string op: ""
        property string name: "Film.mkv"
        property real progress: 0.4
        signal changed()
        signal finished(string op, string path, string target, bool ok, string error)
        function remove(path) { say("JOB delete " + path) }
        function transfer(path, folder, move, companions) {
            say("JOB " + (move ? "move " : "copy ") + path + " -> " + folder + " with " + companions.length)
            op = move ? "move" : "copy"
            busy = true
            changed()
        }
        function finish(ok, error) {
            var o = op
            busy = false
            op = ""
            changed()
            finished(o, "/x/Film.mkv", ok ? "/y/Film (2).mkv" : "", ok, error)
        }
    }

    FileActions { id: fileActions; onDone: say("done " + op + " " + path + " " + target) }

    Component { id: second; Page { } }
    initialPage: Component { Page { Component.onCompleted: first = this } }

    // every step waits for its condition instead of a fixed time
    Component.onCompleted: steps = [
        [function() { return first && !pageStack.busy }, function() {
            fileActions.remove(first, "/x/a"); fileActions.remove(first, "/x/b", "Film B", function() { say("OWN ACTION b") }); fileActions.remove(first, "/x/c") }],
        [function() { return fileActions.bars.length === 3 && fileActions.bars[2].y > 0 }, function() {
            say("bars " + tops()); fileActions.bars[2].cancel() }],
        [function() { return fileActions.bars.length === 0 }, function() {
            say("indicator " + first.showNavigationIndicator); fileActions.remove(first, "/x/d") }],
        [function() { return fileActions.bars.length === 1 && fileActions.bars[0].pending }, function() { say("leave"); pageStack.push(second) }],
        [function() { return !pageStack.busy && pageStack.depth === 2 && fileActions.bars.length === 0 }, function() { say("left, back"); pageStack.pop() }],
        [function() { return !pageStack.busy && pageStack.depth === 1 }, function() { fileActions.transfer("/x/Film.mkv", true, ["/x/Film.srt"]) }],
        [function() { return !pageStack.busy && pageStack.depth === 2 }, function() {
            say("picker title: " + pageStack.currentPage.title); pageStack.currentPage.selectedPath = "/y"; pageStack.pop() }],
        [function() { return !pageStack.busy && pageStack.currentPage.objectName === "fileProgressPage" }, function() {
            say("progress page"); fileJobs.finish(true, "") }],
        [function() { return !pageStack.busy && pageStack.depth === 1 }, function() {
            say("progress page closed"); fileJobs.op = "copy"; fileJobs.finish(false, "Testfehler") }],
        [function() { return !pageStack.busy && pageStack.currentPage.objectName === "fileMessagePage" }, function() {
            say("message: " + pageStack.currentPage.title + ": " + pageStack.currentPage.message); say("ALL STEPS DONE"); Qt.quit() }]
    ]
    Timer {
        interval: 50; repeat: true; running: true
        property int waited: 0
        onTriggered: {
            if (step >= steps.length) return
            if (steps[step][0]()) { waited = 0; var s = step; step = s + 1; steps[s][1]() }
            else if (++waited > 200) { say("STUCK at step " + step); Qt.quit() }
        }
    }
}
