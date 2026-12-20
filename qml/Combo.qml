import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// 统一样式的下拉框：一致背景/文字/圆角，弹出带淡入动画
ComboBox {
    id: control
    property int comboWidth: 140
    property bool fillWidth: false

    implicitWidth: comboWidth
    implicitHeight: 34
    Layout.preferredWidth: comboWidth
    Layout.preferredHeight: 34
    Layout.fillWidth: fillWidth
    hoverEnabled: true

    background: Rectangle {
        radius: 8
        color: control.hovered ? "#22ffffff" : "#1affffff"
        border.color: "#22ffffff"
        Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }
    }
    contentItem: Text {
        text: control.displayText
        color: "#ddffffff"
        font.pixelSize: 12
        verticalAlignment: Text.AlignVCenter
        leftPadding: 10
        rightPadding: 26
        elide: Text.ElideRight
    }
    indicator: Icon {
        x: control.width - width - 8
        y: control.topPadding + (control.availableHeight - height) / 2
        width: 14; height: 14
        kind: "chevronDown"
        color: "#99ffffff"
        rotation: control.popup.visible ? 180 : 0
        Behavior on rotation { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
    }
    delegate: ItemDelegate {
        width: ListView.view ? ListView.view.width : 120
        implicitHeight: 34
        highlighted: control.highlightedIndex === index
        contentItem: Text {
            text: modelData !== undefined ? String(modelData) : ""
            color: index === control.highlightedIndex ? "#ffffff" : "#ccffffff"
            font.pixelSize: 12
            verticalAlignment: Text.AlignVCenter
            leftPadding: 12
            elide: Text.ElideRight
        }
        background: Rectangle {
            radius: 8
            color: index === control.highlightedIndex ? "#22ffffff" : "transparent"
        }
    }
    popup: Popup {
        y: control.height + 4
        width: Math.max(control.width, 150)
        implicitHeight: Math.min(list.contentHeight + 12, 400)
        padding: 6
        enter: Transition {
            NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 150; easing.type: Easing.OutCubic }
        }
        exit: Transition {
            NumberAnimation { property: "opacity"; from: 1; to: 0; duration: 90; easing.type: Easing.InCubic }
        }
        background: Rectangle {
            radius: 12
            color: "#f0222630"
            border.color: "#33ffffff"
        }
        contentItem: ListView {
            id: list
            clip: true
            implicitHeight: contentHeight
            model: control.delegateModel
            currentIndex: control.highlightedIndex
            highlightMoveDuration: 120
            ScrollIndicator.vertical: ScrollIndicator {
                contentItem: Rectangle { radius: 2; color: "#7a9b86ff" }
            }
        }
    }
}
