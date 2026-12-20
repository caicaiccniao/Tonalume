import QtQuick
import QtQuick.Shapes

// 单色矢量图标（24x24 路径），替代彩色 emoji
// 每种图标预先创建一个 Shape，只切换 visible（动态改 PathSvg.path 不刷新）
// stroke=true 的用过线条描边绘制（窗口控制按钮用，线条粗细统一）
Item {
    id: root
    property string kind: ""
    property color color: "#ffffff"

    readonly property var iconData: [
        { name: "play", path: "M8 5v14l11-7z" },
        { name: "pause", path: "M6 19h4V5H6v14zm8-14v14h4V5h-4z" },
        { name: "prev", path: "M6 6h2v12H6zm3.5 6l8.5 6V6z" },
        { name: "next", path: "M6 18l8.5-6L6 6v12zM16 6v12h2V6h-2z" },
        { name: "repeat", path: "M7 7h10v3l4-4-4-4v3H5v6h2V7zm10 10H7v-3l-4 4 4 4v-3h12v-6h-2v4z" },
        { name: "repeatOne", path: "M7 7h10v3l4-4-4-4v3H5v6h2V7zm10 10H7v-3l-4 4 4 4v-3h12v-6h-2v4zM13 15V9h-1l-2 1v1h1.5v4H13z" },
        { name: "shuffle", path: "M10.59 9.17L5.41 4 4 5.41l5.17 5.17 1.42-1.41zM14.5 4l2.04 2.04L4 18.59 5.41 20 17.96 7.46 20 9.5V4h-5.5zm.33 9.41l-1.41 1.41 3.13 3.13L14.5 20H20v-5.5l-2.04 2.04-3.13-3.13z" },
        { name: "volume", path: "M3 9v6h4l5 5V4L7 9H3zm13.5 3c0-1.77-1.02-3.29-2.5-4.03v8.05c1.48-.73 2.5-2.25 2.5-4.02zM14 3.23v2.06c2.89.86 5 3.54 5 6.71s-2.11 5.85-5 6.71v2.06c4.01-.91 7-4.49 7-8.77s-2.99-7.86-7-8.77z" },
        { name: "muted", path: "M16.5 12c0-1.77-1.02-3.29-2.5-4.03v2.21l2.45 2.45c.03-.2.05-.41.05-.63zm2.5 0c0 .94-.2 1.82-.54 2.64l1.51 1.51C20.63 14.91 21 13.5 21 12c0-4.28-2.99-7.86-7-8.77v2.06c2.89.86 5 3.54 5 6.71zM4.27 3L3 4.27 7.73 9H3v6h4l5 5v-6.73l4.25 4.25c-.67.52-1.42.93-2.25 1.18v2.06c1.38-.31 2.63-.95 3.69-1.81L19.73 21 21 19.73l-9-9L4.27 3zM12 4L9.91 6.09 12 8.18V4z" },
        // 窗口控制（线条图标，粗细一致 1.9）
        { name: "minimize", path: "M6.5 12h11", stroke: true },
        { name: "maximize", path: "M7 7h10v10H7z", stroke: true },
        { name: "restore", path: "M9 5h10v10M5 9h10v10H5z", stroke: true },
        { name: "close", path: "M6.6 6.6l10.8 10.8M17.4 6.6L6.6 17.4", stroke: true },
        { name: "plus", path: "M12 5v14M5 12h14", stroke: true },
        { name: "chevronDown", path: "M6 9l6 6 6-6", stroke: true },
        { name: "chevronUp", path: "M6 15l6-6 6 6", stroke: true },
        { name: "expand", path: "M9 4v5H4M15 4v5h5M4 15h5v5M20 15h-5v5", stroke: true },
        { name: "music", path: "M12 3v10.55c-.59-.34-1.27-.55-2-.55-2.21 0-4 1.79-4 4s1.79 4 4 4 4-1.79 4-4V7h4V3h-6z" }
    ]

    Item {
        anchors.centerIn: parent
        width: 24
        height: 24
        scale: Math.min(root.width, root.height) / 24
        Repeater {
            model: root.iconData
            delegate: Shape {
                anchors.fill: parent
                antialiasing: true
                visible: root.kind === modelData.name
                ShapePath {
                    fillColor: modelData.stroke ? "transparent" : root.color
                    strokeColor: modelData.stroke ? root.color : "transparent"
                    strokeWidth: modelData.stroke ? 1.9 : 0
                    capStyle: ShapePath.RoundCap
                    joinStyle: ShapePath.RoundJoin
                    PathSvg { path: modelData.path }
                }
            }
        }
    }
}
