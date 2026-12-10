// Two real HerdrModels on the shared HerdrStore, run headless by
// tests/shared-store.sh. Exits 0 on success, 1 on the first failed assert.
import QtQuick
import Quickshell
import Quickshell.Io

ShellRoot {
  id: shell

  property string dir: Quickshell.env("TEST_DIR")
  property real t0: Date.now()
  property real phaseAt: 0
  property int phase: 0
  property var bar: null
  property var menu: null
  property int callsBefore: 0
  property int startsBefore: 0
  property int appListsBefore: 0

  function appLists() { return lines(callLog).filter(function (l) { return l.indexOf("app-list") === 0 }).length }

  Component { id: modelComp; HerdrModel {} }
  // What a surface hands its model: `opened` follows the host's.
  component Host: QtObject {
    property bool opened: false
    property color foreground: "white"
    property color accent: "blue"
    property color urgent: "red"
    property string fontFamily: "sans"
  }
  Host { id: barHost }
  Host { id: menuHost; opened: true }

  // Watched, not reloaded on demand: a reload on each tick returned stale text.
  FileView { id: callLog; path: shell.dir + "/calls"; blockLoading: true; printErrors: false
             watchChanges: true; onFileChanged: reload() }
  FileView { id: startLog; path: shell.dir + "/hc-starts"; blockLoading: true; printErrors: false
             watchChanges: true; onFileChanged: reload() }
  FileView { id: slowFlag; path: shell.dir + "/slow"; printErrors: false }

  function lines(view) {
    try { return view.text().split("\n").filter(function (l) { return l !== "" }) }
    catch (e) { return [] }
  }

  function fail(message) {
    console.error("FAIL: " + message + " (phase " + phase + ", calls=" + lines(callLog).length
                  + " hc=" + lines(startLog).length + ")")
    Qt.exit(1)
  }

  function next() { phase++; phaseAt = Date.now() }

  Component.onCompleted: {
    HerdrStore.appBackoffMs = 200
    bar = modelComp.createObject(shell, { remote: false, host: barHost })
    menu = modelComp.createObject(shell, { remote: true, host: menuHost })
    phaseAt = Date.now()
  }

  function tick() {
    var waited = Date.now() - phaseAt
    if (phase === 0) {
      // Both surfaces read one collection.
      if (!(menu.unreadableCount === 1 && bar.appErrors.length === 1 && menu.appErrors.length === 1
            && bar.sessions.length > 0)) {
        if (waited > 6000) fail("the first answers never reached both models")
        return
      }
      if (lines(startLog).length !== 1) return fail("hc events must start once for two models")
      if (bar.appErrors[0] !== menu.appErrors[0]) return fail("both models must show the same appErrors")
      if (bar.unreadableCount !== 0) return fail("the remote unreadable server must not reach the bar")
      if (lines(callLog).indexOf("--host razer list") < 0) return fail("the open menu must ask razer")
      console.log("PASS: one hc events for two models; same appErrors; unreadable stays in the menu")
      menu.destroy()
      menu = null
      next()
    } else if (phase === 1) {
      if (waited < 200) return
      if (HerdrStore.anyOpen || HerdrStore.anyRemoteAttached) return fail("the destroyed menu still counts")
      if (HerdrStore.pollInterval() !== 20000) return fail("the store must drop to the bar's rate")
      if (bar.sessions.length === 0) return fail("the bar lost its rows")
      console.log("PASS: destroying the open menu drops the store to the bar's poll rate")
      slowFlag.setText("1")
      appListsBefore = appLists()
      barHost.opened = true
      next()
    } else if (phase === 2) {
      // Destroy the last model while its app-list is still out.
      // The slow app-list this opening asked for is out (it sleeps 1.5 s).
      if (waited < 300) return
      if (appLists() <= appListsBefore) return fail("opening the bar did not ask the app list")
      // Baseline before the last detach, so anything it starts is counted.
      callsBefore = lines(callLog).length
      startsBefore = lines(startLog).length
      bar.destroy()
      bar = null
      next()
    } else if (phase === 3) {
      if (waited < 100) return
      if (HerdrStore.active) return fail("the last detach must stop the store")
      next()
    } else if (phase === 4) {
      // Past the slow reply and twice the backoff: nothing starts.
      if (waited < 2200) return
      if (lines(callLog).length !== callsBefore) return fail("a process started after the last detach")
      if (lines(startLog).length !== startsBefore) return fail("hc events restarted after the last detach")
      console.log("PASS: after the last detach a late reply and the backoff start nothing")
      barHost.opened = false
      bar = modelComp.createObject(shell, { remote: false, host: barHost })
      if (bar.sessions.length === 0) return fail("a new model must draw the cached rows at once")
      next()
    } else if (phase === 5) {
      if (lines(startLog).length === startsBefore + 1 && HerdrStore.active) {
        console.log("PASS: a new model restarts collection and shows the cached rows at once")
        Qt.exit(0)
      } else if (waited > 3000) fail("re-attaching did not restart hc events")
    }
  }

  Timer { interval: 25; running: true; repeat: true; onTriggered: shell.tick() }
}
