// The real Card.qml, driven headless by tests/card-view.sh (CASE names the
// case). Exits 0 on success, 1 on the first failed check. Every wait is bounded.
import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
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
  // A key press can run the event loop, and with it the timer: never a step in a step.
  property bool busy: false
  function tick() {
    if (busy) return
    busy = true
    try { advance() } finally { busy = false }
  }
  function advance() {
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
  function settled() { return Date.now() - mark > 350 }
  // Moves the pointer there the way a hand does: more than one step.
  function wiggle(p) { input.mouseMove(card, p.x, p.y + 4); input.mouseMove(card, p.x, p.y) }
  function typed(s) { for (var i = 0; i < s.length; i++) input.keyClick(s[i]) }
  function field(where) { return find(where || card, function (i) { return i.cursorDelegate !== undefined && i.Accessible.name === "Filter" }) }
  function apps(agents) {
    HerdrStore.hcAvailable = true
    HerdrStore.appStale = false
    HerdrStore.appSessions = [{ kind: "app", host: "", spaceId: "sp", name: "studio", running: true, readable: true, agents: agents.length,
      blocked: 0, done: 0, working: agents.length, projects: [], windowAddress: "", agentList: agents }]
    HerdrStore.notify()
  }
  function appAgent(pane, title, status) { return { pane: pane, title: title, status: status, seq: 1, cascade: [], cascadeKey: "" } }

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
  // Every action the fake script was asked for.
  FileView { id: log; path: Quickshell.env("TEST_DIR") + "/calls"; blockLoading: true; printErrors: false }
  function calls() { log.reload(); log.waitForJob(); return log.text() || "" }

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
        id: frame
        x: 12
        y: 12
        width: page.width - 24
        height: page.height - 24
        Card { id: card; panel: model; maxHeight: parent.height }
      }
    }
    // A second card on the same model, as the dropdown and the pin are.
    Loader {
      id: second
      anchors.fill: parent
      active: which === "filter"
      visible: false
      sourceComponent: Item { property alias card: twin; Card { id: twin; panel: model; maxHeight: 300 } }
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
    } else if (which === "names") {
      // What a screen reader is told: a role and a name on what matters, and
      // no mark read out, because the word is already in the row's name.
      var named = function (name, role) {
        return find(card, function (i) { return i.visible && i.Accessible.name === name && i.Accessible.role === role }) !== null
          ? true : fail("nothing visible is named: " + name)
      }
      var silent = function (mark) {
        return find(card, function (i) { return i.visible && i.text === mark && i.font !== undefined && !i.Accessible.ignored }) === null
          ? true : fail("the mark is read out: " + mark)
      }
      add(function () {}, function () { return text(model.emptyText()) !== null }, function () {
        return named(model.emptyText(), Accessible.StaticText)
      })
      add(mixed, function () { return text("Broken run") !== null }, function () {
        return named("razer running, p620 nothing running, lab: ssh login refused", Accessible.StaticText)
          && named("Shared session, 4 agents, 1 needs you", Accessible.ListItem)
          && named("Workspace 9, stopped", Accessible.ListItem)
          && named("Broken run, error", Accessible.ListItem)
          && ["\u25b2", "\u2715", "\u2713", "\u25cf", "\u25cb", "?", "\u2013"].every(silent)
      })
      add(function () { model.ask(model.sessions[0], "kill") }, function () { return model.confirmOpen }, function () {
        return named(model.plain(model.confirmMessage()), Accessible.Dialog)
          && named("Cancel", Accessible.Button) && named("Kill", Accessible.Button)
      })
      add(function () { model.closeConfirm(); model.actionError = "it did not work" }, function () { return model.errorLine() !== "" }, function () {
        return named(model.errorLine(), Accessible.AlertMessage)
      })
    } else if (which === "dialog") {
      var answers = []
      var box = function () { return find(card, function (i) { return i.dialog !== undefined }) }
      var button = function (label) { var t = find(box(), function (i) { return i.text === label && i.font !== undefined }); return t ? t.parent : null }
      var middle = function (item) { return item.mapToItem(card, item.width / 2, item.height / 2) }
      var names = []
      for (var n = 0; n < 500; n++) names.push({ address: "t" + (1000 + n), title: "helper" })
      var ask = function () {
        model.confirmAgent = { pane: "w0:p1", title: "lead", cascade: names, cascadeKey: "k" }
        model.ask(model.sessions[0], "appkill")
      }
      var opened = function () { return box().opened && box().activeFocus }
      var flick = function () { return find(box(), function (i) { return i.contentY !== undefined }) }
      var inside = function (item) {
        var p = item.mapToItem(card, 0, 0)
        return p.x >= 0 && p.y >= 0 && p.x + item.width <= card.width && p.y + item.height <= card.height
      }
      add(function () { local(sessions(upTo(3), "a")) }, function () { return text("a0a") !== null }, function () {
        box().canceled.connect(function () { answers.push("no") })
        box().confirmed.connect(function () { answers.push("yes") })
        return true
      })
      add(ask, opened, function () {
        return same(box().dialog.selectedIndex, 0, "it opens on Cancel")
          && same(inside(button("Cancel")) && inside(button("Kill")), true, "both buttons are in the card")
          && same(flick() !== null && flick().contentHeight > flick().height, true, "500 names scroll")
      })
      // Scrolling reaches the last name and leaves the selection alone.
      var y0 = 0
      add(function () { y0 = flick().contentY; input.keyClick(Qt.Key_Down) }, function () { return flick().contentY > y0 }, function () { y0 = flick().contentY; return true })
      add(function () { input.keyClick(Qt.Key_PageDown) }, function () { return flick().contentY > y0 + 40 }, function () { return true })
      add(function () { for (var i = 0; i < 400; i++) input.keyClick(Qt.Key_PageDown) }, always, function () {
        return same(Math.abs(flick().contentY - (flick().contentHeight - flick().height)) < 1, true, "the end can be reached")
          && same(/t1499 helper\.$/.test(box().message), true, "and it is the last name")
          && same(box().dialog.selectedIndex, 0, "scrolling selects nothing")
      })
      add(function () { input.keyClick(Qt.Key_PageUp); input.keyClick(Qt.Key_Up); input.keyClick(Qt.Key_Z); input.keyClick(Qt.Key_X) }, always, function () {
        return same(answers, [], "no other key answers") && same(box().dialog.selectedIndex, 0, "or selects")
      })
      // Every key that switches, there and back.
      add(function () {}, always, function () {
        var keys = [Qt.Key_Left, Qt.Key_Right, Qt.Key_Tab, Qt.Key_Backtab, "h", "l"]
        for (var i = 0; i < keys.length; i++) {
          input.keyClick(keys[i], keys[i] === Qt.Key_Backtab ? Qt.ShiftModifier : Qt.NoModifier)
          if (!same(box().dialog.selectedIndex, (i + 1) % 2, "key " + i + " switches")) return false
        }
        input.keyClick(Qt.Key_Right)
        return same(box().dialog.selectedIndex, 1, "Kill is selected")
      })
      add(function () { input.keyClick(Qt.Key_Escape) }, function () { return !model.confirmOpen }, function () { return same(answers, ["no"], "Escape cancels") })
      // The pointer rests where Kill appears: Return still cancels. Twice.
      var parked = function (key) {
        add(function () { answers = []; var p = middle(button("Kill")); input.mouseMove(card, p.x, p.y); ask() }, opened, function () {
          var p = middle(button("Kill")); input.mouseMove(card, p.x + 1, p.y + 1)
          return same(box().dialog.selectedIndex, 0, "hovering does not select Kill")
        })
        add(function () { input.keyClick(key) }, function () { return !model.confirmOpen }, function () { return same(answers, ["no"], "and the key cancels") })
      }
      parked(Qt.Key_Return); parked(Qt.Key_Enter)
      // A click outside cancels, and does not open the row below it.
      var onRow = function () { var p = text("a1a").mapToItem(card, 0, 5); return { x: 6, y: p.y } }
      var wait = function () { return Date.now() - mark > 300 }
      add(function () { answers = []; ask() }, opened, function () {
        var p = onRow(), d = box().dialog.mapToItem(card, 0, 0)
        if (!same(p.x < d.x && p.y > 0 && p.y < card.height, true, "the click is on a row, beside the dialog")) return false
        input.mouseClick(card, p.x, p.y); return true
      })
      add(function () {}, function () { return !model.confirmOpen && wait() }, function () {
        return same(answers, ["no"], "a click outside cancels") && same(calls(), "", "and starts nothing")
      })
      // The same click without the dialog does open it, so the check above sees it.
      add(function () { var p = onRow(); input.mouseClick(card, p.x, p.y) }, function () { return calls() !== "" }, function () {
        host.opened = true
        return same(/s1/.test(calls()), true, "the row was opened: " + calls())
      })
      // On purpose: one answer each, by key and by click.
      add(function () { answers = []; ask() }, opened, function () { input.keyClick(Qt.Key_Tab); input.keyClick(Qt.Key_Return); input.keyClick(Qt.Key_Return); return true })
      add(function () {}, function () { return !model.confirmOpen }, function () { return same(answers, ["yes"], "Tab and Return confirm once") })
      add(function () { answers = []; ask() }, opened, function () {
        var p = middle(button("Kill")); input.mouseClick(card, p.x, p.y); return true
      })
      add(function () {}, function () { return !model.confirmOpen }, function () { return same(answers, ["yes"], "a click confirms once") })
      // The text follows the size, and a short question does not scroll.
      var size = function () { return find(box(), function (i) { return i.text === box().message && i.font !== undefined }).font.pixelSize }
      var small = 0
      add(function () { model.textScale = 0.8; model.ask(model.sessions[0], "kill") }, opened, function () { small = size(); return true })
      add(function () { model.textScale = 1.6 }, always, function () {
        return same(size() > small * 1.8, true, "text at 1.6 against 0.8: " + size() + " and " + small)
          && same(inside(button("Cancel")) && inside(button("Kill")), true, "the buttons still fit")
      })
      // The smallest pinned card (Panel.qml: 210 by 120, less its padding and
      // border), at every text size: a line of the question and both buttons.
      var smallest = function (scale) {
        add(function () {
          model.closeConfirm(); model.textScale = scale
          var inset = 2 * Style.spacing.popupPadding + 4
          frame.width = Style.space(210) - inset; frame.height = Style.space(120) - inset
          ask()
        }, opened, function () {
          var line = find(box(), function (i) { return i.text === box().message && i.font !== undefined })
          var a = button("Cancel"), b = button("Kill"), where = "smallest pin at " + scale + ": "
          return same(inside(a) && inside(b), true, where + "both buttons are in the card")
            && same(a.mapToItem(card, a.width, 0).x <= b.mapToItem(card, 0, 0).x, true, where + "beside each other")
            && same(inside(flick()) && flick().height >= line.contentHeight / line.lineCount - 1, true,
                    where + "a whole line shows, " + flick().height + " of " + line.contentHeight / line.lineCount)
            && same(flick().mapToItem(card, 0, flick().height).y <= a.mapToItem(card, 0, 0).y, true, where + "above the buttons")
        })
      }
      smallest(0.8); smallest(1.0); smallest(1.6)
      add(function () { shoot() }, function () { return shot }, always)
    } else if (which === "filter") {
      var all = null
      var rows = function () { return model.navRows.length }
      add(function () { local(sessions(upTo(12), "a")); card.forceActiveFocus() }, function () { return text("a0a") !== null }, function () {
        all = rows()
        return same(field() === null || !field().visible, true, "no line without a filter")
      })
      // Letters that are keys in the list are only text here.
      add(function () { input.keyClick("/") }, function () { return field() && field().activeFocus }, function () {
        typed("jxK /i")
        return same(field().text, "jxK /i", "all of it was typed") && same(model.confirmOpen, false, "no question")
          && same(rows(), 0, "nothing matches") && same(text("Nothing matches. Esc clears the filter.") !== null, true, "and it says so")
      })
      add(function () { input.keyClick(Qt.Key_Delete); input.keyClick(Qt.Key_Home); input.keyClick(Qt.Key_Delete) }, settled, function () {
        return same(field().text, "xK /i", "Delete edits") && same(model.confirmOpen, false, "and asks nothing") && same(calls(), "", "nothing ran")
      })
      add(function () { input.keyClick(Qt.Key_Escape) }, always, function () {
        return same(rows(), all, "Escape clears") && same(host.opened, true, "and does not close")
          && same(card.activeFocus, true, "the list has the keys again") && same(field() === null || !field().visible, true, "the line is gone")
      })
      // Arrows move while typing; a poll changes neither text nor focus.
      add(function () { input.keyClick("/"); typed("a1") }, function () { return rows() === 6 }, function () {
        var was = model.cursor
        input.keyClick(Qt.Key_Down); if (!same(model.cursor, was + 1, "Down moves")) return false
        input.keyClick(Qt.Key_Up); return same(model.cursor, was, "Up moves back")
          && same(text("6 of 24") !== null, true, "the count shows")
      })
      add(function () { shoot(); local(sessions(upTo(12), "a")) }, settled, function () {
        return same(field().text, "a1", "a poll keeps the text") && same(field().activeFocus, true, "and the focus") && same(rows(), 6, "and the rows")
      })
      // Enter keeps the filter and gives the keys back; / returns to the line.
      add(function () { input.keyClick(Qt.Key_Return) }, always, function () {
        return same(card.activeFocus, true, "Enter goes to the list") && same(rows(), 6, "the filter stays") && same(calls(), "", "nothing was opened")
          && same(field().visible, true, "the line stays")
      })
      add(function () { var was = model.cursor; input.keyClick("j"); same(model.cursor, was + 1, "j moves again"); input.keyClick("/") },
        function () { return field().activeFocus }, function () { typed("0"); return same(card.hasKeys, true, "the card still has the keys") && same(field().text, "a10", "typing goes on") && same(rows(), 2, "narrower") })
      // The other card on this model, as after pinning.
      add(function () { host.activeCard = second.item.card; second.visible = true }, always, function () {
        return same(field(second.item.card).text, "a10", "the other card has the text")
          && same(find(second.item.card, function (i) { return i.text === "a10a" }) !== null, true, "and the rows")
          && same(find(second.item.card, function (i) { return i.text === "a1a" }), null, "and only those")
      })
      add(function () { host.activeCard = card; second.visible = false; input.keyClick(Qt.Key_Return); input.keyClick(Qt.Key_Escape) }, always, function () {
        return same(rows(), all, "Escape in the list clears") && same(host.opened, true, "without closing")
      })
      add(function () { input.keyClick(Qt.Key_Escape) }, always, function () { return same(host.opened, false, "the next one closes") })
      // Closed from outside with a filter on: gone when it opens again.
      add(function () { host.opened = true; card.forceActiveFocus(); input.keyClick("/"); typed("a10") }, function () { return rows() === 2 }, function () {
        host.opened = false; return true
      })
      add(function () { host.opened = true; card.forceActiveFocus() }, always, function () {
        input.keyClick("j")
        return same(rows(), all, "all rows are back") && same(model.filterText, "", "no filter") && same(card.activeFocus, true, "the list has the keys")
      })
      // An empty line left with Enter closes; one with a question open takes no keys.
      add(function () { input.keyClick("/"); input.keyClick(Qt.Key_Return) }, always, function () { return same(field() === null || !field().visible, true, "an empty line closes") })
      // Tab goes to who needs you, from the list and while typing.
      add(function () {
        var s = sessions(upTo(12), "a"); s[2].agentList[1].status = "done"; s[9].agentList[0].status = "blocked"
        local(s)
      }, always, function () {
        input.keyClick(Qt.Key_Tab); if (!same(shownPane(), "w9:p1", "Tab: the blocked one")) return false
        input.keyClick(Qt.Key_Tab); if (!same(shownPane(), "w2:p2", "Tab: the done one")) return false
        input.keyClick(Qt.Key_Backtab, Qt.ShiftModifier); if (!same(shownPane(), "w9:p1", "Shift+Tab: back")) return false
        input.keyClick("/"); input.keyClick(Qt.Key_Tab)
        return same(shownPane(), "w2:p2", "Tab while the line is open") && same(field().activeFocus, true, "which keeps the focus") && same(field().text, "", "and its text")
      })
      add(function () { input.keyClick(Qt.Key_Tab, Qt.ShiftModifier) }, settled, function () {
        var r = rowOf("a9a"); if (!same(r !== null && r.y >= 0 && r.y < card.height, true, "the row jumped to is in view")) return false
        input.keyClick(Qt.Key_Escape); return same(shownPane(), "w9:p1", "Shift+Tab as some keyboards send it")
      })
      // o goes to the agent under the cursor, not to the first of its space.
      add(function () { local([]); apps([appAgent("t1", "One", "working"), appAgent("t2", "Two", "working")]) }, function () { return text("Two") !== null }, function () {
        model.cursorToAgent(0, 1); input.keyClick("o"); return same(shownPane(), "t2", "on the second agent")
      })
      add(function () {}, function () { return calls() !== "" }, function () { return same(calls().trim(), "app-focus t2", "o") })
    } else if (which === "pointer") {
      // Two live agents, the pointer resting on the selected one.
      var one = null
      add(function () { apps([appAgent("t1", "One", "working"), appAgent("t2", "Two", "working")]) }, function () { return text("One") !== null }, function () {
        card.forceActiveFocus(); one = text("One").mapToItem(card, 5, 5); wiggle(one)
        return true
      })
      add(function () {}, function () { return shownPane() === "t1" }, function () { return true })
      // Without a filter: the row that slides under it is not selected by that.
      add(function () { wiggle(text("Two").mapToItem(card, 5, 5)); wiggle(one); model.moveCursor(1) }, settled, function () { return same(shownPane(), "t2", "the arrows win over a resting pointer") })
      add(function () { apps([appAgent("t2", "Two", "working"), appAgent("t1", "One", "working")]) }, settled, function () { return same(shownPane(), "t2", "it follows its agent up") })
      add(function () { apps([appAgent("t1", "One", "working"), appAgent("t2", "Two", "working")]) }, settled, function () {
        return same(shownPane(), "t2", "and down again") && same(text("One").parent.lit, false, "the row under the pointer does not look selected")
      })
      add(function () { wiggle({ x: one.x + 9, y: one.y }) }, function () { return shownPane() === "t1" }, function () { model.setFilter("working"); return same(shownPane(), "t1", "a moved pointer selects") })
      // The filter line moved the list down: rest on it again.
      add(function () {}, settled, function () { one = text("One").mapToItem(card, 5, 5); wiggle(one); return same(shownPane(), "t1", "still selected") })
      // A poll filters it out, and the other one slides under the pointer.
      for (var again = 0; again < 2; again++)
        add(function () { apps([appAgent("t1", "One", "idle"), appAgent("t2", "Two", "working")]) }, settled, function () {
          input.keyClick("i"); input.keyClick("x"); input.keyClick("K"); input.keyClick("w")
          return same(model.cursor, -1, "nothing is selected") && same(model.confirmOpen, false, "no question")
            && same(Math.abs(text("Two").mapToItem(card, 0, 0).y - (one.y - 5)) < 12, true, "the other agent is under the pointer")
        })
      add(function () {}, settled, function () { return same(calls(), "", "nothing ran") })
      // The menu centres itself again when its list gets shorter: the card moves, not the hand.
      add(function () { frame.y += 9 }, settled, function () {
        input.keyClick("i")
        return same(model.cursor, -1, "a card that moves under the pointer selects nothing") && same(calls(), "", "and nothing ran")
      })
      // The same key does act once a row is selected, so the check above sees it.
      add(function () { input.keyClick("j"); input.keyClick("i") }, function () { return calls() !== "" }, function () { return same(calls().trim(), "app-interrupt t2", "i") })
    } else if (which === "peek" || which === "peeksmall") {
      var screen = function () { return find(card, function (i) { return i.visible && i.font !== undefined && /^line 1\n/.test(i.text || "") }) }
      // Line n of the 40 lies whole inside the block, the list and the card.
      var sees = function (n) {
        var s = screen()
        if (!s) return false
        var each = s.contentHeight / 40, top = (n - 1) * each
        for (var box of [s.parent, list(), card]) {
          var y = s.mapToItem(box, 0, top).y
          if (y < -1 || y + each > box.height + 1) return false
        }
        return true
      }
      var reads = function () { return calls().split("\n").filter(function (l) { return /^peek/.test(l) }).length }
      var note = function () { return find(card, function (i) { return i.visible && i.font !== undefined && /^last 40 lines · \d\d:\d\d · v reads again$/.test(i.text || "") }) }
      var busy = function () {
        var s = sessions(upTo(6), "a")
        s[2].agentList[0].workspace = "a place"; s[2].agentList[0].tab = "a tab"
        return s
      }
      if (which === "peeksmall") {
        var smallPeek = function (scale) {
          add(function () {
            model.hideExplain(); model.textScale = scale
            var inset = 2 * Style.spacing.popupPadding + 4
            frame.width = Style.space(210) - inset; frame.height = Style.space(120) - inset
            local(busy()); card.forceActiveFocus(); model.cursorToAgent(2, 0); input.keyClick("v")
          }, function () { return screen() !== null && settled() }, function () {
            var where = "smallest pin at " + scale + ": "
            return same([sees(39), sees(40)], [true, true], where + "the last two lines are readable")
              && same(sees(1), false, where + "the first is not in view")
          })
          add(function () { local(busy()) }, settled, function () { return same(sees(40), true, "at " + scale + " a poll keeps it in view") })
          add(function () { input.keyClick(Qt.Key_PageUp) }, settled, function () { return same(sees(40), false, "at " + scale + " PageUp goes back") })
        }
        smallPeek(0.8); smallPeek(1.0); smallPeek(1.6)
        add(function () { input.keyClick(Qt.Key_PageDown) }, settled, function () { return same(sees(40), true, "and PageDown forward") })
        add(function () { shoot() }, function () { return shot }, always)
      } else {
        add(function () { local(busy()); card.forceActiveFocus(); model.cursorToAgent(2, 0) }, function () { return text("a2a") !== null }, function () { return same(reads(), 0, "nothing read yet") })
        add(function () { input.keyClick("v") }, function () { return screen() !== null && settled() }, function () {
          return same(note() !== null, true, "the time is shown") && same([sees(40), sees(1)], [true, false], "it opens at the end")
            && same(Math.abs(screen().y / (screen().contentHeight / 40) % 1) < 0.01, true, "no line is cut in half")
            && same(text("a2a") !== null && rowOf("a2a").y > list().y, true, "under the agent's own row")
        })
        add(function () { shoot() }, function () { return shot }, always)
        add(function () { for (var i = 0; i < 9; i++) input.keyClick(Qt.Key_PageUp) }, settled, function () { return same([sees(1), sees(40)], [true, false], "PageUp, to the first line and no further") })
        add(function () { local(busy()) }, settled, function () { return same(sees(1), true, "a poll keeps the place") && same(reads(), 1, "and reads nothing") })
        add(function () { for (var i = 0; i < 9; i++) input.keyClick(Qt.Key_PageDown) }, settled, function () { return same(sees(40), true, "PageDown, to the last") })
        // The wheel: the text first, and at its end the list.
        var at = 0
        var wheel = function (turns) {
          var p = screen().parent.mapToItem(card, 20, screen().parent.height / 2)
          input.mouseWheel(card, p.x, p.y, 0, turns * 120)
        }
        add(function () { at = list().contentY; wheel(1) }, settled, function () { return same(sees(40), false, "the wheel scrolls the text") && same(list().contentY, at, "and not the list") })
        add(function () { wheel(-1); wheel(-1) }, settled, function () { return same(sees(40) || list().contentY > at, true, "back at the end") })
        add(function () { at = list().contentY; wheel(-1) }, settled, function () { return same(list().contentY > at, true, "at the end the wheel moves the list") })
        add(function () { input.keyClick("v") }, settled, function () { return same(reads(), 2, "v reads again") && same(sees(40), true, "and shows the end") })
        // Esc: the peek, then the filter, then the surface.
        add(function () { input.keyClick("/"); typed("a2") }, settled, function () { return same(screen() !== null, true, "the peek stays while its agent does") })
        add(function () { input.keyClick(Qt.Key_PageUp) }, settled, function () { return same(sees(40), false, "PageUp scrolls it while the filter has the keys") && same(field().text, "a2", "and types nothing") })
        add(function () { typed("v") }, settled, function () { return same(field().text, "a2v", "v is text in the filter line") && same(reads(), 2, "and reads nothing") })
        add(function () { input.keyClick(Qt.Key_Backspace); model.cursorToAgent(0, 0) }, settled, function () { return same(field().text, "a2", "back to one session") })
        add(function () { input.keyClick(Qt.Key_Return); input.keyClick("v") }, function () { return screen() !== null }, function () { return same(reads(), 3, "read under a filter") })
        add(function () { input.keyClick("/"); input.keyClick(Qt.Key_Escape) }, settled, function () {
          return same(model.explainPeek, false, "Esc in the line closes the peek") && same(field().text, "a2", "and keeps the filter") && same(field().activeFocus, true, "and the typing") })
        add(function () { input.keyClick(Qt.Key_Return); input.keyClick("v") }, function () { return screen() !== null }, always)
        add(function () { input.keyClick(Qt.Key_Escape) }, settled, function () { return same([model.explainPeek, model.filterText, host.opened], [false, "a2", true], "Esc on the list: the peek") })
        add(function () { input.keyClick(Qt.Key_Escape) }, settled, function () { return same([model.filterText, host.opened], ["", true], "then the filter") })
        add(function () { input.keyClick("v") }, function () { return screen() !== null }, always)
        add(function () { input.keyClick(Qt.Key_Down) }, settled, function () { return same(model.explainPeek, false, "moving on closes it") })
        add(function () { input.keyClick(Qt.Key_Escape) }, settled, function () { return same(host.opened, false, "then the surface") })
      }
    } else if (which === "small") {
      var fitsIn = function (scale) {
        add(function () {
          model.setFilter(""); model.textScale = scale
          var inset = 2 * Style.spacing.popupPadding + 4
          frame.width = Style.space(210) - inset; frame.height = Style.space(120) - inset
          var s = sessions(upTo(5), "a"); s[4].agentList[0].status = "blocked"; s[4].blocked = 1
          local(s); card.forceActiveFocus(); input.keyClick("/"); typed("a1")
        }, function () { return text("a1a") !== null && text("a4a") === null && settled() }, function () {
          var where = "smallest pin at " + scale + ": "
          var f = field().parent, note = find(f, function (i) { return i.text !== undefined && /^2/.test(i.text) && i.font !== undefined })
          var edge = function (i) { var p = i.mapToItem(card, 0, 0); return { l: p.x, t: p.y, r: p.x + i.width, b: p.y + i.height } }
          var a = edge(field()), n = edge(note), l = edge(list())
          return same(a.l >= 0 && n.r <= card.width + 1 && a.r <= n.l + 1, true, where + "the text and the count are beside each other: " + JSON.stringify([a, n]))
            && same(a.r - a.l > 30 * scale, true, where + "there is room to type")
            && same(note.truncated, false, where + "the count is whole: " + note.text)
            && same(/1/.test(note.text.slice(1)), true, where + "and says one is hidden")
            && same(a.b <= l.t && l.b <= card.height + 1, true, where + "the list is under it, inside the card: " + JSON.stringify([l, card.height]))
            && same(l.b - l.t >= text("a1a").height, true, where + "a line of a row shows")
        })
      }
      fitsIn(0.8); fitsIn(1.0); fitsIn(1.6)
      add(function () { shoot() }, function () { return shot }, always)
    } else if (which === "list") {
      var before
      add(function () { local(sessions(upTo(20), "a")) }, function () { return list() && list().count === 20 && list().contentHeight > 400 }, function () {
        list().contentY = 300
        before = { title: "a5a", y: rowOf("a5a").y }
        return same(before.y > 0 && before.y < card.height, true, "the row is in view after scrolling")
      })
      // The cursor stays on the first row, out of view: a poll must not go back to it.
      add(function () { local(sessions(upTo(20), "b")) }, function () { return text("b6a") !== null }, function () {
        return same(list().contentY, 300, "the scroll position after a poll")
          && same(rowOf(before.title.replace("a", "b")).y, before.y, "the same agent is at the same place")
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
        wiggle(p)
      }, function () { return shownPane() === "w1:p1" }, function () { return true })
      add(function () { local(sessions(upTo(5), "b")) }, always, function () {
        return same(shownPane(), "w1:p1", "a poll under a resting pointer keeps the row")
      })
      // Whatever moves, the hovered row is the one under the pointer, and no other.
      var at = null
      var hoveredTitles = function () {
        var out = []
        for (var i = 0; i < 8; i++) for (var s of ["a", "b"]) {
          var t = text("h" + i + s)
          if (t && find(t.parent, function (x) { return x.containsMouse === true && x.cursorShape !== undefined })) out.push(t.text)
        }
        return out
      }
      var underPointer = function () {
        for (var i = 0; i < 8; i++) for (var s of ["a", "b"]) {
          var t = text("h" + i + s); if (!t) continue
          var top = t.parent.mapToItem(card, 0, 0).y
          if (at.y >= top && at.y < top + t.parent.baseHeight) return [t.text]
        }
        return []
      }
      var swapped = function () { var s = session(1, "h"); s.agentList.reverse(); return s }
      add(function () {
        local(sessions(upTo(5), "h"))
      }, function () { return text("h1a") !== null }, function () {
        var p = text("h1a").mapToItem(card, 5, 5); at = { x: p.x, y: p.y }
        input.mouseMove(card, at.x, at.y); return true
      })
      var hovers = function (what, rows) {
        // Within a frame or two of the move: none until the pointer moves again
        // is fine, another row is not.
        add(function () { local(rows) }, function () {
          var got = hoveredTitles()
          return got.length === 0 || JSON.stringify(got) === JSON.stringify(underPointer())
        }, always)
      }
      hovers("same rows", sessions(upTo(5), "h"))
      hovers("agents swapped", [session(0, "h"), swapped(), session(2, "h")])
      hovers("its session moved", sessions([1, 0, 2, 3], "h"))
      hovers("its session gone", sessions([0, 2, 3], "h"))
      hovers("nothing left under it", [])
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
