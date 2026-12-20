import QtQuick
import QtQuick.Controls

// 统一样式的开关（与紫色主题一致）
Switch {
    id: sw
    implicitWidth: 44
    implicitHeight: 24
    hoverEnabled: true

    indicator: Rectangle {
        x: sw.checked ? sw.width - width - 2 : 2
        y: (sw.height - height) / 2
        width: 20; height: 20; radius: 10
        color: "#ffffff"
        Behavior on x { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
    }
    background: Rectangle {
        implicitWidth: 44; implicitHeight: 24; radius: 12
        color: sw.checked ? (sw.hovered ? "#8b6cff" : "#7d5cf0") : (sw.hovered ? "#3affffff" : "#2affffff")
        border.color: "#33ffffff"
        Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
    }
}
