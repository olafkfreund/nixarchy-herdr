import QtQuick
import QtQuick.Controls
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The question a surface asks before something cannot be taken back: a layer
// that blocks everything under it, with the question in the middle. The surface
// supplies the text and what Confirm does; it is only alive while it is asking,
// because an invisible item cannot hold the focus the panel's own keys need.
//
// Drawn here rather than with the shell's ConfirmDialog, whose look it copies:
// that one has no text size, cannot scroll a long question, and selects a button
// when the pointer rests on it, so the next Enter could kill something.
//
// PanelKeyCatcher defines `Keys.onPressed` in the component itself, so the
// keys are handled here, before the item, and the catcher is left alone.
Item {
  id: root

  property bool opened: false
  property string message: ""
  property string confirmText: ""
  property color foreground: Commons.Color.foreground
  property string fontFamily: Style.font.family
  property real textScale: 1.0
  readonly property alias dialog: dialog

  signal canceled()
  signal confirmed()

  anchors.fill: parent
  z: 10
  visible: opened
  focus: opened
  Accessible.role: Accessible.Dialog
  Accessible.name: message

  onOpenedChanged: if (opened) { dialog.selectedIndex = 0; question.contentY = 0 }

  Keys.priority: Keys.BeforeItem
  Keys.onPressed: function (event) {
    if (dialog.handleKey(event)) event.accepted = true
  }

  // Swallows every click, hover and scroll while the dialog is up, so
  // nothing underneath it can be hit while it is asking.
  Rectangle {
    anchors.fill: parent
    color: Util.alpha(Commons.Color.background, 0.7)

    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.AllButtons
      hoverEnabled: true
      onClicked: root.canceled()
      onWheel: function (wheel) { wheel.accepted = true }
    }
  }

  BorderSurface {
    id: dialog

    // 0 is Cancel, 1 is Confirm. Only a key changes it, never the pointer.
    property int selectedIndex: 0

    function answer(index) {
      if (!root.opened) return
      if (index === 1) root.confirmed()
      else root.canceled()
    }

    function handleKey(event) {
      if (!root.opened) return false
      var key = event.key
      if (key === Qt.Key_Escape) answer(0)
      else if (key === Qt.Key_Return || key === Qt.Key_Enter) answer(selectedIndex)
      else if (key === Qt.Key_Left || key === Qt.Key_Right || key === Qt.Key_Tab || key === Qt.Key_Backtab
               || event.text === "h" || event.text === "l") selectedIndex = 1 - selectedIndex
      else if (key === Qt.Key_Down) scroll(messageText.font.pixelSize * 2)
      else if (key === Qt.Key_Up) scroll(-messageText.font.pixelSize * 2)
      else if (key === Qt.Key_PageDown) scroll(question.height * 0.9)
      else if (key === Qt.Key_PageUp) scroll(-question.height * 0.9)
      else return false
      return true
    }

    function scroll(by) {
      question.contentY = Math.max(0, Math.min(question.contentY + by, question.contentHeight - question.height))
    }

    // A pinned card can be made small and keeps its size when the text grows.
    // There the margins give way first, then the buttons, so that a line of the
    // question is always in view above both of them.
    readonly property bool tight: root.width < Style.space(260) * root.textScale
      || root.height < Style.space(200) * root.textScale
    readonly property real gap: Style.space(tight ? 6 : 20)
    readonly property real margin: Style.space(tight ? 4 : 16)
    readonly property real room: root.height - margin - contentTopInset - contentBottomInset - gap
    readonly property real lineHeight: messageText.lineCount > 0 ? messageText.contentHeight / messageText.lineCount : 0
    readonly property real buttonHeight: Math.max(Style.space(16),
      Math.min(Math.round(Style.space(34) * root.textScale), Math.floor(room - lineHeight)))

    // Omarchy 4.6.3 has no shadows, and QML refuses a property that is not there.
    Component.onCompleted: if ("shadowSection" in dialog) dialog["shadowSection"] = "popups"
    width: Math.min(parent.width - margin * 2, Math.round(Style.space(370) * root.textScale))
    height: contentTopInset + contentBottomInset + gap + buttonHeight + question.height
    anchors.centerIn: parent
    color: Commons.Color.background
    borderSpec: Border.flat(Commons.Color.accent, Style.normalBorderWidth)
    padding: Style.space(tight ? 6 : 18)
    radius: Style.cornerRadius

    // A click beside the buttons is not a click outside.
    MouseArea { anchors.fill: parent; onClicked: {} }

    Item {
      anchors.fill: parent
      anchors.topMargin: dialog.contentTopInset
      anchors.rightMargin: dialog.contentRightInset
      anchors.bottomMargin: dialog.contentBottomInset
      anchors.leftMargin: dialog.contentLeftInset

      Flickable {
        id: question
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        // As tall as the question, or as the surface has room for.
        height: Math.max(0, Math.min(messageText.implicitHeight, dialog.room - dialog.buttonHeight))
        contentWidth: width
        contentHeight: messageText.implicitHeight
        clip: true
        interactive: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar {
          policy: question.interactive ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
        }

        Text {
          id: messageText
          width: question.width - Style.space(10)
          text: root.message
          textFormat: Text.PlainText
          wrapMode: Text.Wrap
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Math.round(Style.font.title * root.textScale)
        }
      }

      Row {
        id: buttons
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        spacing: Style.space(10)

        Repeater {
          model: [Commons.I18n.t("common.cancel"), root.confirmText]

          BorderSurface {
            id: choice
            required property int index
            required property string modelData

            readonly property bool selected: dialog.selectedIndex === index
            readonly property color tone: index === 1 ? Commons.Color.urgent : root.foreground

            width: Math.min((question.width - buttons.spacing) / 2,
                            Math.max(Math.round(Style.space(88) * root.textScale), label.implicitWidth + Style.space(20)))
            height: dialog.buttonHeight
            color: selected ? Util.alpha(tone, index === 1 ? 0.22 : 0.08)
              : choiceMouse.containsMouse ? Util.alpha(tone, 0.06) : "transparent"
            borderSpec: Border.flat(selected ? (index === 1 ? Commons.Color.urgent : Commons.Color.accent)
              : Util.alpha(tone, index === 1 ? 0.56 : 0.38), Style.normalBorderWidth)
            radius: 0
            Accessible.role: Accessible.Button
            Accessible.name: modelData
            Accessible.focusable: true
            Accessible.focused: selected
            Accessible.onPressAction: dialog.answer(index)

            Text {
              id: label
              anchors.centerIn: parent
              width: Math.min(implicitWidth, parent.width)
              elide: Text.ElideRight
              text: choice.modelData
              Accessible.ignored: true
              textFormat: Text.PlainText
              color: !choice.selected ? root.foreground
                : choice.index === 1 ? Commons.Color.urgent : Commons.Color.accent
              font.family: root.fontFamily
              font.pixelSize: Math.round(Style.font.caption * root.textScale)
            }

            MouseArea {
              id: choiceMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: dialog.answer(choice.index)
            }
          }
        }
      }
    }
  }
}
