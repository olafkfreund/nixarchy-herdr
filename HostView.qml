import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui

// The menu's other page: the machines in herdr.json with how each one is, and
// names this machine knows that could join them. A suggested machine is
// contacted only when it is tested or added.
PanelKeyCatcher {
  id: view

  // The menu's HerdrModel: colours, text size and the one action runner.
  property var panel: null
  property real maxHeight: Style.space(400)
  property bool opened: false

  // Asked of the menu, which owns the input line and the focus.
  signal nameRequested()
  signal closed()
  signal added()

  // The question needs room, also over a list of one host.
  readonly property real bodyHeight: Math.max(content.implicitHeight,
    confirmName !== "" ? Math.min(maxHeight, Math.round(Style.space(150) * panel.textScale)) : 0)

  property var suggestions: []
  property bool looking: false
  property bool lookAgain: false
  // name -> { state: "testing" | "ok" | "down", version, config, note, reason }
  property var results: ({})
  // name -> number of its newest test; an answer to an older one is dropped.
  property var runs: ({})
  property var queue: []
  property int lastRun: 0
  // The change being saved, and the host the question is about.
  property var change: null
  property string confirmName: ""
  property string message: ""

  readonly property var rows: rowsFor(HerdrStore.hostNames, suggestions)
  property var listedBefore: []
  // By name, so a list that changes never moves the selection to another host.
  property string selected: ""
  property int lastIndex: -1
  onRowsChanged: rowsMoved()

  function start() {
    opened = true
    selected = ""
    lastIndex = -1
    results = ({})
    suggestions = []
    message = ""
    justAdded = ""
    pointerGate.reset()
    rowsMoved()
    refresh()
  }

  // Ends what the view runs. A change being saved is not its own: it goes on.
  function stop() {
    opened = false
    confirmName = ""
    queue = []
    runs = ({})
    lookAgain = false
    lookProc.running = false
    for (var i = 0; i < slots.count; i++) if (slots.objectAt(i)) slots.objectAt(i).running = false
  }

  function refresh() {
    message = ""
    look()
    HerdrStore.hostNames.forEach(function (name) { view.test(name) })
  }

  // ------------------------------------------------------------ rows

  function rowsFor(hosts, offers) {
    return hosts.map(function (name) { return { name: name, listed: true, from: [], offline: false, first: false } })
      .concat(offers.filter(function (o) { return hosts.indexOf(o.name) < 0 }).map(function (o, i) {
        return { name: o.name, listed: false, from: o.from, offline: o.offline, first: i === 0 }
      }))
  }

  function indexOfRow(name) {
    for (var i = 0; i < rows.length; i++) if (rows[i].name === name) return i
    return -1
  }
  function current() { return rows[indexOfRow(selected)] || null }

  // A selected name that is gone leaves nothing selected until you move, so no
  // key can hit the row that took its place.
  function rowsMoved() {
    // One that left your list is not contacted any more, and what it still
    // answers is dropped, also when it is back as a suggestion.
    var left = listedBefore.filter(function (n) { return HerdrStore.hostNames.indexOf(n) < 0 })
    listedBefore = HerdrStore.hostNames.slice()
    var gone = Object.keys(results).filter(function (n) { return left.indexOf(n) >= 0 || indexOfRow(n) < 0 })
    if (gone.length > 0) {
      var kept = Object.assign({}, results), running = Object.assign({}, runs)
      gone.forEach(function (n) { delete kept[n]; delete running[n] })
      results = kept
      runs = running
      queue = queue.filter(function (n) { return gone.indexOf(n) < 0 })
    }
    if (confirmName !== "" && HerdrStore.hostNames.indexOf(confirmName) < 0) endConfirm()
    var at = indexOfRow(selected)
    if (at >= 0) lastIndex = at
    else if (lastIndex < 0 && rows.length > 0) select(0)
    else selected = ""
  }

  function select(index) {
    if (!rows[index]) return
    lastIndex = index
    selected = rows[index].name
    list.positionViewAtIndex(index, ListView.Contain)
  }
  function move(by) {
    var at = indexOfRow(selected)
    select(Math.max(0, Math.min(rows.length - 1, at < 0 ? lastIndex : at + by)))
  }

  // ----------------------------------------------------- suggestions

  function look() {
    if (lookProc.running || lookProc.open) { lookAgain = true; return }
    lookAgain = false
    looking = true
    lookProc.begin([panel.script, "hosts-suggest"])
  }

  function applySuggestions(text, code) {
    if (lookAgain) { Qt.callLater(look); return }
    looking = false
    if (!opened) return
    var data = null
    try { data = JSON.parse(text) } catch (e) { data = null }
    if (!data || data.ok !== true || code !== 0 || !Array.isArray(data.hosts)) {
      message = "could not read the suggestions"
      return
    }
    var sources = ["ssh config", "Tailscale", "herdr", "hc"]
    suggestions = data.hosts.filter(function (h) { return h && HerdrStore.validHostName(h.name) }).slice(0, 100)
      .map(function (h) {
        return { name: h.name, offline: h.offline === true,
                 from: sources.filter(function (s) { return Array.isArray(h.from) && h.from.indexOf(s) >= 0 }) }
      })
  }

  // ---------------------------------------------------------- health

  function setResult(name, result) {
    var next = Object.assign({}, results)
    next[name] = result
    results = next
  }

  function test(name) {
    if (!opened || !HerdrStore.validHostName(name)) return
    var next = Object.assign({}, runs)
    next[name] = ++lastRun
    runs = next
    setResult(name, { state: "testing" })
    queue = queue.filter(function (n) { return n !== name }).concat([name])
    pump()
  }

  // At most as many at once as there are slots.
  function pump() {
    for (var i = 0; i < slots.count && queue.length > 0; i++) {
      var slot = slots.objectAt(i)
      if (!slot || slot.running || slot.open) continue
      var name = queue[0]
      queue = queue.slice(1)
      slot.name = name
      slot.run = runs[name]
      slot.begin([panel.script, "--host", name, "health"])
    }
  }

  function applyHealth(name, run, text, code) {
    if (runs[name] === run && results[name]) setResult(name, readHealth(name, text, code))
    Qt.callLater(pump)
  }

  function readHealth(name, text, code) {
    var data = null
    try { data = JSON.parse(text) } catch (e) { data = null }
    var configs = ["ok", "issues", "unknown"]
    if (data && data.ok === true && code === 0 && configs.indexOf(data.config) >= 0)
      return { state: "ok", config: data.config,
               version: /^[0-9][0-9A-Za-z.+-]{0,31}$/.test(data.version) ? data.version : "",
               note: typeof data.note === "string" ? panel.plain(data.note).slice(0, 200) : "" }
    var reason = HerdrStore.hostReason(name, data, code)
    // The row names the host already.
    if (reason.indexOf(name + ": ") === 0) reason = reason.slice(name.length + 2)
    else if (reason.indexOf(name + " ") === 0) reason = reason.slice(name.length + 1)
    if (reason === "ssh login refused" || reason === "host key not accepted")
      reason += "; run ssh " + name + " once in a terminal"
    return { state: "down", reason: panel.plain(reason).slice(0, 200) }
  }

  function markOf(row, results) {
    var r = results[row.name]
    if (!r) return row.listed ? "·" : "+"
    if (r.state === "testing") return "…"
    if (r.state === "down") return "✕"
    return r.config === "issues" ? "▲" : "●"
  }
  function isBad(row, results) {
    var r = results[row.name]
    return !!r && (r.state === "down" || r.config === "issues")
  }
  function detailOf(row, results) {
    var r = results[row.name], parts = []
    if (!row.listed) parts.push("from " + row.from.join(", ") + (row.offline ? ", offline" : ""))
    if (!r) { if (row.listed) parts.push("not tested") }
    else if (r.state === "testing") parts.push("testing…")
    else if (r.state === "down") parts.push(r.reason)
    else {
      parts.push(r.version ? "herdr " + r.version : "herdr answers")
      parts.push(r.config === "ok" ? "config ok" : r.config === "unknown" ? "config not checked"
        : "config has issues" + (r.note ? ": " + r.note : ""))
    }
    return parts.join(" · ")
  }

  // ------------------------------------------------- changing the list

  // False when it did not start; the reason is on the error line.
  function save(action, name) {
    if (change) return false
    message = ""
    if (!HerdrStore.validHostName(name)) { message = "not a host name"; return false }
    if (!panel.launch(action, "", name, undefined, false)) return false
    change = { action: action, name: name }
    return true
  }

  function saved(action, ok) {
    var done = change
    change = null
    if (!ok || !done || !opened) return
    if (action === "hosts-add") {
      view.added()
      justAdded = done.name
      selectAdded()
    }
  }
  // The host just added, selected once the store has read it.
  property string justAdded: ""
  function selectAdded() {
    if (justAdded === "" || HerdrStore.hostNames.indexOf(justAdded) < 0) return
    select(indexOfRow(justAdded))
    justAdded = ""
  }

  // The first read of herdr.json can end after the view opened, and an editor
  // can add a host while it is open.
  function hostsArrived() {
    if (!opened) return
    selectAdded()
    HerdrStore.hostNames.forEach(function (n) { if (!view.results[n]) view.test(n) })
  }

  function activate() {
    var row = current()
    if (!row) return
    if (row.listed) test(row.name)
    else save("hosts-add", row.name)
  }

  // The script opens a terminal for the edit; the menu is in its way then.
  function editConfig() {
    var row = current()
    if (!row || change) return
    message = row.listed ? "" : "add the host first, then edit its config"
    if (row.listed) panel.launch("config-open", row.name, "", undefined, true)
  }

  function askRemove() {
    var row = current()
    if (!row || !row.listed || change) return
    confirmName = row.name
    Qt.callLater(function () { question.forceActiveFocus() })
  }
  function endConfirm() {
    confirmName = ""
    if (opened) Qt.callLater(function () { view.forceActiveFocus() })
  }

  // ------------------------------------------------------------ keys

  blocked: confirmName !== ""
  onCloseRequested: view.closed()
  onMoveRequested: function (dx, dy) { if (dy !== 0) view.move(dy) }
  onActivateRequested: view.activate()
  onDeleteRequested: view.askRemove()
  onTextKey: function (t, modifiers) { view.handleTextKey(t, modifiers) }
  function handleTextKey(t, modifiers) {
    if (modifiers & (Qt.AltModifier | Qt.MetaModifier)) return
    if (t === "t") { if (current()) test(selected) }
    else if (t === "e") editConfig()
    else if (t === "n") { if (!change) view.nameRequested() }
    else if (t === "r") refresh()
    else if (t === "+" || t === "=") panel.textBigger()
    else if (t === "-") panel.textSmaller()
    else if (t === "0") panel.textReset()
  }

  // ------------------------------------------------------- processes

  // One script run. Its output and its exit come in either order.
  component Run: Process {
    id: run
    property bool open: false
    property bool gotOut: false
    property bool gotExit: false
    property string out: ""
    property int code: 0
    signal answered(string text, int code)
    function begin(words) {
      gotOut = false
      gotExit = false
      open = true
      command = words
      running = true
    }
    function store(which, value) {
      if (which === "out") { out = value; gotOut = true }
      else { code = value; gotExit = true }
      if (open && gotOut && gotExit) { open = false; answered(out, code) }
    }
    stdout: StdioCollector { onStreamFinished: run.store("out", text) }
    onExited: function (exitCode) { run.store("exit", exitCode) }
    // A script that could not start says so only by this.
    onRunningChanged: if (!running && open && !gotExit) {
      open = false
      answered('{"ok":false,"error":"could not start herdr-sessions"}', -1)
    }
  }

  Run { id: lookProc; onAnswered: function (text, code) { view.applySuggestions(text, code) } }

  Instantiator {
    id: slots
    model: 4
    delegate: Run {
      id: slot
      property string name: ""
      property int run: 0
      onAnswered: function (text, code) { view.applyHealth(slot.name, slot.run, text, code) }
    }
  }

  Connections {
    target: HerdrStore
    function onHostNamesChanged() { Qt.callLater(view.hostsArrived) }
  }

  PointerMoveGate { id: pointerGate; referenceItem: view.Window.contentItem }

  // -------------------------------------------------------- the page

  readonly property string errorText: message || panel.actionError || HerdrStore.hostsFileError
  readonly property string statusText: change ? "Saving…"
    : looking ? "Looking for suggestions…"
    : HerdrStore.hostNames.length === 0 && rows.length > 0 ? "No hosts yet. Enter adds a suggestion, n takes a name."
    : rows.length === 0 ? "No hosts, and nothing to suggest. Press n to type a name."
    : rows.length === HerdrStore.hostNames.length ? "No suggestions." : ""

  Column {
    id: content
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    spacing: Style.space(6)

    PanelSectionHeader {
      id: title
      width: parent.width
      text: "Hosts"
      foreground: view.panel.foreground
      fontFamily: view.panel.fontFamily
      fontSize: Math.round(Style.font.caption * view.panel.textScale)
    }
    PanelSeparator { id: rule; width: parent.width }

    Text {
      id: errorLine
      width: parent.width
      visible: text !== ""
      text: view.errorText
      textFormat: Text.PlainText
      wrapMode: Text.Wrap
      maximumLineCount: 3
      elide: Text.ElideRight
      font.family: view.panel.fontFamily
      font.pixelSize: Math.round(Style.font.caption * view.panel.textScale)
      color: view.panel.urgent
      Accessible.role: Accessible.AlertMessage
      Accessible.name: text
    }

    ListView {
      id: list
      width: parent.width
      visible: view.rows.length > 0
      clip: true
      // Follows each row by its name, so an answer never resets the scrolling.
      model: ScriptModel { values: view.rows; objectProp: "name" }
      spacing: Style.space(1)
      boundsBehavior: Flickable.StopAtBounds
      interactive: contentHeight > height
      ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
      // A step behind contentHeight, as in Card.qml.
      property real wanted: 0
      function fit() { wanted = contentHeight }
      onContentHeightChanged: Qt.callLater(fit)
      readonly property real chrome: title.height + rule.height + hint.height + content.spacing * 3
        + (errorLine.visible ? errorLine.height + content.spacing : 0)
        + (statusLine.visible ? statusLine.height + content.spacing : 0)
      height: Math.min(wanted, Math.max(Style.space(16), view.maxHeight - chrome))

      delegate: Item {
        id: row
        required property var modelData
        required property int index
        readonly property bool active: view.selected === modelData.name
        width: list.width - (list.interactive ? Style.space(10) : 0)
        readonly property real headingHeight: modelData.first ? heading.implicitHeight : 0
        height: headingHeight + box.height
        Accessible.role: Accessible.ListItem
        Accessible.name: (modelData.listed ? "" : "Suggestion: ") + modelData.name + ", " + detail.text
        Accessible.focused: active

        Text {
          id: heading
          visible: row.modelData.first
          topPadding: Style.space(8)
          bottomPadding: Style.space(2)
          text: "Suggestions"
          textFormat: Text.PlainText
          font.family: view.panel.fontFamily
          font.pixelSize: Math.round(Style.font.caption * view.panel.textScale)
          font.bold: true
          color: Qt.alpha(view.panel.foreground, .82)
          Accessible.role: Accessible.StaticText
          Accessible.name: text
        }

        Rectangle {
          id: box
          y: row.headingHeight
          width: parent.width
          height: lines.implicitHeight + Style.space(10)
          radius: Style.cornerRadius
          color: row.active
            ? Qt.rgba(view.panel.foreground.r, view.panel.foreground.g, view.panel.foreground.b, 0.08)
            : "transparent"

          MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            onPositionChanged: function (mouse) { if (pointerGate.moved(this, mouse)) view.select(row.index) }
            onClicked: view.select(row.index)
          }

          Text {
            id: mark
            anchors.left: parent.left
            anchors.leftMargin: Style.space(6)
            anchors.top: lines.top
            width: Math.round(Style.space(14) * view.panel.textScale)
            horizontalAlignment: Text.AlignHCenter
            text: view.markOf(row.modelData, view.results)
            textFormat: Text.PlainText
            font.family: view.panel.fontFamily
            font.pixelSize: Math.round(Style.font.body * view.panel.textScale)
            color: view.isBad(row.modelData, view.results) ? view.panel.urgent : Qt.alpha(view.panel.foreground, .82)
            Accessible.ignored: true
          }

          Column {
            id: lines
            anchors.left: mark.right
            anchors.leftMargin: Style.space(7)
            anchors.right: parent.right
            anchors.rightMargin: Style.space(6)
            anchors.verticalCenter: parent.verticalCenter

            Text {
              width: parent.width
              text: row.modelData.name
              textFormat: Text.PlainText
              elide: Text.ElideRight
              font.family: view.panel.fontFamily
              font.pixelSize: Math.round(Style.font.body * view.panel.textScale)
              color: view.panel.foreground
              Accessible.ignored: true
            }
            Text {
              id: detail
              width: parent.width
              text: view.detailOf(row.modelData, view.results)
              textFormat: Text.PlainText
              wrapMode: Text.Wrap
              maximumLineCount: 2
              elide: Text.ElideRight
              font.family: view.panel.fontFamily
              font.pixelSize: Math.round(Style.font.caption * view.panel.textScale)
              color: view.isBad(row.modelData, view.results) ? view.panel.urgent : Qt.alpha(view.panel.foreground, .82)
              Accessible.ignored: true
            }
          }
        }
      }
    }

    Text {
      id: statusLine
      width: parent.width
      visible: text !== ""
      text: view.statusText
      textFormat: Text.PlainText
      wrapMode: Text.Wrap
      font.family: view.panel.fontFamily
      font.pixelSize: Math.round(Style.font.caption * view.panel.textScale)
      color: Qt.alpha(view.panel.foreground, .82)
      Accessible.role: Accessible.StaticText
      Accessible.name: text
    }

    Text {
      id: hint
      width: parent.width
      // A line breaks between two keys, not between a key and what it does.
      text: ["Enter add or test", "t test", "e edit its herdr config", "n type a name", "x remove", "r refresh", "Esc back"]
        .map(function (s) { return s.replace(/ /g, "\u00a0") }).join(" · ")
      textFormat: Text.PlainText
      wrapMode: Text.Wrap
      font.family: view.panel.fontFamily
      font.pixelSize: Math.round(Style.font.caption * view.panel.textScale)
      color: Qt.alpha(view.panel.foreground, .78)
      Accessible.role: Accessible.StaticText
      Accessible.name: text
    }
  }

  ConfirmOverlay {
    id: question
    opened: view.confirmName !== ""
    message: "Remove " + view.confirmName + " from your hosts? Nothing changes on that machine."
    confirmText: "Remove"
    foreground: view.panel.foreground
    fontFamily: view.panel.fontFamily
    textScale: view.panel.textScale
    onCanceled: view.endConfirm()
    onConfirmed: {
      var name = view.confirmName
      view.endConfirm()
      view.save("hosts-remove", name)
    }
  }
}
