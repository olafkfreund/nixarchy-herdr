// The real Card.qml, driven headless by tests/card-view.sh (CASE names the
// case). Exits 0 on success, 1 on the first failed check. Every wait is bounded.
import QtQuick
import QtTest
import Quickshell
import qs.Commons
import qs.Commons as Commons

ShellRoot {
  id: shell

  property string which: Quickshell.env("CASE")
  property var steps: []
  property int step: 0
  property real mark: Date.now()

  function fail(message) { console.error("FAIL: " + which + ": " + message + " (step " + step + ")"); Qt.exit(1); return false }
  function same(got, want, what) {
    return JSON.stringify(got) === JSON.stringify(want) ? true
      : fail(what + ": got " + JSON.stringify(got) + ", want " + JSON.stringify(want))
  }
  // A step runs `act`, waits for `ready`, then runs `check`.
  function add(act, ready, check) { steps.push({ act: act, ready: ready, check: check, begun: false }) }
  function tick() {
    var s = steps[step]
    if (!s) return
    if (!s.begun) { s.begun = true; mark = Date.now(); if (s.act() === false) return; }
    // Two frames at least, so a deferred scroll or layout has happened.
    if (Date.now() - mark < 60) return
    if (!s.ready()) { if (Date.now() - mark > 4000) fail("timed out"); return }
    if (s.check() === false) return
    if (++step >= steps.length) { console.log("PASS: " + which); Qt.exit(0) }
  }
  function always() { return true }

  function find(item, pred) {
    if (!item) return null
    if (pred(item)) return item
    for (var i = 0; i < item.children.length; i++) {
      var hit = find(item.children[i], pred)
      if (hit) return hit
    }
    return null
  }
  function list() { return find(card, function (i) { return typeof i.itemAtIndex === "function" }) }
  function text(t) { return find(card, function (i) { return i.visible && i.text === t && i.font !== undefined }) }

  // n sessions with two agents each; `order` picks them, `tag` marks the data.
  function session(i, tag, agents) {
    return { name: "s" + i, host: "", running: true, readable: true, windowAddress: "", agents: 2, projects: [],
             blocked: 0, done: 0, working: 0,
             agentList: agents || [{ pane: "w" + i + ":p1", title: tag + i + "a", status: "idle", seq: 1 },
                                   { pane: "w" + i + ":p2", title: tag + i + "b", status: "idle", seq: 1 }] }
  }
  function sessions(order, tag) { return order.map(function (i) { return shell.session(i, tag) }) }
  function local(list) { HerdrStore.applyPayload(JSON.stringify({ ok: true, error: "", sessions: list }), 0) }
  function upTo(n) { var a = []; for (var i = 0; i < n; i++) a.push(i); return a }
  function shownPane() {
    var agent = model.agentAt(model.cursor)
    return agent ? agent.pane : ""
  }
  // What a row on screen says, and where it is.
  function rowOf(title) {
    var t = text(title)
    return t ? { y: Math.round(t.mapToItem(card, 0, 0).y), item: t } : null
  }

  QtObject {
    id: host
    property bool opened: true
    property bool pinned: false
    property bool pinnable: false
    property var activeCard: card
    property color foreground: Commons.Color.foreground
    property color accent: Commons.Color.accent
    property color urgent: Commons.Color.urgent
    property string fontFamily: Style.font.family
    function close() { opened = false }
  }
  HerdrModel { id: model; remote: true; host: host; textScale: Number(Quickshell.env("TEXT_SCALE") || 1) }

  FloatingWindow {
    id: win
    implicitWidth: 420
    implicitHeight: which === "look" ? 640 : 360
    visible: true
    color: Commons.Color.background
    Rectangle {
      id: page
      anchors.fill: parent
      color: Commons.Color.background
      Item {
        anchors.fill: parent
        anchors.margins: 12
        Card { id: card; panel: model; maxHeight: parent.height }
      }
    }
    TestCase { id: input; when: false; name: "input" }
  }

  Component.onCompleted: {
    if (which === "look") {
      add(mixed, function () { return text("Broken run") !== null }, function () { shoot(); return true })
      add(function () {}, function () { return shot }, function () {
        // Every title starts at the same place, whatever the mark beside it.
        var xs = ["Drop the legacy invoice table", "Rewrite the receipt formatter", "Token names for the new palette", "Broken run"]
          .map(function (t) { return Math.round(text(t).mapToItem(card, 0, 0).x) })
        return same(xs.every(function (x) { return x === xs[0] }), true, "titles line up: " + xs)
      })
    } else if (which === "list") {
      var before
      add(function () { local(sessions(upTo(20), "a")) }, function () { return list() && list().count === 20 && list().contentHeight > 400 }, function () {
        list().contentY = 300
        before = rowOf("a5a") || rowOf("a6a")
        return before ? true : fail("no row in view after scrolling")
      })
      // The cursor stays on the first row, out of view: a poll must not go back to it.
      add(function () { local(sessions(upTo(20), "b")) }, function () { return text("b6a") !== null }, function () {
        return same(list().contentY, 300, "the scroll position after a poll")
          && same(text("a6a"), null, "old data is gone")
      })
      // Fewer rows, and more again: the list is as tall as they need, up to its cap.
      var fits = function () { return Math.abs(list().height - Math.min(list().contentHeight, card.listCap)) < 1 }
      add(function () { local(sessions([2, 5], "c")) }, function () { return text("c5b") !== null && text("b6a") === null && fits() }, function () {
        return same(list().height < card.listCap, true, "two rows do not fill the card")
          && same(list().contentY, list().originY, "nothing is scrolled out of view")
          && same(Math.round(text("c2a").mapToItem(list(), 0, 0).y) < 40, true, "the first row is at the top")
      })
      add(function () { local(sessions(upTo(20), "d")) }, function () { return text("d0a") !== null && fits() }, function () {
        return same(list().height, card.listCap, "twenty rows do")
      })
      // The first rows to arrive are a host's: the cursor goes to one of them.
      add(function () { local([]); model.cursorPlaced = false; model.cursor = -1; local([]) }, always, function () {
        return same(model.cursorPlaced, false, "no row, so the cursor is not placed")
      })
      add(function () {
        HerdrStore.hostNames = ["razer"]
        HerdrStore.applyHostPayload("razer", JSON.stringify({ ok: true, sessions: sessions([1], "r") }), 0)
      }, function () { return text("r1a") !== null }, function () {
        return same(shownPane(), "w1:p1", "the first remote row is selected")
      })
    } else if (which === "follow") {
      var wanting = function (first) {
        var s = session(3, "a")
        s.agentList[0].status = "blocked"; s.agentList[0].seq = 5; s.blocked = 1
        if (first) s.agentList.reverse()
        return s
      }
      var others = function (order) { return order.map(function (i) { return i === 3 ? wanting(false) : session(i, "a") }) }
      add(function () { local(sessions(upTo(5), "a")) }, function () { return text("a4a") !== null }, function () { return true })
      add(function () { local(others([0, 1, 2, 3, 4])) }, always, function () {
        model.cursorToAgent(3, 0)
        HerdrStore.attentionKey = model.agentKey(model.sessions[3], "w3:p1")
        HerdrStore.blinkExpired = false
        model.explainKey = model.agentKey(model.sessions[3], "w3:p1")
        model.explainText = "because of this"
        return same(shownPane(), "w3:p1", "the cursor is on the agent")
      })
      // The drawn mark fades, on this agent's row and on no other.
      var blinks = function (title) {
        var t = text(title)
        return t !== null && find(t.parent, function (i) { return i.opacity < 0.95 }) !== null
      }
      var blinking = function () { return blinks("a3a") }
      var follows = function (what) {
        var title = text("a3a"), why = text("because of this")
        if (!title || !why) return fail(what + ": the agent or its explanation is not drawn")
        var row = title.parent
        return same(shownPane(), "w3:p1", what + ": cursor")
          && same(why.parent === row, true, what + ": the explanation is under its own agent")
          && same(row.lit, true, what + ": the lit row is the cursor's")
          && same(text("a3b").parent.lit, false, what + ": and no other")
          && same(blinks("a3b"), false, what + ": nothing else blinks")
          && same(rowOf("a3a").y >= 0 && rowOf("a3a").y < card.height, true, what + ": it is in view")
      }
      add(function () { local(others([0, 1, 2, 3, 4])) }, blinking, function () { return follows("same rows") })
      add(function () { local(others([3, 0, 1, 2, 4])) }, blinking, function () { return follows("moved up") })
      add(function () { local([session(0, "a"), session(1, "a"), session(2, "a"), session(4, "a"), session(5, "a"), session(6, "a"), session(7, "a"), wanting(true)]) },
        blinking, function () { return follows("moved out of view, agents swapped") })
      add(function () { local(sessions([0, 1, 2, 4], "a")) }, always, function () {
        return same(text("because of this"), null, "a gone agent takes its explanation along")
          && same(model.explainKey, "", "and its key")
          && same(model.cursor < model.navRows.length, true, "the cursor is on a row that exists")
      })
      // The pointer rests on a row while the list changes under it.
      add(function () {
        local(sessions(upTo(5), "a"))
        var t = text("a1a"); var p = t.mapToItem(card, 5, 5)
        input.mouseMove(card, p.x, p.y)
      }, function () { return shownPane() === "w1:p1" }, function () { return true })
      add(function () { local(sessions(upTo(5), "b")) }, always, function () {
        return same(shownPane(), "w1:p1", "a poll under a resting pointer keeps the row")
      })
    }
  }
  // A bit of everything, for the screenshots.
  function mixed() {
    var a = function (pane, title, status, place) { return { pane: pane, title: title, status: status, workspace: place, tab: "", seq: 1 } }
    var s = function (name, over) { return Object.assign(shell.session(0, ""), { name: name, projects: ["billing-api"] }, over) }
    HerdrStore.hostNames = ["razer", "p620", "lab"]
    HerdrStore.applyHostPayload("razer", JSON.stringify({ ok: true, sessions: [
      s("train", { done: 1, agents: 2, agentList: [a("w1:p1", "Upgrade the search index", "done", "search"), a("w1:p2", "Odd state", "strange", "")] })] }), 0)
    HerdrStore.applyHostPayload("p620", JSON.stringify({ ok: true, sessions: [] }), 0)
    HerdrStore.applyHostPayload("lab", JSON.stringify({ ok: false, error: "lab: ssh login refused" }), 0)
    local([s("default", { isDefault: true, blocked: 1, working: 1, agents: 4, agentList: [
        a("w1:p1", "Drop the legacy invoice table", "blocked", "Migration"), a("w1:p2", "Rewrite the receipt formatter", "working", "Receipts"),
        a("w1:p3", "Token names for the new palette", "idle", "Palette"), a("w1:p4", "Broken run", "error", "")] }),
      s("9", { running: false, agents: 0, agentList: [] })])
  }
  function shoot() {
    var file = Quickshell.env("SHOT")
    if (!file) { shot = true; return }
    var begun = page.grabToImage(function (r) { shell.shot = r.saveToFile(file) || fail("could not save " + file) })
    if (!begun) fail("no screenshot")
  }
  property bool shot: false

  Timer { interval: 15; running: true; repeat: true; onTriggered: shell.tick() }
}
