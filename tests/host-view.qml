// The real menu with its host view, driven headless by tests/host-view.sh (CASE
// names the case). Exits 0 on success, 1 on the first failed check.
import QtQuick
import QtTest
import Quickshell
import Quickshell.Io

ShellRoot {
  id: shell

  property string which: Quickshell.env("CASE")
  property string dir: Quickshell.env("TEST_DIR")
  property string hostsPath: Quickshell.env("HOME") + "/.config/omarchy/herdr.json"
  property var steps: []
  property int step: 0
  property real mark: Date.now()

  function fail(message) { console.error("FAIL: " + which + ": " + message + " (step " + step + ")"); Qt.exit(1); return false }
  function same(got, want, what) {
    return JSON.stringify(got) === JSON.stringify(want) ? true
      : fail(what + ": got " + JSON.stringify(got) + ", want " + JSON.stringify(want))
  }
  function add(act, ready, check) { steps.push({ act: act, ready: ready, check: check, begun: false }) }
  property bool busy: false
  function tick() {
    if (busy) return
    busy = true
    try { advance() } finally { busy = false }
  }
  function advance() {
    var s = steps[step]
    if (!s) return
    if (!s.begun) { s.begun = true; mark = Date.now(); if (s.act() === false) return }
    if (Date.now() - mark < 60) return
    if (!s.ready()) { if (Date.now() - mark > 6000) fail("timed out, calls: " + calls()); return }
    if (s.check() === false) return
    if (++step >= steps.length) { console.log("PASS: " + which); Qt.exit(0) }
  }
  function settled() { return Date.now() - mark > 400 }
  function yes() { return true }

  function find(item, pred) {
    if (!item) return null
    if (pred(item)) return item
    for (var i = 0; i < item.children.length; i++) {
      var hit = find(item.children[i], pred)
      if (hit) return hit
    }
    return null
  }
  property var menu: loader.item
  property var card: menu ? menu.activeCard : null
  property var view: null
  property var field: null
  property var question: null
  property var input: null
  Component { id: inputComp; TestCase { when: false; name: "input" } }

  FileView { id: callFile; path: shell.dir + "/calls"; blockLoading: true; printErrors: false }
  FileView { id: endFile; path: shell.dir + "/ended"; blockLoading: true; printErrors: false }
  FileView { id: jsonFile; path: shell.hostsPath; blockLoading: true; printErrors: false }
  function linesOf(file) { file.reload(); file.waitForJob(); return (file.text() || "").split("\n").filter(function (l) { return l !== "" }) }
  function calls() { return linesOf(callFile) }
  function saves() { return calls().filter(function (l) { return /^hosts-(add|remove)/.test(l) }) }
  function tests() { return calls().filter(function (l) { return /health$/.test(l) }).map(function (l) { return l.split(" ")[1] }) }
  function onDisk() { return JSON.parse(linesOf(jsonFile).join("\n")) }
  Process { id: sh; function go(line) { command = ["sh", "-c", line]; running = true } }

  function key(k) { input.keyClick(k) }
  function typed(s) { for (var i = 0; i < s.length; i++) input.keyClick(s[i]) }
  function names() { return view.rows.map(function (r) { return (r.listed ? "" : "+") + r.name }) }
  function idle() { return !view.looking && view.queue.length === 0
    && Object.keys(view.results).every(function (n) { return view.results[n].state !== "testing" }) }

  // Opens the menu and finds the pieces the cases use.
  function begin() {
    add(function () { menu.open("{}") }, function () { return menu.activeCard.activeFocus && HerdrStore.hostNames.length > 0 }, function () {
      var page = card.parent
      view = find(page, function (i) { return typeof i.rowsFor === "function" })
      field = find(page, function (i) { return i.cursorDelegate !== undefined && i.Accessible.name !== "Filter" })
      question = find(view, function (i) { return i.confirmText === "Remove" })
      input = inputComp.createObject(page)
      return view && field && question ? true : fail("a piece of the menu is missing")
    })
  }
  function openView() {
    begin()
    add(function () { key("m") }, function () { return view.activeFocus && idle() }, yes)
  }

  property bool shot: false
  function shoot(name) {
    if (!Quickshell.env("SHOT")) { shot = true; return }
    shot = false
    card.parent.parent.grabToImage(function (r) { r.saveToFile(Quickshell.env("SHOT") + name + ".png"); shot = true })
  }

  Component.onCompleted: {
    var hold = function (what) { return function () { sh.go("touch '" + dir + "/hold-" + what + "'") } }
    var release = function (what) { return function () { sh.go("rm -f '" + dir + "/hold-" + what + "'") } }
    if (which === "keys") {
      openView()
      add(function () {}, yes, function () {
        return same(names(), ["alpha", "beta", "+gamma", "+media-player"], "rows")
          && same(tests().sort(), ["alpha", "beta"], "only the listed hosts are tested")
          && same(calls().filter(function (l) { return l === "hosts-suggest" }).length, 1, "one look for suggestions")
          && same([card.visible, view.visible, view.selected], [false, true, "alpha"], "the view is in place of the list")
      })
      add(function () { key("j"); key(Qt.Key_Down); key("k"); key(Qt.Key_Down); key(Qt.Key_Down); key(Qt.Key_Down) }, settled, function () {
        return same(view.selected, "media-player", "moved to the end") && same(calls().length, 3, "moving calls nothing")
      })
      add(function () { key("t") }, function () { return tests().length === 3 && idle() }, function () {
        return same(tests()[2], "media-player", "t tests the suggestion") && same(saves(), [], "t adds nothing")
      })
      add(function () { key("k"); key(Qt.Key_Return) }, function () { return names().indexOf("gamma") >= 0 && tests().length === 4 && idle() }, function () {
        return same(saves(), ["hosts-add gamma"], "Enter adds once")
          && same(onDisk(), { other: { keep: true }, hosts: ["alpha", "beta", "gamma"] }, "the file")
          && same([names(), view.selected, tests()[3]], [["alpha", "beta", "gamma", "+media-player"], "gamma", "gamma"], "it is a host now, and tested")
      })
      add(function () { key(Qt.Key_Return) }, function () { return tests().length === 5 && idle() }, function () {
        return same([tests()[4], saves().length], ["gamma", 1], "Enter on a host tests it again")
      })
      add(function () { key("n") }, function () { return field.activeFocus }, function () { return same(menu.inputMode, "host", "the line") })
      add(function () { typed("user@x"); key(Qt.Key_Return) }, settled, function () {
        return same([view.errorText, saves().length, field.text], ["not a host name", 1, "user@x"], "a bad name is refused and kept")
      })
      add(function () { field.text = ""; typed("typed"); key(Qt.Key_Return) }, function () { return names().indexOf("typed") >= 0 && view.activeFocus && idle() }, function () {
        return same([saves(), menu.inputMode, view.selected], [["hosts-add gamma", "hosts-add typed"], "", "typed"], "a typed name is added once")
      })
      add(function () { key("n") }, function () { return field.activeFocus }, yes)
      add(function () { typed("nope"); key(Qt.Key_Escape) }, function () { return view.activeFocus }, function () {
        return same([menu.inputMode, menu.hostsOpen, menu.opened], ["", true, true], "Esc closes the line")
      })
      add(function () { key(Qt.Key_Escape) }, function () { return card.activeFocus }, function () {
        return same([menu.hostsOpen, menu.opened, card.visible], [false, true, true], "Esc closes the view")
      })
      add(function () { key(Qt.Key_Escape) }, settled, function () {
        return same([menu.opened, saves().length], [false, 2], "Esc closes the menu, and nothing was added")
      })
    } else if (which === "remove") {
      openView()
      add(function () { key("j"); key("x") }, function () { return question.activeFocus }, function () {
        return same([view.confirmName, question.message.indexOf("Remove beta ") === 0, question.dialog.selectedIndex], ["beta", true, 0], "the question")
      })
      add(function () { key(Qt.Key_Return) }, function () { return view.activeFocus }, function () { return same(saves(), [], "Cancel") })
      add(function () { key("x") }, function () { return question.activeFocus }, yes)
      add(function () { key(Qt.Key_Escape) }, function () { return view.activeFocus }, function () {
        return same([saves(), menu.hostsOpen], [[], true], "Esc cancels the question only")
      })
      add(function () { key("x") }, function () { return question.activeFocus }, yes)
      add(function () { key(Qt.Key_Right); key(Qt.Key_Return) }, function () { return names().indexOf("beta") < 0 }, function () {
        return same(saves(), ["hosts-remove beta"], "removed once") && same(view.selected, "", "nothing is selected after it")
          && same(onDisk(), { other: { keep: true }, hosts: ["alpha"] }, "the file")
      })
      add(function () { key("j"); key("x") }, settled, function () {
        return same([view.selected, view.confirmName], ["gamma", ""], "a suggestion cannot be removed")
      })
    } else if (which === "config") {
      var edits = function () { return calls().filter(function (l) { return / config-open/.test(l) }) }
      openView()
      add(function () { key("j"); key("j"); key("e") }, settled, function () {
        return same([view.selected, edits(), view.errorText, menu.opened], ["gamma", [], "add the host first, then edit its config", true], "a suggestion")
      })
      add(function () { key("k"); key("x") }, function () { return question.activeFocus }, yes)
      add(function () { key("e") }, settled, function () { return same(edits(), [], "nothing while a question is open") })
      add(function () { key(Qt.Key_Escape) }, function () { return view.activeFocus }, yes)
      add(function () { sh.go("touch '" + dir + "/no-terminal'") }, settled, yes)
      add(function () { key("e") }, function () { return view.errorText === "no terminal available" }, function () {
        return same([edits(), menu.opened, menu.hostsOpen], [["--host beta config-open "], true, true], "a failure leaves the menu open")
      })
      add(function () { sh.go("rm '" + dir + "/no-terminal'") }, settled, yes)
      add(function () { key("e") }, function () { return !menu.opened }, function () {
        return same(edits().length, 2, "one start for one key press") && same(saves(), [], "the host list is left alone")
      })
    } else if (which === "reading") {
      // A read that still holds the old list when the change is saved.
      var old = ""
      openView()
      var during = function (press, want) {
        add(function () { old = JSON.stringify(onDisk()); HerdrStore.hostsReading = true; press() },
            function () { return HerdrStore.hostsReadAgain && view.change === null }, function () { return names().join() !== want.join() || fail("shown too early") })
        add(function () { HerdrStore.hostsLoaded(old) }, function () { return names().join() === want.join() }, yes)
      }
      during(function () { key("j"); key("j"); key(Qt.Key_Return) }, ["alpha", "beta", "gamma", "+media-player"])
      add(function () {}, function () { return view.selected === "gamma" }, yes)
      add(function () { key("x") }, function () { return question.activeFocus }, yes)
      during(function () { key(Qt.Key_Right); key(Qt.Key_Return) }, ["alpha", "beta", "+gamma", "+media-player"])
    } else if (which === "nowatch") {
      openView()
      add(function () { sh.go("sed -i 's/\"beta\"/\"beta\",\"edited\"/' '" + hostsPath + "'") }, settled, function () {
        return same(names().indexOf("edited"), -1, "the watcher is off")
      })
      add(function () { key("j"); key("j"); key(Qt.Key_Return) }, function () { return names().indexOf("gamma") >= 0 }, function () {
        return same(names(), ["alpha", "beta", "edited", "gamma", "+media-player"], "added")
      })
      add(function () {}, function () { return view.selected === "gamma" }, yes)
      add(function () { key("x") }, function () { return question.activeFocus }, yes)
      add(function () { key(Qt.Key_Right); key(Qt.Key_Return) }, function () { return names().indexOf("gamma") < 0 }, function () {
        return same(names(), ["alpha", "beta", "edited", "+gamma", "+media-player"], "removed")
      })
    } else if (which === "busy") {
      begin()
      add(function () { sh.go("touch '" + dir + "/hold-health' '" + dir + "/hold-suggest'") }, settled, yes)
      add(function () { key("m") }, function () { return tests().length === 4 }, yes)
      add(function () {}, settled, function () { return same(tests().length, 4, "four at once") })
      // Closed from outside, as by the chord or a click beside the card.
      add(function () { menu.close() }, function () { return linesOf(endFile).length === 5 }, function () {
        return same(linesOf(endFile).sort(), ["suggest"].concat(tests()).map(function (n) { return "ended " + n }).sort(), "everything it ran has ended") && same(tests().length, 4, "and nothing new")
      })
      add(release("health"), settled, function () { return same(tests().length, 4, "nothing starts later") })
      add(release("suggest"), settled, yes)
      add(function () { menu.open("{}") }, function () { return card.activeFocus }, function () {
        return same([menu.hostsOpen, card.visible], [false, true], "opens with the list")
      })
      add(function () { key("m") }, function () { return view.activeFocus && tests().length === 34 && idle() }, function () {
        return same(view.rows.length, 32, "all tested, and the suggestions are back")
      })
    } else if (which === "save" || which === "unload" || which === "orphan") {
      openView()
      add(hold("save"), settled, yes)
      add(function () { key("j"); key("j"); key(Qt.Key_Return) }, function () { return saves().length === 1 }, function () {
        return same(view.statusText, "Saving…", "it says so")
      })
      // While it is being saved no key writes.
      add(function () { key(Qt.Key_Return); key("j"); key(Qt.Key_Return); key("n"); key("k"); key("k"); key("e"); key("x") }, settled, function () {
        return same([saves().length, menu.inputMode, view.confirmName], [1, "", ""], "one change at a time")
          && same(calls().filter(function (l) { return / config-open/.test(l) }), [], "and no edit")
      })
      add(function () { menu.close(); if (which !== "save") loader.active = false }, settled, function () {
        return same(onDisk().hosts, ["alpha", "beta"], "not saved yet")
      })
      add(release("save"), function () { return onDisk().hosts.length === 3 && HerdrStore.hostNames.length === 3 }, function () {
        return same(onDisk(), { other: { keep: true }, hosts: ["alpha", "beta", "gamma"] }, "the save went on")
      })
    } else if (which === "early") {
      // Opened before the first read of herdr.json has ended.
      begin()
      add(function () { HerdrStore.applyHosts([]); key("m") }, function () { return view.activeFocus && idle() }, function () { return same(tests(), [], "no hosts yet") })
      add(function () { HerdrStore.applyHosts(["alpha", "beta"]) }, function () { return tests().length === 2 && idle() }, function () {
        return same(tests().sort(), ["alpha", "beta"], "tested once they are known")
      })
    } else if (which === "long") {
      openView()
      var fits = function (what) {
        var list = find(view, function (i) { return typeof i.itemAtIndex === "function" })
        var row = list.itemAtIndex(view.indexOfRow(view.selected))
        if (!row) return fail(what + ": the selected row is not there")
        var top = row.mapToItem(list, 0, 0).y
        var surface = card.parent.parent
        return top >= -1 && top + row.height <= list.height + 1 && view.bodyHeight <= view.maxHeight + 1 && surface.height <= 620
          ? true : fail(what + ": row " + top + "+" + row.height + " in " + list.height + ", body " + view.bodyHeight + " of " + view.maxHeight)
      }
      add(function () {}, settled, function () { return fits("the first row") })
      add(function () { for (var i = 0; i < 31; i++) key("j") }, settled, function () {
        return same(view.selected, "media-player", "at the end") && fits("the last row")
      })
      add(function () { key("r") }, function () { return tests().length === 60 && idle() }, function () { return fits("after testing again") })
      add(function () { for (var i = 0; i < 31; i++) key("k") }, settled, function () { return same(view.selected, "host-1", "back") && fits("the first row again") })
      add(function () { key("x") }, function () { return question.activeFocus }, function () { shoot("-question"); return true })
      add(function () {}, function () { return shot }, yes)
    } else if (which === "look") {
      openView()
      add(function () { key("j") }, settled, function () { shoot(""); return true })
      add(function () {}, function () { return shot }, yes)
      add(function () { key("x") }, function () { return question.activeFocus }, yes)
      add(function () {}, settled, function () { shoot("-question"); return true })
      add(function () {}, function () { return shot }, yes)
      add(function () { key(Qt.Key_Escape) }, function () { return view.activeFocus }, yes)
      add(function () { key("n") }, function () { return field.activeFocus }, yes)
      add(function () {}, settled, function () { shoot("-line"); return true })
      add(function () {}, function () { return shot }, yes)
    } else fail("no such case")
    timer.running = true
  }

  Loader { id: loader; active: true; sourceComponent: Component { Menu {} } }
  Timer { id: timer; interval: 20; repeat: true; onTriggered: shell.tick() }
}
