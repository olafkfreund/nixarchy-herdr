// The settings page in the real menu, for tests/settings-view.sh.
import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import qs.Commons

ShellRoot {
  id: shell

  readonly property string kind: Quickshell.env("CASE")
  readonly property string dir: Quickshell.env("TEST_DIR")
  property var card: menu ? menu.activeCard : null
  property var page: null
  property var input: null
  property var bar: null
  property var steps: []
  property int step: 0
  property bool acted: false
  property real mark: 0

  function fail(message) { console.error("FAIL: " + kind + " step " + step + ": " + message); Qt.exit(1) }
  function find(item, pred) {
    if (pred(item)) return item
    for (var i = 0; i < item.children.length; i++) {
      var hit = find(item.children[i], pred)
      if (hit) return hit
    }
    return null
  }
  function shown(part) {
    return !!find(card.parent, function (i) { return i.visible && typeof i.text === "string" && i.text.indexOf(part) >= 0 })
  }
  function dot() {
    return find(card, function (i) { return i.visible && i.opacity < 0.95 && typeof i.text === "string" && i.text.length === 1 })
  }
  function has(notify, refresh, motion) {
    var s = HerdrStore.settings
    return s.notify === notify && s.refresh === refresh && s.motion === motion
  }
  function fileHas(key, value) {
    file.reload()
    try { return JSON.parse(file.text())[key] === value } catch (e) { return false }
  }
  function sent() {
    sentLog.reload()
    return String(sentLog.text()).split("\n").filter(function (l) { return l !== "" }).map(function (l) { return JSON.parse(l) })
  }
  property int pollsBefore: 0
  // The dot blinks in 1.2 s; steady means no dim moment for longer than that.
  property real lastDim: 0
  function steady() { return Date.now() - lastDim > 1800 }
  function polls() { pollLog.reload(); return String(pollLog.text()).split("\n").length }
  // The next answer of the list, asked for now.
  function answer(agents, more) {
    listFile.setText(JSON.stringify(Object.assign({ ok: true, error: "", sessions: [{ name: "3", host: "", running: true, readable: true,
      hiddenAgents: 0, agents: agents.length, working: agents.filter(function (a) { return a[1] === "working" }).length, agentList: agents.map(function (a) { return { pane: a[0], title: a[0], status: a[1], seq: a[2] } }) }] }, more || {})))
    HerdrStore.refresh()
  }
  function statusIs(pane, status) {
    return HerdrStore.localSessions.some(function (s) { return s.agentList.some(function (a) { return a.pane === pane && a.status === status }) })
  }

  // <act> once, then wait for <ready>; `still` more ms when nothing may happen.
  function add(act, ready, still) { steps.push([act, ready, still || 60]) }
  function key(k) { return function () { input.keyClick(k) } }
  function tick() {
    if (kind === "motion" && dot() !== null) lastDim = Date.now()
    if (step >= steps.length) { timer.running = false; console.log("PASS: settings: " + kind); done(); return }
    if (!acted) { acted = true; mark = Date.now(); steps[step][0](); return }
    var waited = Date.now() - mark
    if (waited >= steps[step][2] && steps[step][1]()) { step++; acted = false }
    else if (waited > 6000) fail("did not happen; settings " + JSON.stringify(HerdrStore.settings) + " error '" + HerdrStore.settingsSaveError + "' polls " + pollsBefore + "/" + polls() + " every " + HerdrStore.pollInterval() + " " + HerdrStore.active + HerdrStore.anyLocalAttached + " sent " + JSON.stringify(sent()))
  }
  function done() {
    if (Quickshell.env("SHOT") === "" || !menu || !menu.opened) { Qt.exit(0); return }
    card.parent.parent.grabToImage(function (r) { r.saveToFile(Quickshell.env("SHOT")); Qt.exit(0) })
  }

  Component { id: inputComp; TestCase { when: false; name: "input" } }
  Component { id: barComp; HerdrModel { remote: false; host: barHost } }
  QtObject {
    id: barHost
    property bool opened: false
    property color foreground: "white"
    property color accent: "blue"
    property color urgent: "red"
    property string fontFamily: "sans"
  }

  Component.onCompleted: {
    if (kind !== "first") bar = barComp.createObject(shell)
    add(function () { menu.open("{}") }, function () { return card.activeFocus && HerdrStore.listed }, 200)
    add(function () {
      page = find(card.parent, function (i) { return typeof i.change === "function" })
      input = inputComp.createObject(card.parent)
      input.keyClick(",")
    }, function () { return page.visible && page.activeFocus && !card.visible && shown("Notifications") })

    if (kind === "first") {
      // No file, and no bar.
      add(function () {}, function () { return has("off", "normal", "system") && shown("Needs the Herdr widget") && !shown("herdr-settings") })
      add(key(Qt.Key_Right), function () { return has("blocked", "normal", "system") && fileHas("notify", "blocked") && shown("needs you") })
      add(key("j"), function () { return page.index === 1 })
      add(key("h"), function () { return has("blocked", "fast", "system") && fileHas("refresh", "fast") })
      add(key(Qt.Key_Down), function () { return page.index === 2 })
      add(key(Qt.Key_Down), function () { return page.index === 2 })
      add(key(Qt.Key_Space), function () { return has("blocked", "fast", "off") })
      add(key(Qt.Key_Return), function () { return has("blocked", "fast", "system") })
      // The file made by the first save is watched.
      add(function () { file.setText('{"notify":"all"}\n') }, function () { return has("all", "normal", "system") })
      add(function () { file.setText('{"notify":"loud"}\n') }, function () { return has("off", "normal", "system") && shown("unknown value for notify") })
      add(key(Qt.Key_Escape), function () { return card.activeFocus && card.visible && !page.visible && menu.opened && shown("unknown value for notify") })
      add(key(","), function () { return page.activeFocus && page.index === 0 })
      add(key(","), function () { return card.activeFocus })
      add(key(Qt.Key_Escape), function () { return !menu.opened })
    } else if (kind === "kept") {
      add(function () {}, function () { return has("blocked", "normal", "system") && shown("unknown value for refresh") && !shown("Needs the Herdr widget") })
      add(function () { var r = find(page, function (i) { return i.modelData && i.modelData.key === "notify" }); input.mouseClick(r) },
        function () { return has("all", "normal", "system") && fileHas("notify", "all") })
      // Closed with the page open: the list is there again next time.
      add(function () { menu.close() }, function () { return !menu.opened })
      add(function () { menu.open("{}") }, function () { return card.visible && card.activeFocus && has("all", "normal", "system") })
    } else if (kind === "broken") {
      add(key(Qt.Key_Right), function () { return has("off", "normal", "system") && shown("repair or delete") })
    } else if (kind === "unreadable") {
      add(key(Qt.Key_Right), function () { return has("off", "normal", "system") && shown("could not read") })
    } else if (kind === "readonly" || kind === "link") {
      add(function () {}, function () { return has("blocked", "normal", "system") })
      add(key(Qt.Key_Right), function () { return has("blocked", "normal", "system") && shown("could not write") }, 300)
    } else if (kind === "alerts") {
      add(key(Qt.Key_Escape), function () { return card.activeFocus })
      add(function () { file.setText('{"notify":"all","refresh":"slow"}') }, function () { return has("all", "slow", "system") })
      add(function () { answer([["A", "blocked", 1], ["B", "working", 1]]) }, function () { return statusIs("A", "blocked") && sent().length === 0 }, 300)
      add(function () { answer([["A", "blocked", 1], ["B", "blocked", 2]]) }, function () { return sent().length === 1 }, 300)
      add(function () {}, function () {
        return JSON.stringify(sent()[0]) === JSON.stringify(["-u", "normal", "--app-name", "Herdr", "Herdr: B needs you", "In Workspace 3"])
      })
      add(function () { listFile.setText('{"ok":false,"error":"no"}'); HerdrStore.refresh() }, function () { return !HerdrStore.reachable })
      add(function () { answer([["A", "blocked", 1], ["B", "blocked", 2]]) }, function () { return HerdrStore.reachable && sent().length === 1 }, 300)
      add(function () { answer([["A", "done", 2], ["B", "done", 3]]) }, function () { return sent().length === 2 && sent()[1][4] === "Herdr: 2 agents are done" }, 300)
      // Everything closed: slow is quiet for 2.5 s, fast is not.
      add(function () { menu.close(); answer([["A", "working", 3]]) }, function () { return statusIs("A", "working") && polls() > 0 }, 600)
      add(function () { pollsBefore = polls() }, function () { return polls() === pollsBefore }, 2500)
      add(function () { file.setText('{"notify":"all","refresh":"fast"}'); pollsBefore = polls() }, function () { return polls() > pollsBefore }, 2500)
      // As after a restart of the shell: nobody attached, then a bar again.
      add(function () { bar.destroy(); menuSlot.active = false }, function () { return !HerdrStore.active })
      add(function () { answer([["A", "blocked", 9]]); bar = barComp.createObject(shell) },
        function () { return statusIs("A", "blocked") && sent().length === 2 }, 500)
    } else if (kind === "motion") {
      add(key(Qt.Key_Escape), function () { return card.activeFocus })
      add(function () { answer([["A", "working", 1]]) }, function () { return statusIs("A", "working") })
      add(function () { answer([["A", "blocked", 2]]) }, function () { return statusIs("A", "blocked") && dot() !== null })
      add(function () { file.setText('{"motion":"off"}') }, function () { return has("off", "normal", "off") && steady() })
      add(function () { file.setText('{}') }, function () { return dot() !== null })
      // Edge computes reduceMotion and has an override for tests; 4.6.3 has a plain property.
      add(function () { Style["reduceMotionOverride" in Style ? "reduceMotionOverride" : "reduceMotion"] = true }, function () { return HerdrStore.still && steady() })
    } else if (kind === "look") {
      add(function () {}, function () {
        return find(page, function (i) { return i.modelData && i.modelData.key === "motion" }) !== null
      }, 400)
    }
    timer.running = true
  }

  FileView { id: file; path: Quickshell.env("HOME") + "/.config/omarchy/herdr-settings.json"; blockLoading: true; printErrors: false }
  FileView { id: listFile; path: shell.dir + "/list"; blockWrites: true; printErrors: false }
  FileView { id: pollLog; path: shell.dir + "/polls"; blockLoading: true; printErrors: false }
  FileView { id: sentLog; path: shell.dir + "/sent"; blockLoading: true; printErrors: false }
  LazyLoader { id: menuSlot; active: true; Menu { id: inner } }
  property var menu: menuSlot.item
  Timer { id: timer; interval: 30; repeat: true; onTriggered: shell.tick() }
}
