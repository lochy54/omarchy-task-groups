import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui as Ui

// The fields a Jira create screen asks for, from Create.js's meta(). Names and
// choices are Jira's own.
Flow {
  id: root

  required property var fields
  required property var strings
  property var values: ({})          // by field id: a text, or a list of choices
  property var people: []            // choices for a user field
  property var wrong: []             // ids to point out
  property int columns: 1
  signal edited(string id, var value)
  signal popupOpened(var item)       // a menu dropped down from this item
  signal accepted()                  // Enter in a text

  spacing: Style.space(8)

  Repeater {
    model: root.fields

    Column {
      id: entry
      required property var modelData
      readonly property var value: root.values[modelData.id]
      readonly property string hint: ["number", "date", "words"].indexOf(modelData.kind) >= 0 ? root.strings.t("field." + modelData.kind) : ""
      width: Math.floor((root.width - root.spacing * (root.columns - 1)) / root.columns)
      spacing: Style.space(3)

      Text {
        width: parent.width
        textFormat: Text.PlainText
        elide: Text.ElideRight
        text: entry.modelData.name + (entry.modelData.required ? " *" : "") + (entry.hint && root.columns === 1 ? "  " + entry.hint : "")
        color: root.wrong.indexOf(entry.modelData.id) >= 0 ? Commons.Color.urgent : Util.alpha(Commons.Color.popups.text, 0.75)
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
      }

      Loader {
        width: parent.width
        sourceComponent: entry.modelData.kind === "many" ? many : entry.modelData.kind === "one" || entry.modelData.kind === "user" ? one : line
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
        id: line
        Ui.TextField {
          foreground: Commons.Color.popups.text
          maximumLength: 250
          onAccepted: root.accepted()
          Component.onCompleted: text = entry.value || ""
          onTextEdited: root.edited(entry.modelData.id, text)

          // Side by side, there's no room for it in the label.
          Text {
            visible: root.columns > 1 && parent.text === ""
            anchors.left: parent.left
            anchors.leftMargin: Style.space(10)
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            elide: Text.ElideRight
            text: entry.hint
            color: Util.alpha(Commons.Color.popups.text, 0.4)
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
          }
        }
      }
    }
  }
}
