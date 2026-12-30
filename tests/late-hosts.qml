// A herdr.json that does not exist yet (#42), run headless by
// tests/shared-store.sh: the open menu finds it, the bar never looks.
import QtQuick
import Quickshell
import Quickshell.Io

ShellRoot {
  id: shell

  property string dir: Quickshell.env("TEST_DIR")
  property string hostsPath: Quickshell.env("HOME") + "/.config/omarchy/herdr.json"
  property real phaseAt: 0
  property int phase: 0
  property var bar: null
  property var menu: null
  property int listsBefore: 0
  property int hostCallsBefore: 0

  Component { id: modelComp; HerdrModel {} }
  component Host: QtObject {
    property bool opened: false
    property color foreground: "white"
    property color accent: "blue"
    property color urgent: "red"
    property string fontFamily: "sans"
  }
  Host { id: barHost; opened: true }
  Host { id: menuHost }

  FileView { id: callLog; path: shell.dir + "/calls"; blockLoading: true; printErrors: false
             watchChanges: true; onFileChanged: reload() }
  // Blocking, so a change can land while the store's own read is still out.
  FileView { id: writer; path: shell.hostsPath; blockWrites: true; atomicWrites: false; preload: false; printErrors: false }

  function calls(want) {
    try { return callLog.text().split("\n").filter(function (l) { return l.indexOf(want) === 0 }).length }
    catch (e) { return 0 }
  }
  function fail(message) {
    console.error("FAIL: " + message + " (phase " + phase + ", hosts=" + HerdrStore.hostNames
                  + " lists=" + calls("list") + " host calls=" + calls("--host") + ")")
    Qt.exit(1)
  }
  function next() { phase++; phaseAt = Date.now() }

  Component.onCompleted: {
    bar = modelComp.createObject(shell, { remote: false, host: barHost })
    menu = modelComp.createObject(shell, { remote: true, host: menuHost })
    phaseAt = Date.now()
  }

  function tick() {
    var waited = Date.now() - phaseAt
    if (phase === 0) {
      if (!HerdrStore.hostsMissing || calls("list") < 1) {
        if (waited > 5000) fail("the first read of a missing file never failed")
        return
      }
      menuHost.opened = true
      next()
    } else if (phase === 1) {
      // Past the read the opening itself asked for.
      if (waited < 500) return
      if (HerdrStore.hostNames.length > 0) return fail("there is no file yet")
      if (menu.errorLine() !== "") return fail("no file is not a mistake: " + menu.errorLine())
      listsBefore = calls("list")
      writer.setText('{"hosts":["razer","bad name"]}')
      next()
    } else if (phase === 2) {
      if (calls("--host razer list") > 0) {
        if (calls("list") - listsBefore > 2) return fail("the host was asked later than the second poll")
        if (menu.errorLine() !== "herdr.json: 1 host name not accepted") return fail("the bad name is not reported: " + menu.errorLine())
        if (bar.errorLine() !== "") return fail("the bar must not speak of the file: " + bar.errorLine())
        console.log("PASS: a late herdr.json is read, and its good host asked, within two polls")
        // A change that lands while a read is out is queued, and read after it.
        if (HerdrStore.hostsReading) return
        HerdrStore.hostsReload()
        writer.setText('{"hosts":["razer","lab"]}')
        if (!HerdrStore.hostsReading) return fail("the read ended before the change")
        HerdrStore.hostsReload()
        if (!HerdrStore.hostsReadAgain) return fail("a change during a read was not queued")
        next()
      } else if (waited > 8000) fail("the late file was never used")
    } else if (phase === 3) {
      if (calls("--host lab list") > 0 && menu.hostLines().some(function (l) { return l.bad })) {
        var bad = menu.hostLines().filter(function (l) { return l.bad })[0].text
        if (bad !== "\u2715 lab: unexpected") return fail("wrong reason: " + bad)
        if (bar.hostLines().length !== 0) return fail("the bar must not speak of hosts")
        console.log("PASS: a failed host's reason reaches the menu and not the bar")
        // Closed with a read still out: it ends, and asks no host.
        HerdrStore.hostsReload()
        menuHost.opened = false
        HerdrStore.hostsMissing = false
        next()
      } else if (waited > 8000) fail("the changed file was never used")
    } else if (phase === 4) {
      if (waited < 500) return
      if (HerdrStore.hostsReading) return fail("the read never ended")
      hostCallsBefore = calls("--host")
      listsBefore = calls("list")
      HerdrStore.hostsMissing = true
      next()
    } else if (phase === 5) {
      // Two polls of the open bar: neither looks for the file or asks a host.
      if (calls("list") - listsBefore < 2) {
        if (waited > 9000) fail("the bar stopped polling")
        return
      }
      if (!HerdrStore.hostsMissing) return fail("the bar read the hosts file")
      if (calls("--host") !== hostCallsBefore) return fail("the bar asked a host")
      console.log("PASS: with only the bar open nothing looks for the file or asks a host")
      Qt.exit(0)
    }
  }

  Timer { interval: 25; running: true; repeat: true; onTriggered: shell.tick() }
}
