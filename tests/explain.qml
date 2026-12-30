// Two real HerdrModels, run headless by tests/explain.sh. Exits 0 on success,
// 1 on the first failed assert.
import QtQuick
import Quickshell
import Quickshell.Io

ShellRoot {
  id: shell

  property string dir: Quickshell.env("TEST_DIR")
  property real phaseAt: 0
  property int phase: 0
  property var a: null
  property var b: null

  Component { id: modelComp; HerdrModel {} }
  component Host: QtObject {
    property bool opened: false
    property color foreground: "white"
    property color accent: "blue"
    property color urgent: "red"
    property string fontFamily: "sans"
  }
  Host { id: aHost; opened: true }
  Host { id: bHost; opened: true }

  // Watched, not reloaded on demand: a reload on each tick returned stale text.
  FileView { id: callLog; path: shell.dir + "/calls"; blockLoading: true; printErrors: false
             watchChanges: true; onFileChanged: reload() }

  function explains() { return calls("explain") }
  function calls(command) {
    var text = ""
    try { text = callLog.text() } catch (e) { text = "" }
    return text.split("\n").filter(function (l) { return l.indexOf(command + " ") === 0 }).length
  }

  function rowOf(model, pane) {
    for (var i = 0; i < model.navRows.length; i++) {
      var agent = model.agentAt(i)
      if (agent && agent.pane === pane) return i
    }
    return -1
  }

  function fail(message) {
    console.error("FAIL: " + message + " (phase " + phase + ", explains=" + explains()
                  + ", a=" + JSON.stringify(a ? a.explainText : null) + ")")
    Qt.exit(1)
  }

  function next() { phase++; phaseAt = Date.now() }

  Component.onCompleted: {
    a = modelComp.createObject(shell, { remote: false, host: aHost })
    b = modelComp.createObject(shell, { remote: false, host: bHost })
    phaseAt = Date.now()
  }

  function tick() {
    var waited = Date.now() - phaseAt
    if (phase === 0) {
      // Polls run for 3 s with both panels open; none of them explains.
      if (waited < 3000) return
      if (rowOf(a, "w1:p1") < 0 || rowOf(a, "w1:p2") < 0) return fail("the list never arrived")
      if (explains() + calls("peek") !== 0) return fail("a poll started an explain or a peek")
      console.log("PASS: polling with both surfaces open runs no explain and no peek")
      a.cursor = rowOf(a, "w1:p1")
      a.requestExplain()
      next()
    } else if (phase === 1) {
      // p1's run is out and sleeping before the cursor leaves it.
      if (waited < 400) return
      if (explains() !== 1 || !a.explainPending) return fail("p1's explain is not running")
      a.cursor = rowOf(a, "w1:p2")
      if (a.explainKey !== "") return fail("moving the cursor must hide the first request")
      a.requestExplain()
      next()
    } else if (phase === 2) {
      // Past p1's late answer: p2's text is still the one shown.
      if (waited < 2500) return
      if (a.explainText.indexOf("from p2") < 0) return fail("p2's answer is not shown")
      if (a.explainText.indexOf("from p1") >= 0) return fail("p1's late answer landed")
      if (a.explainPending) return fail("still pending")
      if (b.explainKey !== "" || b.explainText !== "") return fail("the other surface changed")
      if (explains() !== 2) return fail("expected exactly two explain calls")
      console.log("PASS: stopping a superseded run lands nothing on the new agent; the other surface is untouched")
      aHost.opened = false
      next()
    } else if (phase === 3) {
      if (waited < 100) return
      if (a.explainKey !== "" || a.explainText !== "") return fail("closing must hide the explanation")
      console.log("PASS: closing the panel hides it")
      aHost.opened = true
      a.cursor = rowOf(a, "w1:p1")
      a.requestPeek()
      next()
    } else if (phase === 4) {
      // p1's read is out; p2's answer comes first.
      if (waited < 400) return
      if (calls("peek") !== 1 || !a.explainPending) return fail("p1's peek is not running")
      a.cursor = rowOf(a, "w1:p2")
      a.requestPeek()
      next()
    } else if (phase === 5) {
      if (waited < 2500) return
      if (a.explainText !== "screen of p2") return fail("p2's screen is not shown")
      if (!/ [0-9][0-9]:[0-9][0-9] /.test(a.peekNote)) return fail("no time: " + a.peekNote)
      if (b.explainKey !== "") return fail("the other surface changed")
      if (calls("peek") !== 2) return fail("only a key press reads: " + calls("peek"))
      a.requestPeek()
      next()
    } else if (phase === 6) {
      if (waited < 500) return
      if (calls("peek") !== 3) return fail("a second press must read again: " + calls("peek"))
      aHost.opened = false
      next()
    } else if (phase === 7) {
      if (waited < 100) return
      if (a.explainKey !== "" || a.explainText !== "" || a.peekNote !== "") return fail("closing must hide the peek")
      console.log("PASS: a peek reads on a key press only, and closing hides it")
      Qt.exit(0)
    }
  }

  Timer { interval: 25; running: true; repeat: true; onTriggered: shell.tick() }
}
