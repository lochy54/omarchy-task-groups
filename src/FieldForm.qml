import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui as Ui
import "Create.js" as Create

// The fields a Jira create screen asks for, from Create.js's meta(). Names and
// choices are Jira's own.
Column {
  id: root

  required property var fields
  required property var strings
  property var values: ({})          // by field id: a text, or a list of choices
  property var people: []            // choices for a user field
  property var wrong: []             // ids to point out
  property var creator: null         // JiraCreate.qml, for the words used so far
  signal edited(string id, var value)
  signal popupOpened(var item)       // a menu dropped down from this item

  spacing: Style.space(8)

  Repeater {
    model: root.fields

    Column {
      id: entry
      required property var modelData
      readonly property var value: root.values[modelData.id]
      width: root.width
      spacing: Style.space(3)

      Text {
        width: parent.width
        textFormat: Text.PlainText
        elide: Text.ElideRight
        text: entry.modelData.name + (entry.modelData.required ? " *" : "")
          + (["number", "date", "link"].indexOf(entry.modelData.kind) >= 0 ? "  " + root.strings.t("field." + entry.modelData.kind) : "")
        color: root.wrong.indexOf(entry.modelData.id) >= 0 ? Commons.Color.urgent : Util.alpha(Commons.Color.popups.text, 0.75)
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
      }

      Loader {
        width: parent.width
        sourceComponent: entry.modelData.kind === "many" ? many : entry.modelData.kind === "one" || entry.modelData.kind === "user" ? one : entry.modelData.kind === "words" ? words : line
      }

      Component {
        id: one
        Ui.SearchableDropdown {
          showLabel: false
          options: (entry.modelData.required ? [] : [{ value: "", label: "—" }]).concat(entry.modelData.kind === "user" ? root.people : entry.modelData.options)
          value: entry.value || ""
          triggerLabel: root.strings.t("field.choose")
          onChanged: function(v) { root.edited(entry.modelData.id, v) }
          onPopupOpenChanged: if (popupOpen) root.popupOpened(this)
        }
      }
      Component {
        id: many
        Ui.MultiSelect {
          showLabel: false
          noSelectionText: root.strings.t("field.choose")
          options: entry.modelData.options
          values: entry.value || []
          onChanged: function(v) { root.edited(entry.modelData.id, v) }
          onPopupOpenChanged: if (popupOpen) root.popupOpened(this)
        }
      }
      Component {
        id: words
        Rectangle {
          implicitHeight: Style.spacing.controlHeight
          radius: Style.cornerRadius
          color: Util.alpha(Commons.Color.popups.text, 0.04)
          border.width: 1
          border.color: Util.alpha(Commons.Color.popups.text, menu.activeFocus || menu.popupOpen ? 0.7 : 0.25)

          Text {
            anchors.left: parent.left
            anchors.leftMargin: Style.space(10)
            anchors.right: arrow.left
            anchors.rightMargin: Style.space(8)
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            elide: Text.ElideRight
            text: Create.wordsOf(entry.value).join(", ") || root.strings.t("field.choose")
            color: Util.alpha(Commons.Color.popups.text, entry.value ? 1 : 0.65)
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }
          Text {
            id: arrow
            anchors.right: parent.right
            anchors.rightMargin: Style.space(8)
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "󰅀"
            color: Util.alpha(Commons.Color.popups.text, 0.8)
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }
          FieldMenu {
            id: menu
            anchors.fill: parent
            field: entry.modelData
            strings: root.strings
            creator: root.creator
            value: entry.value
            menuWidth: width
            onEdited: function(v) { root.edited(entry.modelData.id, v) }
            onPopupOpenChanged: if (popupOpen) root.popupOpened(this)
          }
        }
      }
      Component {
        id: line
        Ui.TextField {
          foreground: Commons.Color.popups.text
          maximumLength: entry.modelData.kind === "link" ? 2000 : 250
          Component.onCompleted: text = entry.value || ""
          onTextEdited: root.edited(entry.modelData.id, text)
        }
      }
    }
  }
}
