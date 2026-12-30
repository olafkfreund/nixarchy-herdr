import QtQuick
import qs.Commons
import qs.Ui

// The menu's settings page. It shows what the store has in force and asks the
// store to change it, so what you see is what the file says.
PanelKeyCatcher {
  id: view

  // The menu's HerdrModel: colours and text size.
  property var panel: null
  property int index: 0

  signal closed()

  readonly property real bodyHeight: content.implicitHeight

  readonly property var rows: [
    { key: "notify", name: "Notifications", words: { off: "off", blocked: "needs you", all: "needs you or done" },
      about: HerdrStore.anyLocalAttached
        ? "Tells you when an agent on this machine waits for an answer, or also when one finishes."
        : "Needs the Herdr widget in the bar: without it nothing is asked while this menu is closed." },
    { key: "refresh", name: "Refresh", words: { normal: "normal", slow: "slow", fast: "fast" },
      about: "While everything is closed, this machine is asked every " + ({ normal: "5 seconds, or 20 when no agent is busy.",
        slow: "15 seconds, or 60 when no agent is busy.", fast: "2 seconds, or 10 when no agent is busy." })[HerdrStore.settings.refresh] },
    { key: "motion", name: "Motion", words: { system: "as on the desktop", off: "off" },
      about: "Off: the dot of an agent that just changed does not blink." }]
  readonly property string errorText: HerdrStore.settingsSaveError || HerdrStore.settingsError

  function start() {
    index = 0
    HerdrStore.settingsSaveError = ""
    pointerGate.reset()
  }

  function change(row, by) {
    index = row
    var choices = HerdrStore.settingChoices[rows[row].key]
    var at = choices.indexOf(HerdrStore.settings[rows[row].key])
    HerdrStore.changeSetting(rows[row].key, choices[(at + by + choices.length) % choices.length])
  }

  onCloseRequested: view.closed()
  onMoveRequested: function (dx, dy) {
    if (dy !== 0) index = Math.max(0, Math.min(rows.length - 1, index + dy))
    else if (dx !== 0) change(index, dx)
  }
  onActivateRequested: view.change(index, 1)
  onTextKey: function (t, modifiers) { view.handleTextKey(t, modifiers) }
  function handleTextKey(t, modifiers) {
    if (modifiers & (Qt.AltModifier | Qt.MetaModifier)) return
    if (t === ",") view.closed()
    else if (t === "+" || t === "=") panel.textBigger()
    else if (t === "-") panel.textSmaller()
    else if (t === "0") panel.textReset()
  }

  PointerMoveGate { id: pointerGate; referenceItem: view.Window.contentItem }

  Flickable {
    id: flick
    anchors.fill: parent
    contentHeight: content.implicitHeight
    clip: true
    interactive: contentHeight > height
    boundsBehavior: Flickable.StopAtBounds
    // The chosen row stays in sight on a screen too low for the page.
    function follow() {
      var row = list.itemAt(view.index)
      if (!row) return
      var top = row.mapToItem(content, 0, 0).y
      contentY = Math.max(0, Math.min(Math.max(contentY, top + row.height - height), top))
    }
    Connections { target: view; function onIndexChanged() { flick.follow() } }

    Column {
      id: content
      width: flick.width
      spacing: Style.space(6)

      PanelSectionHeader {
        width: parent.width
        text: "Settings"
        foreground: view.panel.foreground
        fontFamily: view.panel.fontFamily
        fontSize: Math.round(Style.font.caption * view.panel.textScale)
      }
      PanelSeparator { width: parent.width }

      Text {
        width: parent.width
        visible: text !== ""
        text: view.errorText
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        font.family: view.panel.fontFamily
        font.pixelSize: Math.round(Style.font.caption * view.panel.textScale)
        color: view.panel.urgent
        Accessible.role: Accessible.AlertMessage
        Accessible.name: text
      }

      Repeater {
        id: list
        model: view.rows.length

        Rectangle {
          id: row
          required property int index
          readonly property var modelData: view.rows[index]
          readonly property bool active: view.index === index
          readonly property string value: modelData.words[HerdrStore.settings[modelData.key]]
          width: content.width
          height: lines.implicitHeight + Style.space(10)
          radius: Style.cornerRadius
          color: active
            ? Qt.rgba(view.panel.foreground.r, view.panel.foreground.g, view.panel.foreground.b, 0.08)
            : "transparent"
          Accessible.role: Accessible.Button
          Accessible.name: modelData.name + ": " + value
          Accessible.description: modelData.about
          Accessible.focused: active
          Accessible.onPressAction: view.change(index, 1)

          MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            onPositionChanged: function (mouse) { if (pointerGate.moved(this, mouse)) view.index = row.index }
            onClicked: view.change(row.index, 1)
          }

          Column {
            id: lines
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.margins: Style.space(8)
            anchors.verticalCenter: parent.verticalCenter

            Item {
              width: parent.width
              height: name.implicitHeight
              Text {
                id: name
                text: row.modelData.name
                textFormat: Text.PlainText
                font.family: view.panel.fontFamily
                font.pixelSize: Math.round(Style.font.body * view.panel.textScale)
                color: view.panel.foreground
                Accessible.ignored: true
              }
              Text {
                anchors.right: parent.right
                text: row.active ? "‹ " + row.value + " ›" : row.value
                textFormat: Text.PlainText
                font.family: view.panel.fontFamily
                font.pixelSize: Math.round(Style.font.body * view.panel.textScale)
                color: view.panel.foreground
                Accessible.ignored: true
              }
            }
            Text {
              width: parent.width
              text: row.modelData.about
              textFormat: Text.PlainText
              wrapMode: Text.Wrap
              font.family: view.panel.fontFamily
              font.pixelSize: Math.round(Style.font.caption * view.panel.textScale)
              color: Qt.alpha(view.panel.foreground, .82)
              Accessible.ignored: true
            }
          }
        }
      }

      Text {
        width: parent.width
        // A line breaks between two keys, not between a key and what it does.
        text: ["↑ ↓ choose", "← → change", "Esc back"]
          .map(function (s) { return s.replace(/ /g, "\u00a0") }).join(" · ")
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        font.family: view.panel.fontFamily
        font.pixelSize: Math.round(Style.font.caption * view.panel.textScale)
        color: Qt.alpha(view.panel.foreground, .78)
        Accessible.role: Accessible.StaticText
        Accessible.name: "Up and down choose, left and right change, Escape goes back"
      }
    }
  }
}
