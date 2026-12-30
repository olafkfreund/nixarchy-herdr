// Drives the real menu for docs/capture.sh and saves what it shows. Every scene
// waits for what it must show; one that does not come fails the run.
import QtQuick
import QtTest
import Quickshell
import Quickshell.Io

ShellRoot {
  id: shell

  property bool dark: Quickshell.env("KIND") === "dark"
  property string dir: Quickshell.env("OUT") + "/"
  property var steps: []
  property int step: -1
  property bool acted: false
  property int saving: 0
  property real mark: 0
  property string frames: ""
  property int frameCount: 0

  property var card: menu.activeCard
  property var view: null
  property var input: null

  function fail(message) { console.error("FAIL: step " + step + ": " + message); Qt.exit(1) }
  function find(item, pred) {
    if (pred(item)) return item
    for (var i = 0; i < item.children.length; i++) {
      var hit = find(item.children[i], pred)
      if (hit) return hit
    }
    return null
  }
  function save(name) {
    saving++
    if (!card.parent.parent.grabToImage(function (r) {
      if (!r.saveToFile(shell.dir + name + ".png")) shell.fail("could not save " + name)
      shell.saving--
    })) fail("could not draw " + name)
  }
  function frame(seconds) {
    var name = "frame-" + String(100 + frameCount++)
    frames += name + ".png " + seconds + "\n"
    save(name)
  }

  // <act> once, wait for <ready>, let it settle, then <shoot>.
  function add(act, ready, shoot) { steps.push([act, ready, shoot]) }
  function tick() {
    if (saving > 0) return
    if (step < 0 || acted && Date.now() - mark > 350 && steps[step][1]()) {
      if (step >= 0 && steps[step][2]) steps[step][2]()
      step++
      acted = false
      return
    }
    if (step >= steps.length) { timer.running = false; list.setText(frames); Qt.exit(0); return }
    if (!acted) { acted = true; mark = Date.now(); steps[step][0]() }
    else if (Date.now() - mark > 8000) fail("what it should show did not come; the cursor is on: " + agent())
  }

  function rows() { return card.panel.sessions }
  function agent() { var a = card.panel.agentAt(card.panel.cursor); return a ? a.title : "" }
  function checked() {
    return view.activeFocus && !view.looking && view.queue.length === 0 && view.rows.length === 5
      && view.results["workstation"].state === "ok" && view.results["workstation"].config === "ok"
      && view.results["devbox"].state === "ok" && view.results["devbox"].config === "issues"
      && view.results["old-server"].state === "down" && shownText("ssh login refused")
  }
  function hasSession(name) { return rows().some(function (s) { return s.name === name }) }

  Component { id: inputComp; TestCase { when: false; name: "input" } }
  Component.onCompleted: {
    var suffix = dark ? "" : "-light"
    add(function () { menu.open("{}") }, function () {
      return card.activeFocus && hasSession("default") && hasSession("api") && hasSession("website")
        && agent() === "Drop the legacy invoice table"
    }, function () {
      view = find(card.parent, function (i) { return typeof i.rowsFor === "function" })
      input = inputComp.createObject(card.parent)
      save("menu" + suffix)
      if (dark) frame(2.4)
    })
    if (dark) {
      add(function () { input.keyClick("v") }, function () { return shownText("48,120 rows") }, function () { save("peek"); frame(3.6) })
      add(function () { input.keyClick(Qt.Key_Escape) }, function () { return card.activeFocus && !shownText("48,120 rows") }, function () { frame(0.8) })
      add(function () { input.keyClick(Qt.Key_Tab) }, function () { return agent() === "Move the rate limiter to Redis" }, function () { frame(1.8) })
      add(function () { input.keyClick("/") }, function () { return card.hasKeys && !card.activeFocus }, function () { frame(0.6) })
      "api".split("").forEach(function (c, i) {
        add(function () { input.keyClick(c) }, function () { return card.panel.filterText === "api".slice(0, i + 1) && (i < 2 || rows().length === 2 && shownText("3 of 9")) }, function () {
          if (i === 2) save("filter")
          frame(i === 2 ? 2 : 0.2)
        })
      })
      add(function () { input.keyClick(Qt.Key_Return) }, function () { return card.activeFocus }, null)
    }
    add(function () { input.keyClick("m") }, checked, function () { save("hosts" + suffix); if (dark) frame(3.6) })
    if (dark) {
      add(function () { input.keyClick(Qt.Key_Escape) }, function () { return card.activeFocus }, null)
      add(function () { input.keyClick(",") }, function () { return !card.visible && shownText("Notifications") }, function () { save("settings") })
    }
    timer.running = true
  }
  function shownText(part) {
    return !!find(card.parent, function (i) { return i.visible && typeof i.text === "string" && i.text.indexOf(part) >= 0 })
  }

  FileView { id: list; path: shell.dark ? shell.dir + "frames" : ""; blockWrites: true; printErrors: false }
  Menu { id: menu }
  // A bar beside it, as on a desktop: the settings page says when there is none.
  HerdrModel { remote: false }
  Timer { id: timer; interval: 30; repeat: true; onTriggered: shell.tick() }
}
