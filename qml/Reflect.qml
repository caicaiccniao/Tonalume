import QtQuick

// 平滑渐隐的镜面倒影：把封面镜像后按水平分片，每片透明度递减，实现无硬边的“水波/模糊”过渡
Item {
    id: ref
    property string source: ""
    property int coverSize: 100
    property int slices: 10
    property real topOpacity: 0.4
    property real refRatio: 0.45     // 倒影高度 = 封面 * refRatio

    width: coverSize
    height: coverSize * refRatio
    clip: true

    Repeater {
        model: ref.slices
        delegate: Item {
            readonly property real bandH: ref.height / ref.slices
            width: ref.width
            height: bandH
            y: index * bandH
            clip: true
            Image {
                width: ref.coverSize
                height: ref.coverSize
                y: -index * bandH
                source: ref.source
                fillMode: Image.PreserveAspectCrop
                smooth: true
                asynchronous: true
                opacity: ref.topOpacity * (1 - index / ref.slices)
                transform: Scale { origin.y: ref.coverSize / 2; yScale: -1 }
            }
        }
    }
}
