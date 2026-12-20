import QtQuick

// 音频可视化（频谱柱 + 倒影，平滑过渡，圆角顶部）
Canvas {
    id: viz
    property var bars: []
    property int barCount: 48
    property real gap: 2
    property real baselineRatio: 0.66
    property color topColor: "#b9a8ff"
    property color bottomColor: "#5aa9ff"
    property var smoothVals: []

    antialiasing: true
    renderStrategy: Canvas.Cooperative

    onBarsChanged: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()
    Component.onCompleted: requestPaint()

    onPaint: {
        var ctx = getContext("2d")
        ctx.clearRect(0, 0, width, height)
        var n = barCount
        var bw = (width - gap * (n - 1)) / n
        if (bw <= 0) return
        var base = height * baselineRatio
        var maxH = base - 3

        // 数据平滑，避免跳变闪烁
        var vals = []
        for (var i = 0; i < n; i++) {
            var v = (bars && bars.length > i && bars[i] !== undefined) ? bars[i] : 0
            v = Math.max(0, Math.min(1, v))
            var prev = (smoothVals.length > i) ? smoothVals[i] : 0
            vals[i] = prev + (v - prev) * 0.6
        }
        smoothVals = vals

        for (var j = 0; j < n; j++) {
            var h = 2.5 + vals[j] * maxH
            var x = j * (bw + gap)
            var y = base - h
            var r = Math.min(bw / 2, h / 2)

            // 主柱（圆角顶）
            ctx.beginPath()
            ctx.moveTo(x, base)
            ctx.lineTo(x, y + r)
            ctx.quadraticCurveTo(x, y, x + r, y)
            ctx.lineTo(x + bw - r, y)
            ctx.quadraticCurveTo(x + bw, y, x + bw, y + r)
            ctx.lineTo(x + bw, base)
            ctx.closePath()
            var g = ctx.createLinearGradient(0, y, 0, base)
            g.addColorStop(0, topColor)
            g.addColorStop(1, bottomColor)
            ctx.fillStyle = g
            ctx.fill()

            // 倒影（向下渐隐）
            var rh = Math.min(h * 0.45, height - base - 1)
            if (rh > 1.5) {
                var rr = Math.min(bw / 2, rh / 2)
                ctx.beginPath()
                ctx.moveTo(x, base)
                ctx.lineTo(x, base + rh - rr)
                ctx.quadraticCurveTo(x, base + rh, x + rr, base + rh)
                ctx.lineTo(x + bw - rr, base + rh)
                ctx.quadraticCurveTo(x + bw, base + rh, x + bw, base + rh - rr)
                ctx.lineTo(x + bw, base)
                ctx.closePath()
                var g2 = ctx.createLinearGradient(0, base, 0, base + rh)
                g2.addColorStop(0, "#445aa9ff")
                g2.addColorStop(1, "#005aa9ff")
                ctx.fillStyle = g2
                ctx.fill()
            }
        }
    }
}
