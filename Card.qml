import QtQuick
import QtQuick.Controls
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Everything inside the card: the herd, the keys that walk it, and the one
// question that has to be asked before a server is killed.
//
// It lives in its own file because there are two places to put it. The bar
// button opens it as a dropdown, and the pin opens it as a window that stays
// on screen while you work. Those are two surfaces around one card, and the
// moment that card is written twice the two start to differ: a fix lands in
// one of them, a colour is changed in the other, and the pinned panel becomes
// a worse copy of the dropdown rather than the same thing in another place.
//
// So this file knows nothing about where it is. It is handed the widget that
// owns the data and a height it may grow to, and everything else follows.
PanelKeyCatcher {
  id: card

  // The widget that owns the data, the colours and every action. Everything
  // in here reads through it rather than keeping a copy, so the two cards
  // never drift apart.
  property var panel: null

  // How tall the content may grow, handed in by whichever surface is holding
  // this card: a dropdown has the screen minus the bar, a pinned window has
  // the screen minus its own margins. The chrome around the list is worked
  // out here, because that is a fact about this card and not about the
  // surface it happens to be sitting in.
  property real maxHeight: Style.space(400)

  // Everything in the column that is not the list, measured rather than
  // guessed at. A constant was close enough while the only card was a dropdown
  // that grew to fit its content, because being twenty pixels out just meant
  // twenty pixels of headroom nobody saw. On a card whose height you set
  // yourself those twenty pixels are a band of empty card under the last row,
  // and they are the difference between a panel that fits its box and one that
  // does not.
  //
  // None of these depend on the list, so there is no loop: the header and the
  // rule are always there, the warning and the empty line only sometimes, and
  // a Column puts a gap under each of them.
  readonly property real chrome: {
    return card.baseChrome + (footer.visible ? footer.height + content.spacing : 0)
  }

  readonly property real baseChrome: {
    var count = 2
    var height = headerRow.height + rule.height
    if (filterBox.visible) { count += 1; height += filterBox.height }
    if (hostBox.visible) { count += 1; height += hostBox.height }
    if (staleBox.visible) { count += 1; height += staleBox.height }
    if (configBox.visible) { count += 1; height += configBox.height }
    if (emptyBox.visible) { count += 1; height += emptyBox.height }
    return height + content.spacing * count
  }

  // On a short card the gaps and the footer give way first, then the list.
  readonly property real listCap: Math.max(Style.space(16), card.maxHeight - card.chrome)

  // One width for every status mark, so the titles keep one left edge.
  readonly property int markWidth: Math.round(Style.space(14) * card.panel.textScale)

  // What the host measures its card against.
  readonly property real bodyHeight: content.implicitHeight

  // How deep the drag handle reaches. The header is the strip that moves a
  // pinned card, and only the host knows where the card's own padding puts it,
  // so it asks.
  readonly property real headerHeight: headerRow.height

  // The cursor scrolls the list it is actually walking, which is whichever of
  // the two cards is on screen. The widget picks; this is how it reaches in.
  function showRow(si, ai) {
    if (ai === undefined || ai < 0 || !list.itemAtIndex(si))
      list.positionViewAtIndex(si, ListView.Contain)
    if (ai === undefined || ai < 0) return
    Qt.callLater(function() {
      var item = list.itemAtIndex(si)
      var agent = item ? item.agentRepeater.itemAt(ai) : null
      if (!agent) return
      // A delegate made just now may not be laid out yet: lay it out first.
      for (var p = agent.parent; p && p !== list.contentItem; p = p.parent)
        if (typeof p.forceLayout === "function") p.forceLayout()
      var top = agent.mapToItem(list.contentItem, 0, 0).y
      var bottom = top + agent.height
      // Too tall for the list: a peek's newest lines matter more than its title.
      if (panel.explainPeek) top = Math.max(top, bottom - list.height)
      list.contentY = card.scrollTarget(list.contentY, list.height, top, bottom,
                                        list.originY, list.contentHeight)
    })
  }

  // Where contentY has to go so [top, bottom] is in view: nearest edge, the
  // top of a row taller than the view, and never past either end.
  function scrollTarget(contentY, height, top, bottom, originY, contentHeight) {
    var y = contentY
    if (top < y) y = top
    else if (bottom > y + height) y = bottom - height
    if (bottom - top > height) y = top
    return Math.max(originY, Math.min(y, originY + contentHeight - height))
  }

  // A row that slides under a resting pointer must not select itself: `i` acts
  // on the selected row without asking. Only a moving pointer selects.
  // Measured in the window, because the menu's card moves when its list changes.
  PointerMoveGate { id: pointerGate; referenceItem: card.Window.contentItem }

  // Whether keys land in here: the list's own, or the filter line's.
  readonly property bool hasKeys: activeFocus || filterField.activeFocus

  // The filter line. Its text is the model's, so both cards of the bar show it.
  property bool filterOpen: false

  function openFilter() {
    filterOpen = true
    filterField.forceActiveFocus()
  }

  // Back to the list; what was typed stays on.
  function leaveFilter() {
    if (panel.filterText.trim() === "") panel.setFilter("")
    filterOpen = false
    card.forceActiveFocus()
  }

  function clearFilter() {
    panel.setFilter("")
    leaveFilter()
  }

  Connections {
    target: card.panel
    function onFilterTextChanged() {
      if (filterField.text !== card.panel.filterText) filterField.text = card.panel.filterText
    }
    function onOpenedChanged() {
      pointerGate.reset()
      if (card.panel.opened) return
      card.filterOpen = false
      // Not forceActiveFocus: only which item gets the keys next time.
      card.focus = true
    }
  }

  function beginConfirm() {
    filterOpen = false
    destroyConfirm.dialog.selectedIndex = 0
    Qt.callLater(function() { destroyConfirm.forceActiveFocus() })
  }

  // The sheet is a picker that wants the keyboard, so the surface goes first.
  function openKeys() {
    // Start the sheet before closing: closing can unload this card, and
    // nothing after that line would run. A pinned card stays where it is.
    Quickshell.execDetached([Qt.resolvedUrl("bin/herdr-menu-keys").toString().replace(/^file:\/\//, "")])
    if (!panel.pinned) panel.close()
  }

  // Shift is allowed (it is how + is typed); Alt and Meta belong to the compositor.
  function handleTextKey(t, modifiers) {
    if (modifiers & (Qt.AltModifier | Qt.MetaModifier)) return
    var session = panel.sessionAt(panel.cursor)
    if (t === "+" || t === "=") panel.textBigger()
    else if (t === "-") panel.textSmaller()
    else if (t === "0") panel.textReset()
    else if (t === "?") card.openKeys()
    else if (t === "/") card.openFilter()
    else if (t === "o" && session) {
      // The agent itself on an app row: its space is not a thing to open.
      if (session.kind === "app") panel.focusAgent(session, panel.agentAt(panel.cursor))
      else panel.openSession(session)
    }
    else if (t === "K") card.deleteRequested()
    else if (t === "p" && panel.pinnable !== false) panel.togglePin(true)
    else if (t === "r") panel.refresh()
    else if (t === "n") panel.requestNew()
    else if (t === "a") panel.requestPrompt()
    else if (t === "i") panel.requestInterrupt()
    else if (t === "w") panel.requestExplain()
    else if (t === "v") panel.requestPeek()
    else if (t === "m") panel.hostsRequested()
    else if (t === ",") panel.settingsRequested()
  }

  // How far a peek is scrolled back from its newest line. Kept here, because the
  // agent rows are made anew on every poll.
  property real peekBack: 0
  Connections {
    target: card.panel
    function onExplainKeyChanged() { card.peekBack = 0 }
    function onExplainPendingChanged() { if (!card.panel.explainPending) card.peekBack = 0 }
  }

  function peekView() {
    var row = panel.explainPeek ? panel.rowAt(panel.cursor) : null
    var item = row ? list.itemAtIndex(row.sessionIndex) : null
    var agent = item ? item.agentRepeater.itemAt(row.agentIndex) : null
    return agent ? agent.peek : null
  }

  // Towards older lines when positive. False at an end, where nothing moves.
  function scrollPeek(distance) {
    var view = peekView()
    if (!view) return false
    var to = Math.max(0, Math.min(view.overflow, Math.min(peekBack, view.overflow) + distance))
    if (to === peekBack) return false
    peekBack = to
    return true
  }
  function pagePeek(direction) {
    var view = peekView()
    if (view) scrollPeek(direction * Math.max(view.line, view.shown - view.line))
  }

  function closePeek() {
    if (!panel.explainPeek) return false
    panel.hideExplain()
    return true
  }

  // The key catcher does not pass these on.
  Shortcut {
    enabled: card.hasKeys && card.panel.explainPeek && !card.panel.confirmOpen
    context: Qt.WindowShortcut
    sequences: ["PgUp"]
    onActivated: card.pagePeek(1)
  }
  Shortcut {
    enabled: card.hasKeys && card.panel.explainPeek && !card.panel.confirmOpen
    context: Qt.WindowShortcut
    sequences: ["PgDown"]
    onActivated: card.pagePeek(-1)
  }

  // Focus goes back to the card by hand on the way out. The key catcher gave
  // it up when the dialog took over, and nothing hands it back on its own.
  function endConfirm() {
    Qt.callLater(function() { card.forceActiveFocus() })
  }

  anchors.fill: parent
  // While the dialog is up the panel's own keys are off, so Escape closes
  // the question rather than the whole panel, and Enter answers it rather
  // than opening whatever the cursor was on.
  blocked: panel.confirmOpen || filterField.activeFocus
  onCloseRequested: {
    if (card.closePeek()) return
    if (panel.filterText !== "") card.clearFilter()
    else panel.close()
  }
  onMoveRequested: function(dx, dy) { if (dy !== 0) panel.moveCursor(dy) }
  onTabRequested: function (direction) { panel.jumpCursor(direction) }
  // Only activateRequested, never returnRequested as well: Enter fires
  // both, and a handler on each runs the action twice.
  onActivateRequested: panel.activateCursor()
  // PanelKeyCatcher takes `x` for itself and turns it into this signal, and
  // takes `k` as vim's "up"; K arrives through textKey and does the same.
  onDeleteRequested: {
    // One key for whatever the row allows: kill a running server, delete a
    // stopped session, end an app agent (askKill routes app rows to the agent).
    var session = panel.sessionAt(panel.cursor)
    if (!session) return
    if (session.kind === "app" || session.running) panel.askKill(session)
    else panel.askDelete(session)
  }
  onTextKey: function(t, modifiers) { card.handleTextKey(t, modifiers) }

  // The size chords work on the bar surfaces; the menu owns its own.
  Shortcut {
    enabled: panel.pinnable !== false
    context: Qt.WindowShortcut
    sequences: ["Ctrl+=", "Ctrl++"]
    onActivated: panel.textBigger()
  }
  Shortcut {
    enabled: panel.pinnable !== false
    context: Qt.WindowShortcut
    sequence: "Ctrl+-"
    onActivated: panel.textSmaller()
  }
  Shortcut {
    enabled: panel.pinnable !== false
    context: Qt.WindowShortcut
    sequence: "Ctrl+0"
    onActivated: panel.textReset()
  }

  Column {
    id: content
    anchors.fill: parent
    spacing: Style.space(card.maxHeight < Style.space(110) ? 2 : 6)

    // ------------------------------------------------------- header
    //
    // Also the handle. A pinned card is dragged by whatever in it does not
    // take a click of its own, and this row is the widest such stretch, so it
    // is what a hand reaches for. Nothing says so in words: the cursor turns
    // into a hand over it, which is the promise every other draggable thing
    // on the desktop makes.

    Item {
      id: headerRow
      width: parent.width
      height: Math.max(title.implicitHeight, pinButton.implicitHeight)

      // Six dots, drawn rather than looked up in a font, because this one has
      // to be exactly right at three pixels and a glyph at that size is
      // whatever the family felt like. Two rows wider than tall, which is the
      // mark every draggable strip on every desktop carries, and it appears
      // only on the card that can actually be moved: an affordance on a thing
      // that does not do it is worse than none.
      Row {
        id: grip
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        visible: panel.pinned
        spacing: Math.max(2, Style.space(3))

        Repeater {
          model: 3

          Column {
            spacing: Math.max(2, Style.space(3))

            Repeater {
              model: 2

              Rectangle {
                width: Math.max(2, Style.space(3))
                height: width
                radius: width / 2
                color: Qt.alpha(panel.foreground, .62)
              }
            }
          }
        }
      }

      PanelSectionHeader {
        id: title
        anchors.left: grip.visible ? grip.right : parent.left
        anchors.leftMargin: grip.visible ? Style.space(8) : 0
        anchors.right: pinButton.left
        anchors.rightMargin: Style.space(6)
        anchors.verticalCenter: parent.verticalCenter
        text: panel.titleText()
        textFormat: Text.PlainText
        elide: Text.ElideRight
        foreground: panel.foreground
        fontFamily: panel.fontFamily
        fontSize: Math.round(Style.font.caption * card.panel.textScale)
      }

      // Pinning is this card coming loose from the bar: the same card, in the
      // same spot, that stays there while you work. So the button sits in the
      // header of both and does not move, and the accent is the whole of what
      // says which of the two you are looking at.
      PanelActionButton {
        id: pinButton
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        // A summoned menu is the opposite of a panel left lying about, so the
        // surface says whether pinning means anything here.
        visible: card.panel.pinnable !== false
        width: visible ? implicitWidth : 0
        Accessible.name: panel.pinned ? "Unpin" : "Pin"
        iconText: panel.iconPin
        tooltipText: panel.pinned
          ? "Put it back in the bar (p)"
          : "Keep this panel on screen (p)"
        foreground: panel.pinned ? panel.accent : Qt.alpha(panel.foreground, .88)
        hoverColor: panel.accent
        fontFamily: panel.fontFamily
        fontSize: Math.round(Style.font.iconSmall * card.panel.textScale)
        onClicked: panel.togglePin(false)
      }
    }

    PanelSeparator { id: rule; width: parent.width }

    Item {
      id: filterBox
      width: parent.width
      height: filterField.implicitHeight + Style.space(2)
      visible: card.filterOpen || panel.filterText !== ""

      Text {
        id: filterSlash
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        text: "/"
        textFormat: Text.PlainText
        font.family: panel.fontFamily
        font.pixelSize: filterField.font.pixelSize
        color: panel.accent
        Accessible.ignored: true
      }

      TextInput {
        id: filterField
        anchors.left: filterSlash.right
        anchors.leftMargin: Style.space(6)
        anchors.right: filterCount.left
        anchors.rightMargin: Style.space(6)
        anchors.verticalCenter: parent.verticalCenter
        clip: true
        maximumLength: 100
        selectByMouse: true
        font.family: panel.fontFamily
        font.pixelSize: Math.round(Style.font.caption * card.panel.textScale)
        color: panel.foreground
        Accessible.name: "Filter"
        Component.onCompleted: text = card.panel.filterText
        onTextEdited: panel.setFilter(text)
        // A click in the line opens it as well.
        onActiveFocusChanged: if (activeFocus) card.filterOpen = true

        // The card's own keys are off while this has the focus, so every one
        // that should not be text is named here.
        Keys.onPressed: function (event) {
          event.accepted = true
          if (event.modifiers & (Qt.AltModifier | Qt.MetaModifier)) return
          if (event.key === Qt.Key_Escape) { if (!card.closePeek()) card.clearFilter() }
          else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) card.leaveFilter()
          else if (event.key === Qt.Key_Down) panel.moveCursor(1)
          else if (event.key === Qt.Key_Up) panel.moveCursor(-1)
          else if (event.key === Qt.Key_Backtab || event.key === Qt.Key_Tab)
            panel.jumpCursor(event.key === Qt.Key_Backtab || (event.modifiers & Qt.ShiftModifier) ? -1 : 1)
          else event.accepted = false
        }
      }

      // Short when the long one would leave no room to type.
      Text {
        id: filterCount
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        text: longCount.advanceWidth > parent.width * 0.6 ? panel.filterNote(true) : panel.filterNote()
        textFormat: Text.PlainText
        font: filterField.font
        color: Qt.alpha(panel.foreground, .82)
        Accessible.role: Accessible.StaticText
        Accessible.name: panel.filterNote()
        TextMetrics { id: longCount; font: filterField.font; text: panel.filterNote() }
      }
    }

    // How each host answered, in the menu; the bar panel has no lines here.
    Column {
      id: hostBox
      readonly property var lines: panel.hostLines()
      width: parent.width
      visible: lines.length > 0
      spacing: Style.space(1)
      // In words and all of them: the lines have marks, and stop at three failures.
      Accessible.role: Accessible.StaticText
      Accessible.name: panel.hostsSpoken()

      Repeater {
        model: hostBox.lines

        Text {
          required property var modelData
          width: hostBox.width
          text: modelData.text
          textFormat: Text.PlainText
          wrapMode: modelData.bad ? Text.NoWrap : Text.Wrap
          maximumLineCount: modelData.bad ? 1 : 2
          elide: Text.ElideRight
          font.family: panel.fontFamily
          font.pixelSize: Math.round(Style.font.caption * card.panel.textScale)
          color: modelData.bad ? panel.urgent : Qt.alpha(panel.foreground, .82)
          Accessible.ignored: true
        }
      }
    }

    Item {
      id: staleBox
      width: parent.width
      height: staleBox.visible ? staleWarning.implicitHeight + Style.space(6) : 0
      visible: panel.errorLine() !== ""

      Text {
        id: staleWarning
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        text: panel.errorLine()
        Accessible.role: Accessible.AlertMessage
        Accessible.name: text
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        maximumLineCount: 3
        elide: Text.ElideRight
        font.family: panel.fontFamily
        font.pixelSize: Math.round(Style.font.caption * card.panel.textScale)
        color: panel.urgent
      }
    }

    // Its own line, so another error never hides a broken app config file.
    Item {
      id: configBox
      width: parent.width
      height: configBox.visible ? configWarning.implicitHeight + Style.space(6) : 0
      visible: panel.appConfigLine() !== ""

      Text {
        id: configWarning
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        text: panel.appConfigLine()
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        maximumLineCount: 3
        elide: Text.ElideRight
        font.family: panel.fontFamily
        font.pixelSize: Math.round(Style.font.caption * card.panel.textScale)
        color: panel.urgent
        Accessible.role: Accessible.StaticText
        Accessible.name: text
      }
    }

    // --------------------------------------------------------- list

    ListView {
      id: list
      width: parent.width
      visible: panel.sessions.length > 0
      clip: true
      // A plain array would reset the list on every poll: scroll position, hover
      // and all. This one follows each row by its id and only changes the data.
      model: ScriptModel {
        values: panel.sessions
        objectProp: "rowId"
      }
      spacing: Style.space(1)
      boundsBehavior: Flickable.StopAtBounds
      flickableDirection: Flickable.VerticalFlick
      // From `wanted`, not contentHeight: the rows get narrower with it.
      interactive: wanted > height
      ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

      // Grows with what it holds and stops at whatever the card has left
      // once the header and the footer have had their share.
      // A step behind contentHeight: rows come and go one by one, and a direct
      // binding would run into itself and stop at the wrong height.
      property real wanted: 0
      function fit() { wanted = contentHeight }
      onContentHeightChanged: Qt.callLater(fit)
      height: Math.min(wanted, card.listCap)

      delegate: Rectangle {
        id: row
        required property var modelData
        required property int index

        Accessible.role: Accessible.ListItem
        // sessionLabel already names the host, when there is one.
        Accessible.name: panel.sessionLabel(modelData) + ", " + panel.countLabel(modelData)
                         + (panel.noteLabel(modelData) ? ", " + panel.noteLabel(modelData) : "")
        Accessible.focused: panel.cursorOnSession(row.index) && !panel.agentAt(panel.cursor)
        readonly property alias agentRepeater: agentRepeater

        // The session is lit whenever the cursor is anywhere inside it, so
        // the action buttons on the right stay reachable while you walk
        // the agents underneath.
        readonly property bool active: panel.cursorOnSession(row.index)

        width: list.width - (list.interactive ? Style.space(10) : 0)
        height: rowContent.implicitHeight + Style.space(10)
        radius: Style.cornerRadius
        opacity: (panel.pendingKey === panel.sessionKey(modelData)
                  || panel.killPendingKey === panel.sessionKey(modelData)) ? 0.4 : 1
        color: active
          ? Qt.rgba(panel.foreground.r, panel.foreground.g, panel.foreground.b, 0.08)
          : "transparent"

        Behavior on color { ColorAnimation { duration: HerdrStore.still ? 0 : 80 } }

        MouseArea {
          id: rowMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onPositionChanged: function (mouse) { if (pointerGate.moved(this, mouse)) panel.cursorToSession(row.index) }
          onClicked: panel.openSession(row.modelData)
        }

        Row {
          id: rowContent
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          anchors.leftMargin: Style.space(6)
          anchors.rightMargin: Style.space(6)
          spacing: Style.space(7)

          // The mark is the session's own state at a glance, by shape and by
          // colour: that of its loudest agent, or a dash when the server is down.
          Item {
            width: card.markWidth
            height: sessionTitle.height
            anchors.top: parent.top

            Text {
              anchors.centerIn: parent
              text: panel.sessionMark(row.modelData)
              Accessible.ignored: true
              textFormat: Text.PlainText
              font.family: panel.fontFamily
              font.pixelSize: Math.round(Style.font.caption * card.panel.textScale)
              color: panel.statusColor(row.modelData)
            }
          }

          Column {
            id: agentColumn
            width: parent.width - card.markWidth - rowContent.spacing - actions.width - rowContent.spacing
            spacing: Style.space(2)

            Item {
              id: sessionTitle
              width: parent.width
              height: name.implicitHeight

              Text {
                id: name
                anchors.left: parent.left
                anchors.right: counts.left
                anchors.rightMargin: Style.space(6)
                anchors.verticalCenter: parent.verticalCenter
                text: panel.sessionLabel(row.modelData)
                textFormat: Text.PlainText
                elide: Text.ElideRight
                font.family: panel.fontFamily
                font.pixelSize: Math.round(Style.font.body * card.panel.textScale)
                // The window a session is showing is the one you would
                // switch to; a session without one still has to be opened.
                font.bold: row.modelData.windowAddress !== ""
                color: row.modelData.running
                  ? panel.foreground
                  : Qt.alpha(panel.foreground, .85)
              }

              Row {
                id: counts
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(5)

                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  visible: panel.noteLabel(row.modelData) !== ""
                  text: panel.noteLabel(row.modelData)
                  textFormat: Text.PlainText
                  font.family: panel.fontFamily
                  font.pixelSize: Math.round(Style.font.caption * card.panel.textScale)
                  color: panel.noteColor(row.modelData)
                }

                // Only when there is nothing louder to say. "2 done" and
                // "3 agents" side by side costs half the width of a narrow
                // card, and the second half of that is the half you already
                // know: the agents are listed underneath, one line each. So
                // the count steps aside for the state, and the name it was
                // pushing out of view gets the room back.
                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  visible: panel.noteLabel(row.modelData) === ""
                    && panel.countLabel(row.modelData) !== ""
                  text: panel.countLabel(row.modelData)
                  textFormat: Text.PlainText
                  font.family: panel.fontFamily
                  font.pixelSize: Math.round(Style.font.caption * card.panel.textScale)
                  color: Qt.alpha(panel.foreground, .82)
                }
              }
            }

            Text {
              width: parent.width
              visible: text !== ""
              text: panel.subtitleFor(row.modelData)
              textFormat: Text.PlainText
              elide: Text.ElideRight
              font.family: panel.fontFamily
              font.pixelSize: Math.round(Style.font.caption * card.panel.textScale)
              color: Qt.alpha(panel.foreground, .78)
            }

            // What each agent in there is actually doing. The title is
            // whatever the agent wrote to the terminal, so it is external
            // text: plain, elided, and never markup.
            Repeater {
              id: agentRepeater
              model: panel.agentsOf(row.modelData)

              // A row rather than a Row: the note is right-aligned so the
              // titles keep one left edge down the whole panel, and the
              // title elides into whatever is left between the two.
              //
              // Each line is its own click target, so the panel is a way
              // into a particular piece of work rather than into a
              // session. A little taller than the text it holds, because
              // three lines of caption text stacked tight is not
              // something you can reliably hit.
              Item {
                id: agentRow
                required property var modelData
                required property int index

                Accessible.role: Accessible.ListItem
                Accessible.focused: panel.cursorOnAgent(row.index, agentRow.index)
                Accessible.name: panel.cleanTitle(agentRow.modelData.title)
                                 + (panel.agentPlace(agentRow.modelData)
                                    ? ", " + panel.agentPlace(agentRow.modelData) : "")
                                 + ", " + panel.agentNote(agentRow.modelData.status, agentRow.modelData.kind)
                width: agentColumn.width

                // The slack around the text, on both sides of it. It used to
                // be added to the height and left there, which put all of it
                // under the last line: invisible while the only thing drawn
                // behind a row was a hover tint you saw for half a second, and
                // plainly wrong the moment a row that wants something carries
                // a block of colour all day.
                readonly property real pad: Style.space(3)

                // The title lines alone; the explanation, when shown, hangs below.
                readonly property real baseHeight: (agentWorkspace.visible
                         ? agentWorkspace.implicitHeight + agentTitle.implicitHeight + Style.space(1)
                         : agentTitle.implicitHeight) + pad * 2
                readonly property bool explained: panel.explainKey !== ""
                  && panel.agentKey(row.modelData, modelData.pane) === panel.explainKey
                readonly property bool peeking: explained && panel.explainPeek
                readonly property alias peek: peekBlock
                height: baseHeight + (explained ? (peeking ? peekBlock.height : explainBlock.implicitHeight) + Style.space(2) : 0)
                Accessible.description: !explained ? "" : peeking ? panel.peekNote + "\n" + panel.explainText : panel.explainText

                // Three greys down the row, and that is the whole trick:
                // the workspace is the name of the place and sits at the
                // top, the terminal title is what happens to be running
                // there and sits under it a shade back, and the state sits
                // out right in its own colour. Give any two of them the
                // same weight and the panel turns into a wall of text.
                readonly property bool lit: panel.cursorOnAgent(row.index, agentRow.index)
                readonly property bool wants: panel.agentWants(modelData.status)

                // An agent that wants something colours its whole line and not
                // only its dot and the word at the end. A dot is something you
                // have to be looking at; a wash of colour across a row is
                // something you catch out of the corner of your eye, and a
                // panel that sits on the desktop all day is read out of the
                // corner of your eye or it is not read at all.
                //
                // Red for a question, green for work that has finished, and
                // nothing whatever for the rest. Tint the busy ones too and the
                // panel is a stripe of colours again, which is the state it was
                // in before any of this meant anything.
                readonly property color tint: agentRow.wants
                  ? panel.agentColor(modelData.status) : panel.foreground
                readonly property real tintAlpha: agentRow.wants
                  ? (agentRow.lit ? 0.30 : 0.18)
                  : (agentRow.lit ? 0.13 : 0)

                // Bleeds past the text on both sides so the highlight
                // reads as a row of the list rather than a box drawn
                // around a sentence.
                Rectangle {
                  anchors.top: parent.top
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.leftMargin: -Style.space(4)
                  anchors.rightMargin: -Style.space(4)
                  height: agentRow.baseHeight
                  radius: Style.cornerRadius
                  color: agentRow.tintAlpha > 0
                    ? Qt.rgba(agentRow.tint.r, agentRow.tint.g,
                              agentRow.tint.b, agentRow.tintAlpha)
                    : "transparent"

                  Behavior on color { ColorAnimation { duration: HerdrStore.still ? 0 : 80 } }
                }

                // The dot of the agent that spoke last pulses. Opacity
                // only, never size or colour: a dot that grows drags the
                // line it sits on, and the colour is already carrying the
                // state. It fades rather than flicks, because a hard
                // on-off in the corner of your eye reads as a fault.
                //
                // The animation is bound to `running`, so it stops the
                // moment that agent is answered instead of being left
                // spinning behind a dot nobody is looking at.
                Text {
                  id: agentDot
                  anchors.left: parent.left
                  // Sits on the first line rather than between the two, so
                  // a two-line agent still reads as one entry starting at
                  // the top instead of a bracket around a paragraph.
                  anchors.top: parent.top
                  anchors.topMargin: agentRow.pad
                  width: card.markWidth
                  horizontalAlignment: Text.AlignHCenter
                  text: panel.statusMark(agentRow.modelData.status)
                  Accessible.ignored: true
                  textFormat: Text.PlainText
                  font.family: panel.fontFamily
                  font.pixelSize: Math.round(Style.font.caption * card.panel.textScale)
                  color: panel.agentColor(agentRow.modelData.status)

                  SequentialAnimation on opacity {
                    running: panel.blinking(row.modelData, agentRow.modelData)
                    loops: Animation.Infinite
                    alwaysRunToEnd: true
                    NumberAnimation { to: 0.25; duration: 600; easing.type: Easing.InOutQuad }
                    NumberAnimation { to: 1.0; duration: 600; easing.type: Easing.InOutQuad }
                    onStopped: agentDot.opacity = 1
                  }
                }

                // An agent that wants something is written at full
                // strength; the rest stay dimmed, so the line worth
                // reading is the one that stands out of the column.
                // Where inside the server this agent sits: its workspace,
                // then its tab. Herdr names both and the names are how you
                // think about the work, but until now the workspace only
                // appeared merged into the session subtitle and the tab
                // not at all, neither of which said which agent was where.
                //
                // Dimmed and capped at a share of the row, because it is
                // the address and the title is the thing: a long workspace
                // or tab name must never be what pushes the title out.
                Text {
                  id: agentWorkspace
                  anchors.left: agentDot.right
                  anchors.leftMargin: Style.space(5)
                  anchors.right: agentNote.visible ? agentNote.left : parent.right
                  anchors.rightMargin: agentNote.visible ? Style.space(6) : 0
                  anchors.top: parent.top
                  anchors.topMargin: agentRow.pad
                  visible: text !== ""
                  text: panel.agentPlace(agentRow.modelData)
                  textFormat: Text.PlainText
                  elide: Text.ElideRight
                  font.family: panel.fontFamily
                  font.pixelSize: Math.round(Style.font.caption * card.panel.textScale)
                  color: agentRow.wants || agentRow.lit
                    ? panel.foreground
                    : Qt.alpha(panel.foreground, .94)
                }

                Text {
                  id: agentTitle
                  anchors.left: agentDot.right
                  anchors.leftMargin: Style.space(5)
                  anchors.right: agentWorkspace.visible
                    ? parent.right
                    : (agentNote.visible ? agentNote.left : parent.right)
                  anchors.rightMargin: agentWorkspace.visible
                    ? 0 : (agentNote.visible ? Style.space(6) : 0)
                  anchors.top: agentWorkspace.visible ? agentWorkspace.bottom : parent.top
                  anchors.topMargin: agentWorkspace.visible ? Style.space(1) : agentRow.pad
                  text: panel.cleanTitle(agentRow.modelData.title)
                  textFormat: Text.PlainText
                  elide: Text.ElideRight
                  font.family: panel.fontFamily
                  font.pixelSize: Math.round(Style.font.caption * card.panel.textScale)
                  // Always a step behind the workspace above it, lit or
                  // not: what the agent called itself is the detail, the
                  // place is the heading.
                  color: agentRow.wants || agentRow.lit
                    ? Qt.alpha(panel.foreground, .88)
                    : Qt.alpha(panel.foreground, .68)
                }

                Text {
                  id: agentNote
                  anchors.right: parent.right
                  anchors.top: parent.top
                  anchors.topMargin: agentRow.pad
                  visible: panel.agentNote(agentRow.modelData.status, agentRow.modelData.kind) !== ""
                  text: panel.agentNote(agentRow.modelData.status, agentRow.modelData.kind)
                  textFormat: Text.PlainText
                  font.family: panel.fontFamily
                  font.pixelSize: Math.round(Style.font.caption * card.panel.textScale)
                  // Only the two that are news carry weight. Bold on every
                  // line would put the column back where it started.
                  font.bold: panel.agentWants(agentRow.modelData.status)
                  color: panel.agentColor(agentRow.modelData.status)
                }

                // Last child, so it is above the labels rather than
                // under them. It takes the click instead of the row
                // behind it, and keeps that row's cursor state honest -
                // hovering a child steals hover from the parent, which
                // would otherwise drop the row highlight the moment you
                // reached for an agent inside it.
                // Why herdr thinks the agent is in its state (`w`). Screen text
                // from the agent's terminal: plain text, never markup, and
                // not clipped - the script already cut it to 8 lines.
                Text {
                  id: explainBlock
                  anchors.left: agentTitle.left
                  anchors.right: parent.right
                  anchors.top: parent.top
                  anchors.topMargin: agentRow.baseHeight
                  visible: agentRow.explained && !agentRow.peeking
                  text: visible ? panel.explainText : ""
                  textFormat: Text.PlainText
                  wrapMode: Text.Wrap
                  font.family: "monospace"
                  font.pixelSize: Math.round(Style.font.caption * card.panel.textScale)
                  color: Qt.alpha(panel.foreground, .68)
                }

                // The end of the agent's screen (`v`): when it was read, then as
                // much of it as the list can show, newest lines first in view.
                Item {
                  id: peekBlock
                  // Never under two lines. The note gives way first.
                  readonly property real line: peekText.contentHeight / Math.max(1, peekText.lineCount)
                  readonly property real room: card.listCap - agentRow.baseHeight - Style.space(2)
                  readonly property real least: Math.min(peekText.implicitHeight, line * 2)
                  readonly property bool noted: room - peekLine.implicitHeight >= least
                  readonly property real shown: Math.max(least,
                    Math.min(peekText.implicitHeight, Math.floor((room - (noted ? peekLine.implicitHeight : 0)) / line) * line))
                  readonly property real overflow: Math.max(0, peekText.implicitHeight - shown)

                  // The whole row's width: it is below the buttons, and a
                  // terminal's lines are long.
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.rightMargin: -(actions.width + rowContent.spacing)
                  anchors.top: parent.top
                  anchors.topMargin: agentRow.baseHeight
                  visible: agentRow.peeking
                  height: shown + (noted ? peekLine.implicitHeight : 0)
                  Text {
                    id: peekLine
                    width: parent.width
                    visible: peekBlock.noted
                    text: agentRow.peeking ? panel.peekNote : ""
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    font.family: panel.fontFamily
                    font.pixelSize: peekText.font.pixelSize
                    color: Qt.alpha(panel.foreground, .68)
                  }

                  Item {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: peekBlock.shown
                    clip: true
                    Text {
                      id: peekText
                      width: parent.width - peekBar.width - Style.space(3)
                      y: Math.min(card.peekBack, peekBlock.overflow) - peekBlock.overflow
                      text: agentRow.peeking ? panel.explainText : ""
                      textFormat: Text.PlainText
                      wrapMode: Text.Wrap
                      font.family: "monospace"
                      font.pixelSize: Math.round(Style.font.caption * card.panel.textScale)
                      color: Qt.alpha(panel.foreground, .82)
                    }
                    // Where in the text this is.
                    Rectangle {
                      id: peekBar
                      anchors.right: parent.right
                      visible: peekBlock.overflow > 0
                      width: Style.space(2)
                      radius: width / 2
                      height: Math.max(Style.space(6), parent.height * peekBlock.shown / Math.max(1, peekText.implicitHeight))
                      y: (parent.height - height) * -peekText.y / Math.max(1, peekBlock.overflow)
                      color: Qt.alpha(panel.foreground, .62)
                    }
                  }
                }

                // Over the explanation, so neither the session's click (open)
                // nor its hover (first agent, which would hide this) reaches
                // through. Hovering it keeps the cursor on this agent.
                MouseArea {
                  id: explainMouse
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.rightMargin: agentRow.peeking ? peekBlock.anchors.rightMargin : 0
                  anchors.bottom: parent.bottom
                  anchors.top: parent.top
                  anchors.topMargin: agentRow.baseHeight
                  visible: agentRow.explained
                  hoverEnabled: true
                  onPositionChanged: function (mouse) { if (pointerGate.moved(this, mouse)) panel.cursorToAgent(row.index, agentRow.index) }
                  onClicked: {}
                  // At either end the wheel goes on to the list.
                  onWheel: function (wheel) { wheel.accepted = agentRow.peeking && card.scrollPeek(wheel.angleDelta.y / 120 * 3 * peekBlock.line) }
                }

                MouseArea {
                  id: agentMouse
                  anchors.top: parent.top
                  anchors.left: parent.left
                  anchors.right: parent.right
                  height: agentRow.baseHeight
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onPositionChanged: function (mouse) { if (pointerGate.moved(this, mouse)) panel.cursorToAgent(row.index, agentRow.index) }
                  onClicked: panel.focusAgent(row.modelData, agentRow.modelData)
                }
              }
            }

          }

          // The buttons keep their slot on every row, so the names stay
          // in one column. Faint until the row is under the cursor: a
          // control where you are looking, and almost nothing where you
          // are not.
          Row {
            id: actions
            anchors.top: parent.top
            spacing: Style.space(2)
            opacity: row.active ? 1 : 0.25
            // The buttons stay faint until the row is under the cursor,
            // and `active` already covers that for both mouse and keys.

            Behavior on opacity { NumberAnimation { duration: HerdrStore.still ? 0 : 80 } }

            PanelActionButton {
              Accessible.name: "Open session"
              iconText: panel.iconOpen
              tooltipText: row.modelData.windowAddress !== ""
                ? "Focus this session" : "Open this session"
              foreground: panel.foreground
              hoverColor: panel.accent
              fontFamily: panel.fontFamily
              fontSize: Math.round(Style.font.iconSmall * card.panel.textScale)
              onClicked: panel.openSession(row.modelData)
            }

            // One destructive slot, holding whichever of the two applies
            // to this row: a running server is killed, a stopped session is
            // deleted, and nothing is ever both. Sharing the slot rather
            // than giving each its own keeps the names in one column and
            // leaves no gap where the other button would have been.
            //
            // The shared session is herdr's own, so it can be killed but
            // never deleted - hence the empty slot there once it is down.
            Item {
              width: killButton.width
              height: killButton.height

              PanelActionButton {
                id: killButton
                Accessible.name: "Kill server"
                visible: row.modelData.running && row.modelData.kind !== "app"
                iconText: panel.iconKill
                tooltipText: "Kill this server"
                foreground: Qt.alpha(panel.foreground, .91)
                hoverColor: panel.urgent
                fontFamily: panel.fontFamily
                fontSize: Math.round(Style.font.iconSmall * card.panel.textScale)
                onClicked: panel.askKill(row.modelData)
              }

              PanelActionButton {
                Accessible.name: "Delete session"
                visible: !row.modelData.running && !row.modelData.isDefault
                  && row.modelData.kind !== "app"
                iconText: panel.iconTrash
                tooltipText: "Delete this session"
                foreground: Qt.alpha(panel.foreground, .91)
                hoverColor: panel.urgent
                fontFamily: panel.fontFamily
                fontSize: Math.round(Style.font.iconSmall * card.panel.textScale)
                onClicked: panel.askDelete(row.modelData)
              }
            }
          }
        }
      }
    }

    // -------------------------------------------------------- empty

    Item {
      id: emptyBox
      width: parent.width
      height: panel.sessions.length === 0 && empty.text !== ""
        ? empty.implicitHeight + Style.space(16) : 0
      visible: height > 0

      Text {
        id: empty
        anchors.centerIn: parent
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        text: panel.emptyText()
        Accessible.role: Accessible.StaticText
        Accessible.name: text
        wrapMode: Text.Wrap
        textFormat: Text.PlainText
        font.family: panel.fontFamily
        font.pixelSize: Math.round(Style.font.caption * card.panel.textScale)
        color: Qt.alpha(panel.foreground, .80)
      }
    }

    // The keys, where a glance finds them. ? opens the full sheet.
    Text {
      id: footer
      width: parent.width
      visible: card.maxHeight - card.baseChrome - height - content.spacing
        >= (list.visible ? Style.space(40) : 0)
      text: panel.pinnable === false
        ? "n new · a ask · i stop · x end · / filter · ? keys"
        : "o open · i stop · x end · / filter · ? keys"
      textFormat: Text.PlainText
      elide: Text.ElideRight
      font.family: panel.fontFamily
      font.pixelSize: Math.round(Style.font.caption * card.panel.textScale)
      color: Qt.alpha(panel.foreground, .68)
    }
  }

  // ------------------------------------------------------- confirm

  // The dialog carries its own key handling, because PanelKeyCatcher
  // defines `Keys.onPressed` in the component itself: declaring it again
  // out here would replace that handler rather than run before it, and
  // every arrow key in the panel with it. So the catcher is blocked
  // instead and this takes the focus while the question is up.
  //
  // Only alive while it is asking - an invisible item cannot hold focus,
  // which is what keeps the panel's own keys working the rest of the time.
  ConfirmOverlay {
    id: destroyConfirm
    opened: panel.confirmOpen
    // Session names and titles are external text: plain, and stripped as well.
    message: panel.plain(panel.confirmMessage())
    confirmText: panel.confirmAction === "delete" ? "Delete" : "Kill"
    foreground: panel.foreground
    fontFamily: panel.fontFamily
    textScale: card.panel.textScale
    onCanceled: panel.closeConfirm()
    onConfirmed: panel.confirmPending()
  }
}
