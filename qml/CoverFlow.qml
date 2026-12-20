import QtQuick

// 真·3D Cover Flow：转盘圆环 + 焦距透视投影，中间大、两侧旋转缩小，封面下方镜面倒影
Item {
    id: cf
    signal itemClicked(int index, var album)

    property var model: []
    property int coverSize: 200
    property real step: 0.62        // 相邻项的角度（弧度）
    property real radius: 380       // 转盘半径(px)
    property real focal: 700        // 焦距(px)，越大透视越平缓
    property real currentIndex: 0
    property real pos: 0            // 动画位置（可为小数）
    property real hoverMX: 0.5
    property real hoverMY: 0.5
    property bool hovered: false

    Behavior on pos {
        NumberAnimation { duration: 420; easing.type: Easing.OutCubic }
    }
    onModelChanged: {
        var maxI = Math.max(0, model.length - 1)
        currentIndex = Math.max(0, Math.min(maxI, currentIndex))
        pos = Math.max(0, Math.min(maxI, pos))
    }

    function clamp(i) { return Math.max(0, Math.min(model.length - 1, i)) }
    function goto(i) { currentIndex = clamp(i); pos = currentIndex }
    function next() { goto(Math.round(pos) + 1) }
    function prev() { goto(Math.round(pos) - 1) }

    property real _lastStep: 0
    property int _fast: 0
    function nudge(dir) {
        var now = Date.now()
        if (now - _lastStep < 320) _fast = Math.min(_fast + 1, 3)
        else _fast = 0
        _lastStep = now
        goto(Math.round(pos) + dir * (1 + _fast))
    }

    // 转盘投影：输入相对偏移 k，输出屏幕 x / 缩放 / 旋转角 / 深度
    function proj(k, w) {
        var th = k * step
        var z3 = radius * Math.cos(th)
        var x3 = radius * Math.sin(th)
        var p = focal / (focal + (radius - z3))
        return { x: w / 2 + x3 * p, s: p, ang: -th * 180 / Math.PI, d: Math.round(radius - z3) }
    }

    // 只实例化 7 个槽位，随 pos 平滑滑动（floor 保证无跳变）
    Repeater {
        model: 7
        delegate: Item {
            id: ci
            property int albIdx: Math.floor(cf.pos) + (index - 3)
            property var alb: (albIdx >= 0 && albIdx < cf.model.length) ? cf.model[albIdx] : null
            property real off: albIdx - cf.pos
            property var pr: cf.proj(off, cf.width)
            property bool isCenter: Math.abs(off) < 0.5

            visible: alb !== null && Math.abs(off) < 2.05
            width: cf.coverSize
            height: cf.coverSize + 56 + 46
            x: pr.x - width / 2
            y: (cf.height - height) / 2   // 整块（封面+倒影+文字）垂直居中
            z: 100 - Math.round(Math.abs(off) * 22)
            scale: pr.s

            // 封面（中间项悬停时带 3D 跟随 + 浮起 + 光泽；路径旋转只作用在封面与倒影）
            Item {
                id: coverWrap
                x: 0; y: 0
                width: cf.coverSize; height: cf.coverSize
                scale: (ciMouse.containsMouse && isCenter) ? 1.06 : 1.0
                Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                transform: [
                    Rotation {
                        origin.x: cf.coverSize / 2; origin.y: cf.coverSize / 2
                        axis: Qt.vector3d(0, 1, 0)
                        angle: pr.ang
                    },
                    Rotation {
                        origin.x: cf.coverSize / 2; origin.y: cf.coverSize / 2
                        axis: Qt.vector3d(0, 1, 0)
                        angle: (ciMouse.containsMouse && isCenter) ? (cf.hoverMX - 0.5) * 24 : 0
                        Behavior on angle { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    },
                    Rotation {
                        origin.x: cf.coverSize / 2; origin.y: cf.coverSize / 2
                        axis: Qt.vector3d(1, 0, 0)
                        angle: (ciMouse.containsMouse && isCenter) ? (0.5 - cf.hoverMY) * 24 : 0
                        Behavior on angle { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    }
                ]
                Rectangle {
                    anchors.fill: parent; radius: 14
                    color: "#22ffffff"; border.color: "#2affffff"
                    Image {
                        anchors.fill: parent
                        source: alb ? backend.coverRoundedData(alb.index, 400) : ""
                        fillMode: Image.PreserveAspectCrop
                        smooth: true; asynchronous: true
                    }
                }
                Rectangle {
                    anchors.fill: parent; radius: 14
                    opacity: (ciMouse.containsMouse && isCenter) ? 0.5 : 0
                    Behavior on opacity { NumberAnimation { duration: 200 } }
                    rotation: (cf.hoverMX - 0.5) * 40
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: "transparent" }
                        GradientStop { position: 0.42; color: "#24ffffff" }
                        GradientStop { position: 1.0; color: "transparent" }
                    }
                }
            }

            // 倒影（分片渐隐，无硬边；跟随封面 3D 旋转）
            Item {
                x: 0; y: cf.coverSize + 2
                width: cf.coverSize; height: cf.coverSize * 0.45
                transform: Rotation {
                    origin.x: cf.coverSize / 2; origin.y: height / 2
                    axis: Qt.vector3d(0, 1, 0)
                    angle: pr.ang
                }
                Reflect {
                    anchors.fill: parent
                    source: alb ? backend.coverRoundedData(alb.index, 400) : ""
                    coverSize: cf.coverSize
                    topOpacity: 0.42
                    refRatio: 0.45
                }
            }

            Text {
                anchors.top: parent.top; anchors.topMargin: cf.coverSize + 56
                anchors.horizontalCenter: parent.horizontalCenter
                width: cf.coverSize + 12
                text: alb ? alb.name : ""
                color: isCenter ? "#ffffff" : "#d0ffffff"
                font.pixelSize: 13; font.bold: true
                elide: Text.ElideRight; horizontalAlignment: Text.AlignHCenter
            }
            Text {
                anchors.top: parent.top; anchors.topMargin: cf.coverSize + 76
                anchors.horizontalCenter: parent.horizontalCenter
                width: cf.coverSize + 12
                text: alb ? ((alb.artist || "") + (alb.artist ? " · " : "") + alb.count + " 首") : ""
                color: "#99ffffff"; font.pixelSize: 11
                elide: Text.ElideRight; horizontalAlignment: Text.AlignHCenter
            }

            MouseArea {
                id: ciMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onContainsMouseChanged: cf.hovered = containsMouse
                onPositionChanged: function(mouse) {
                    cf.hoverMX = mouse.x / cf.coverSize
                    cf.hoverMY = mouse.y / cf.coverSize
                }
                onClicked: function(mouse) {
                    if (isCenter) cf.itemClicked(albIdx, alb)
                    else cf.goto(albIdx)
                }
            }
        }
    }

    // 滚轮翻页（连续快速滚动会加速，一次跳多张）
    WheelHandler {
        onWheel: function(event) {
            if (event.angleDelta.y > 0) cf.nudge(-1); else cf.nudge(1)
            event.accepted = true
        }
    }
}
