import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window
import QtQuick.Dialogs
import QtQuick.Effects

Window {
    id: root
    width: 1180; height: 740
    minimumWidth: 880; minimumHeight: 560
    visible: true
    title: "Tonalume"
    color: "transparent"
    flags: Qt.FramelessWindowHint

    // 窗口出现/还原过渡：淡入（避免"直接闪出来"）
    opacity: 1
    Behavior on opacity { NumberAnimation { duration: 190; easing.type: Easing.OutCubic } }
    function fadeInWindow() {
        opacity = 0
        fadeInTimer.restart()
    }
    function updateActive() {
        backend.setActive(root.visible && root.windowState !== Qt.WindowMinimized)
    }
    onVisibleChanged: {
        if (visible) fadeInWindow()
        updateActive()
    }
    // 关键：最小化时 visible 仍为 true，恢复时靠 windowState 变化触发淡入（否则窗口会卡在透明）
    onWindowStateChanged: {
        if (windowState === Qt.WindowNoState) fadeInWindow()
        updateActive()
    }
    onWidthChanged: syncBarBlur()
    onHeightChanged: syncBarBlur()

    // 切换 tab / 切到歌词时，关闭所有详情弹窗，避免残留
    onViewIndexChanged: {
        albumDetailOverlay.visible = false
        artistDetailOverlay.visible = false
        infoOverlay.visible = false
    }
    onShowLyricsChanged: {
        if (showLyrics) {
            albumDetailOverlay.visible = false
            artistDetailOverlay.visible = false
            infoOverlay.visible = false
            // 打开歌词时立即定位到当前行（currentLine 可能没变化，故在这里补一次）
            if (currentLine >= 0 && lyricView)
                Qt.callLater(function() { lyricView.positionViewAtIndex(currentLine, ListView.Center) })
        }
    }
    Timer { id: fadeInTimer; interval: 12; onTriggered: root.opacity = 1 }

    function minimizeAnimated() {
        opacity = 0
        minTimer.restart()
    }
    Timer { id: minTimer; interval: 175; onTriggered: root.showMinimized() }
    Timer { id: barBlurTimer; interval: 400; onTriggered: syncBarBlur() }
    Timer { id: immHideTimer; interval: 5000; onTriggered: root.immControls = false }
    function wakeImmersive() { root.immControls = true; immHideTimer.restart() }

    // 全局快捷键：空格播放/暂停，方向键切歌/切转盘，Tab 转盘下一张
    function togglePlayback() {
        if (root.st.state === "playing" || root.st.state === "paused") backend.toggle()
        else if (root.list.length > 0) backend.play(0)
    }
    Shortcut { sequence: "Space"; enabled: !searchField.activeFocus && !root.showSettings; onActivated: root.togglePlayback() }
    Shortcut { sequence: "Left"; enabled: !searchField.activeFocus && !root.showSettings; onActivated: { if (root.viewIndex === 1) coverflow.nudge(-1); else backend.prev() } }
    Shortcut { sequence: "Right"; enabled: !searchField.activeFocus && !root.showSettings; onActivated: { if (root.viewIndex === 1) coverflow.nudge(1); else backend.next() } }
    Shortcut { sequence: "Up"; enabled: !searchField.activeFocus && root.viewIndex === 1; onActivated: coverflow.nudge(-1) }
    Shortcut { sequence: "Down"; enabled: !searchField.activeFocus && root.viewIndex === 1; onActivated: coverflow.nudge(1) }
    Shortcut { sequence: "Tab"; enabled: root.viewIndex === 1; onActivated: coverflow.nudge(1) }

    // 设置面板打开/关闭动画（背景淡入淡出 + 面板缩放淡入淡出）
    onShowSettingsChanged: {
        if (showSettings) {
            settingsBackdrop.visible = true
            settingsBackdrop.opacity = 0
            settingsPanel.opacity = 0
            settingsPanel.scale = 0.96
            settingsOpenAnim.restart()
        } else {
            settingsBackdrop.opacity = 0
            settingsPanel.opacity = 0
            settingsPanel.scale = 0.96
            settingsCloseAnim.restart()
        }
    }
    Timer {
        id: settingsOpenAnim
        interval: 15
        onTriggered: {
            settingsBackdrop.opacity = 1
            settingsPanel.opacity = 1
            settingsPanel.scale = 1
        }
    }
    Timer {
        id: settingsCloseAnim
        interval: 190
        onTriggered: settingsBackdrop.visible = false
    }

    property var st: ({})
    property var list: []
    property var lyrics: []
    property string coverUrl: ""
    property string coverRoundUrl: ""
    property string coverColor: "#7d5cf0"
    property var spectrum: []
    property int currentLine: -1
    property bool showLyrics: false
    property bool showImmersive: false
    property bool immControls: true
    property bool showSettings: false
    property string search: ""
    property int sortBy: 0
    property bool sortDesc: false
    property int searchScope: 0   // 0 全部 / 1 标题 / 2 歌手 / 3 专辑
    property bool grouped: false   // 按首字母分组
    property var albums: []
    property var albumDetail: ({})
    property var albumTracks: []
    property var artists: []
    property var artistDetail: ({})
    property var artistAlbums: []
    property var devices: []
    property string quality: "auto"
    property int scanCurrent: 0
    property int scanTotal: 0
    property bool scanning: false
    property int glassIntensity: 70
    property string wallpaperUrl: ""
    property var eqGains: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    property string errorText: ""
    property bool coverHover: false
    property real coverMX: 0.5
    property real coverMY: 0.5

    onCurrentLineChanged: {
        if (currentLine >= 0 && lyricView)
            lyricView.positionViewAtIndex(currentLine, ListView.Center)
    }

    // 点关闭按钮 → 最小化到任务栏（任务栏图标一直在，后台继续播放；退出用托盘右键菜单）
    onClosing: function(close) {
        close.accepted = false
        root.minimizeAnimated()
        backend.notifyMinimized()
    }

    // ---------- 背景分层：壁纸 + 暗色底 + 专辑色 ----------
    Image {
        anchors.fill: parent
        source: root.wallpaperUrl
        visible: root.wallpaperUrl !== ""
        fillMode: Image.PreserveAspectCrop
        opacity: 0.24
        smooth: true
    }
    Rectangle {
        anchors.fill: parent
        color: "#0d0f16"
        opacity: (100 - root.glassIntensity) * 0.007
    }
    Rectangle {
        anchors.fill: parent
        color: coverColor
        opacity: 0.13
        Behavior on color { ColorAnimation { duration: 600 } }
    }

    // ---------- 标题栏 ----------
    Rectangle {
        id: titlebar
        anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
        height: 46
        color: "transparent"
        // 左侧栏的底色延续到标题栏，让“曲库”侧栏与顶部自然衔接成一条完整竖栏
        Rectangle {
            anchors.left: parent.left; anchors.top: parent.top; anchors.bottom: parent.bottom
            width: 190
            color: "#0affffff"
            Rectangle {
                anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom
                width: 1; color: "#14ffffff"
            }
        }
        RowLayout {
            anchors.fill: parent; anchors.leftMargin: 22; anchors.rightMargin: 8
            spacing: 12
            Text { text: "♪ Tonalume"; color: "#ccffffff"; font.pixelSize: 13 }
            Item { Layout.fillWidth: true }
            // 窗口控制（矢量图标，线条粗细统一）
            ToolButton {
                id: btnMin
                implicitWidth: 34; implicitHeight: 34
                hoverEnabled: true
                scale: pressed ? 0.9 : 1.0
                Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
                onClicked: root.minimizeAnimated()
                contentItem: Icon { kind: "minimize"; color: "#ccffffff" }
                background: Rectangle { radius: 6; color: btnMin.hovered ? "#22ffffff" : "transparent"; Behavior on color { ColorAnimation { duration: 120 } } }
            }
            ToolButton {
                id: btnMax
                implicitWidth: 34; implicitHeight: 34
                hoverEnabled: true
                scale: pressed ? 0.9 : 1.0
                Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
                onClicked: root.visibility === Window.Maximized ? root.showNormal() : root.showMaximized()
                contentItem: Icon { kind: root.visibility === Window.Maximized ? "restore" : "maximize"; color: "#ccffffff" }
                background: Rectangle { radius: 6; color: btnMax.hovered ? "#22ffffff" : "transparent"; Behavior on color { ColorAnimation { duration: 120 } } }
            }
            ToolButton {
                id: btnClose
                implicitWidth: 34; implicitHeight: 34
                hoverEnabled: true
                scale: pressed ? 0.9 : 1.0
                Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
                onClicked: root.close()
                contentItem: Icon { kind: "close"; color: "#ccffffff" }
                background: Rectangle { radius: 6; color: btnClose.hovered ? "#e81123" : "transparent"; Behavior on color { ColorAnimation { duration: 120 } } }
            }
        }
        MouseArea {
            anchors.fill: parent
            z: -1
            acceptedButtons: Qt.LeftButton
            onPressed: root.startSystemMove()
        }
    }

    // ---------- 布局 ----------
    RowLayout {
        anchors.top: titlebar.bottom; anchors.bottom: parent.bottom
        anchors.left: parent.left; anchors.right: parent.right
        spacing: 0

        // 侧栏
        Rectangle {
            Layout.preferredWidth: 190; Layout.fillHeight: true
            color: "#0affffff"
            Rectangle {
                anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom
                width: 1; color: "#14ffffff"
            }
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 12
                spacing: 4
                Text { text: "曲库"; color: "#99ffffff"; font.pixelSize: 11; Layout.leftMargin: 10; Layout.bottomMargin: 4 }
                Repeater {
                    model: ["歌曲", "专辑", "艺人"]
                    delegate: Rectangle {
                        Layout.fillWidth: true; height: 36; radius: 8
                        color: root.viewIndex === index ? "#22ffffff" : (navMa.containsMouse ? "#1affffff" : "transparent")
                        Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                        Text { anchors.centerIn: parent; text: modelData; color: root.viewIndex === index ? "#ffffff" : "#d9ffffff"; font.pixelSize: 13 }
                        MouseArea { id: navMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.viewIndex = index }
                    }
                }
                Item { Layout.fillHeight: true }
                ColumnLayout {
                    Layout.fillWidth: true; spacing: 4
                    Button {
                        id: btnAddFolder
                        Layout.fillWidth: true; Layout.preferredHeight: 36
                        text: "+ 添加文件夹"
                        hoverEnabled: true
                        scale: pressed ? 0.97 : 1.0
                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                        onClicked: folderDialog.open()
                        background: Rectangle { radius: 9; color: btnAddFolder.hovered ? "#22ffffff" : "#1affffff"; border.color: "#22ffffff"; Behavior on color { ColorAnimation { duration: 120 } } }
                        contentItem: Text { text: parent.text; color: "#d9ffffff"; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
                    }
                    Button {
                        id: btnAddFiles
                        Layout.fillWidth: true; Layout.preferredHeight: 36
                        text: "+ 添加文件"
                        hoverEnabled: true
                        scale: pressed ? 0.97 : 1.0
                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                        onClicked: fileDialog.open()
                        background: Rectangle { radius: 9; color: btnAddFiles.hovered ? "#22ffffff" : "#1affffff"; border.color: "#22ffffff"; Behavior on color { ColorAnimation { duration: 120 } } }
                        contentItem: Text { text: parent.text; color: "#d9ffffff"; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
                    }
                    Button {
                        id: btnSettings
                        Layout.fillWidth: true; Layout.preferredHeight: 36
                        text: "设置"
                        hoverEnabled: true
                        scale: pressed ? 0.97 : 1.0
                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                        onClicked: root.showSettings = true
                        background: Rectangle { radius: 9; color: btnSettings.hovered ? "#22ffffff" : "#1affffff"; border.color: "#22ffffff"; Behavior on color { ColorAnimation { duration: 120 } } }
                        contentItem: Text { text: parent.text; color: "#d9ffffff"; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
                    }
                }
            }
        }

        // 主区域
        ColumnLayout {
            Layout.fillWidth: true; Layout.fillHeight: true
            spacing: 0

            // 正在播放
            RowLayout {
                Layout.fillWidth: true; Layout.leftMargin: 22; Layout.rightMargin: 22; Layout.topMargin: 14
                spacing: 16
                Item {
                    width: 104; height: 104
                    // 阴影（悬浮时加深并轻微下移，营造浮起感）
                    Rectangle {
                        anchors.fill: parent
                        anchors.topMargin: root.coverHover ? 10 : 4
                        radius: 16; color: "#44000000"
                        opacity: root.coverHover ? 1 : 0.4
                        Behavior on opacity { NumberAnimation { duration: 200 } }
                        Behavior on anchors.topMargin { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                    }
                    Rectangle {
                        id: coverCard
                        anchors.fill: parent
                        radius: 14
                        color: "#22000000"
                        clip: true
                        scale: root.coverHover ? 1.07 : 1.0
                        Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                        transform: [
                            Rotation {
                                origin.x: coverCard.width / 2; origin.y: coverCard.height / 2
                                axis: Qt.vector3d(0, 1, 0)
                                angle: root.coverHover ? (root.coverMX - 0.5) * 26 : 0
                                Behavior on angle { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                            },
                            Rotation {
                                origin.x: coverCard.width / 2; origin.y: coverCard.height / 2
                                axis: Qt.vector3d(1, 0, 0)
                                angle: root.coverHover ? (0.5 - root.coverMY) * 26 : 0
                                Behavior on angle { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                            }
                        ]
                        Image {
                            anchors.fill: parent
                            source: root.coverRoundUrl !== "" ? root.coverRoundUrl : root.coverUrl
                            visible: root.coverRoundUrl !== "" || root.coverUrl !== ""
                            fillMode: Image.PreserveAspectCrop
                            smooth: true
                        }
                        Text {
                            anchors.centerIn: parent; text: "♪"; font.pixelSize: 40; color: "#44ffffff"
                            visible: root.coverUrl === ""
                        }
                        // 光泽扫过（clip:true 防止旋转时漏出封面外）
                        Rectangle {
                            anchors.fill: parent
                            radius: 14
                            opacity: root.coverHover ? 0.55 : 0
                            Behavior on opacity { NumberAnimation { duration: 200 } }
                            rotation: (root.coverMX - 0.5) * 42
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: "transparent" }
                                GradientStop { position: 0.42; color: "#22ffffff" }
                                GradientStop { position: 1.0; color: "transparent" }
                            }
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onContainsMouseChanged: root.coverHover = containsMouse
                        onPositionChanged: function(mouse) {
                            root.coverMX = mouse.x / width
                            root.coverMY = mouse.y / height
                        }
                        onExited: root.coverHover = false
                        onClicked: root.showImmersive = true
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true; spacing: 3
                    Text {
                        Layout.fillWidth: true; text: root.st.track || "未在播放"
                        color: "#ffffffff"; font.pixelSize: 22; font.bold: true
                        elide: Text.ElideRight
                    }
                    Item {
                        Layout.fillWidth: true
                        implicitHeight: 18
                        Text {
                            anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                            width: parent.width
                            text: (root.st.artist ? root.st.artist : "—") + (root.st.album ? " · " + root.st.album : "")
                            color: artistHover.hovered ? "#e0ffffff" : "#aaffffff"
                            font.pixelSize: 13
                            elide: Text.ElideRight
                        }
                        MouseArea {
                            id: artistHover
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.jumpToArtist()
                        }
                    }
                    Row { spacing: 6
                        Rectangle { visible: root.st.format ? true : false; radius: 10; color: "#1affffff"; border.color: "#22ffffff"
                            height: 18; width: fmtBadge.implicitWidth + 14
                            Text { id: fmtBadge; text: root.st.format || ""; color: "#aaffffff"; font.pixelSize: 10; anchors.centerIn: parent } }
                        Rectangle { visible: root.st.sample_rate ? true : false; radius: 10; color: "#1affffff"; border.color: "#22ffffff"
                            height: 18; width: rateBadge.implicitWidth + 14
                            Text { id: rateBadge; text: (root.st.sample_rate || "") + " Hz"; color: "#aaffffff"; font.pixelSize: 10; anchors.centerIn: parent } }
                    }
                }
                // 频谱
                Rectangle {
                    Layout.preferredWidth: 300; Layout.preferredHeight: 90
                    radius: 14
                    color: "#12ffffff"
                    border.color: "#1affffff"
                    Visualizer {
                        anchors.fill: parent
                        anchors.margins: 10
                        bars: root.spectrum
                    }
                }
                Button {
                    id: btnLyrics
                    text: root.showLyrics ? "返回" : "歌词"
                    implicitHeight: 34
                    hoverEnabled: true
                    scale: pressed ? 0.96 : 1.0
                    Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                    onClicked: root.showLyrics = !root.showLyrics
                    background: Rectangle { radius: 9; color: root.showLyrics ? "#7d5cf0" : (btnLyrics.hovered ? "#22ffffff" : "#1affffff"); border.color: "#22ffffff"; Behavior on color { ColorAnimation { duration: 120 } } }
                    contentItem: Text { text: parent.text; color: "white"; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
                }
            }

            // 工具栏
            RowLayout {
                Layout.fillWidth: true; Layout.leftMargin: 22; Layout.rightMargin: 22; Layout.topMargin: 12
                spacing: 10
                visible: !root.showLyrics && root.viewIndex === 0
                Combo {
                    id: scopeCombo
                    comboWidth: 92
                    model: ["全部", "标题", "歌手", "专辑"]
                    onCurrentIndexChanged: root.searchScope = currentIndex
                }
                Item {
                    Layout.fillWidth: true
                    implicitHeight: 34
                    TextField {
                        id: searchField
                        anchors.fill: parent
                        placeholderText: "搜索（Ctrl+F）"
                        color: "white"; placeholderTextColor: "#99ffffff"
                        rightPadding: 26
                        background: Rectangle {
                            radius: 9
                            color: "#1affffff"
                            border.color: searchField.activeFocus ? "#7d5cf0" : "#22ffffff"
                            border.width: searchField.activeFocus ? 1.5 : 1
                            Behavior on border.color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }
                        }
                        onTextChanged: root.search = text
                    }
                    ToolButton {
                        id: searchClearBtn
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        anchors.rightMargin: 4
                        implicitWidth: 24; implicitHeight: 24
                        hoverEnabled: true
                        visible: root.search !== ""
                        onClicked: { searchField.text = ""; root.search = "" }
                        background: Rectangle { radius: 12; color: searchClearBtn.hovered ? "#22ffffff" : "#14ffffff"; Behavior on color { ColorAnimation { duration: 120 } } }
                        contentItem: Icon { kind: "close"; color: "#99ffffff" }
                    }
                }
                Text { text: filteredList.length + " 首"; color: "#99ffffff"; font.pixelSize: 12 }
                Combo {
                    id: sortCombo
                    comboWidth: 150
                    model: ["添加顺序", "标题", "歌手", "专辑", "时长", "文件名", "年份", "采样率", "添加时间"]
                    onCurrentIndexChanged: root.sortBy = currentIndex
                    enabled: !root.grouped
                    opacity: root.grouped ? 0.4 : 1
                }
                ToolButton {
                    id: sortDirBtn
                    Layout.preferredWidth: 34; Layout.preferredHeight: 34
                    hoverEnabled: true
                    enabled: !root.grouped
                    opacity: root.grouped ? 0.4 : 1
                    scale: pressed ? 0.9 : 1.0
                    Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
                    onClicked: root.sortDesc = !root.sortDesc
                    background: Rectangle { radius: 9; color: sortDirBtn.hovered ? "#22ffffff" : "#1affffff"; border.color: "#22ffffff"; Behavior on color { ColorAnimation { duration: 120 } } }
                    contentItem: Text { text: root.sortDesc ? "↓" : "↑"; color: "#ddffffff"; font.pixelSize: 15; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
                }
                ToolButton {
                    id: groupBtn
                    Layout.preferredWidth: 46; Layout.preferredHeight: 34
                    hoverEnabled: true
                    scale: pressed ? 0.94 : 1.0
                    Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
                    onClicked: root.grouped = !root.grouped
                    background: Rectangle { radius: 9; color: root.grouped ? "#7d5cf0" : (groupBtn.hovered ? "#22ffffff" : "#1affffff"); border.color: "#22ffffff"; Behavior on color { ColorAnimation { duration: 140 } } }
                    contentItem: Text { text: "分组"; color: root.grouped ? "#ffffff" : "#ddffffff"; font.pixelSize: 12; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
                }
            }
            Shortcut {
                sequence: "Ctrl+F"
                enabled: !root.showSettings && !albumDetailOverlay.visible && !artistDetailOverlay.visible && !infoOverlay.visible && !ctxMenu.visible
                onActivated: {
                    if (root.showLyrics) root.showLyrics = false
                    root.viewIndex = 0
                    searchField.forceActiveFocus()
                    searchField.selectAll()
                }
            }
            Shortcut { sequence: "Escape"; onActivated: root.closeTopmost() }

            // 专辑/艺人/歌词页的固定高度页头（与工具栏同高，避免切换时内容上跳 46px）
            RowLayout {
                Layout.fillWidth: true; Layout.leftMargin: 22; Layout.rightMargin: 22; Layout.topMargin: 12
                Layout.preferredHeight: 34
                visible: root.showLyrics || root.viewIndex !== 0
                Text {
                    text: root.showLyrics ? "歌词"
                        : (root.viewIndex === 1 ? "专辑 · " + root.albums.length + " 张"
                                               : "艺人 · " + root.artists.length + " 位")
                    color: "#ddffffff"; font.pixelSize: 13; font.bold: true
                }
                Item { Layout.fillWidth: true }
                Text {
                    visible: !root.showLyrics
                    text: root.viewIndex === 1 ? "滚动滚轮或点两侧封面切换" : "点击头像查看艺人专辑"
                    color: "#99ffffff"; font.pixelSize: 12
                }
            }

            // 内容区
            Rectangle {
                id: contentArea
                Layout.fillWidth: true; Layout.fillHeight: true
                Layout.leftMargin: 12; Layout.rightMargin: 12; Layout.bottomMargin: 8
                color: "transparent"
                onYChanged: root.syncBarBlur()
                onHeightChanged: root.syncBarBlur()
                onWidthChanged: root.syncBarBlur()

                // 歌词面板
                ListView {
                    id: lyricView
                    anchors.fill: parent
                    visible: root.showLyrics
                    model: root.lyrics
                    spacing: 12
                    currentIndex: root.currentLine
                    highlightRangeMode: ListView.StrictlyEnforceRange
                    preferredHighlightBegin: 0.4
                    preferredHighlightEnd: 0.6
                    delegate: Text {
                        width: lyricView.width
                        text: modelData.text
                        horizontalAlignment: Text.AlignHCenter
                        color: index === root.currentLine ? "#ffffffff" : "#99ffffff"
                        font.pixelSize: index === root.currentLine ? 22 : 16
                        font.bold: index === root.currentLine
                        Behavior on color { ColorAnimation { duration: 200 } }
                    }
                }

                // 歌曲列表
                ListView {
                    id: songView
                    anchors.fill: parent
                    visible: !root.showLyrics && root.viewIndex === 0
                    clip: true
                    model: filteredList
                    footer: Item { width: songView.width; height: 78 }
                    section.property: root.grouped ? "initial" : ""
                    section.criteria: ViewSection.FullString
                    section.delegate: Item {
                        width: songView.width; height: 30
                        Text {
                            anchors.left: parent.left; anchors.leftMargin: 10
                            anchors.bottom: parent.bottom; anchors.bottomMargin: 4
                            text: section
                            color: "#9b86ff"; font.pixelSize: 13; font.bold: true
                        }
                    }
                    // 右侧竖直滚动条（一直显示，可拖动，方便快速翻找/切歌）
                    ScrollBar.vertical: ScrollBar {
                        id: songScroll
                        policy: ScrollBar.AlwaysOn
                        width: 10
                        hoverEnabled: true
                        background: Rectangle {
                            implicitWidth: 10; radius: 5
                            color: songScroll.hovered ? "#22ffffff" : "#14ffffff"
                            Behavior on color { ColorAnimation { duration: 140 } }
                        }
                        contentItem: Rectangle {
                            implicitWidth: songScroll.hovered ? 8 : 6
                            implicitHeight: 40
                            radius: 3
                            color: songScroll.pressed ? "#cc9b86ff" : (songScroll.hovered ? "#9f9b86ff" : "#7a9b86ff")
                            Behavior on color { ColorAnimation { duration: 120 } }
                            Behavior on implicitWidth { NumberAnimation { duration: 140 } }
                        }
                    }
                    delegate: Rectangle {
                        id: rowItem
                        width: songView.width; height: 46; radius: 8
                        color: modelData.index === root.st.index ? "#22ffffff" : (mouseArea.containsMouse ? "#14ffffff" : "transparent")
                        Behavior on color { ColorAnimation { duration: 120 } }
                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 10
                            spacing: 10
                            // 封面缩略图
                            Rectangle {
                                width: 36; height: 36; radius: 6
                                color: "#20ffffff"
                                clip: true
                                Image {
                                    anchors.fill: parent
                                    source: backend.coverThumb(modelData.index)
                                    fillMode: Image.PreserveAspectCrop
                                    sourceSize: Qt.size(72, 72)
                                    smooth: true
                                    asynchronous: true
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 1
                                RowLayout {
                                    Layout.fillWidth: true; spacing: 6
                                    Text {
                                        text: modelData.title
                                        color: modelData.index === root.st.index ? "#cdb6ff" : "white"
                                        font.pixelSize: 13; elide: Text.ElideRight; Layout.fillWidth: true
                                    }
                                    // 音质/格式徽章
                                    Rectangle {
                                        visible: modelData.format !== ""
                                        radius: 8; height: 15
                                        width: rowFmtBadge.implicitWidth + 12
                                        color: "#1affffff"; border.color: "#22ffffff"
                                        Text { id: rowFmtBadge; text: modelData.format; color: "#99ffffff"; font.pixelSize: 10; anchors.centerIn: parent }
                                    }
                                }
                                Text { text: modelData.artist; color: "#99ffffff"; font.pixelSize: 11; elide: Text.ElideRight; Layout.fillWidth: true }
                            }
                            // 专辑列
                            Text { text: modelData.album; color: "#99ffffff"; font.pixelSize: 11; elide: Text.ElideRight; Layout.preferredWidth: 170 }
                            // 正在播放这一行的小进度条（始终占位，非播放行淡出）
                            Rectangle {
                                Layout.preferredWidth: 60; Layout.preferredHeight: 4
                                radius: 2
                                color: "#33ffffff"
                                opacity: modelData.index === root.st.index ? 1 : 0
                                Behavior on opacity { NumberAnimation { duration: 160 } }
                                Rectangle {
                                    height: parent.height; radius: 2; color: "#9b86ff"
                                    width: parent.width * Math.min(1, Math.max(0, (root.st.position || 0) / Math.max(1, root.st.duration || 1)))
                                }
                            }
                            // 悬停播放按钮（淡入）
                            Item {
                                Layout.preferredWidth: 24; Layout.preferredHeight: 24
                                Rectangle {
                                    anchors.fill: parent; radius: 12; color: "#7d5cf0"
                                    opacity: (mouseArea.containsMouse && modelData.index !== root.st.index) ? 1 : 0
                                    Behavior on opacity { NumberAnimation { duration: 140 } }
                                    Icon { anchors.centerIn: parent; kind: "play"; color: "white"; width: 14; height: 14 }
                                }
                            }
                            Text { text: fmt(modelData.duration); color: "#99ffffff"; font.pixelSize: 12 }
                        }
                        MouseArea {
                            id: mouseArea
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            cursorShape: Qt.PointingHandCursor
                            onClicked: function(mouse) {
                                if (mouse.button === Qt.LeftButton) {
                                    // 点击最左侧封面缩略图 → 打开对应专辑详情
                                    if (mouse.x < 46) {
                                        var alb = root.findAlbum(modelData.artist, modelData.album)
                                        if (alb) root.openAlbum(alb)
                                    } else {
                                        backend.play(modelData.index)
                                    }
                                }
                            }
                            onPressed: function(mouse) {
                                if (mouse.button === Qt.RightButton) {
                                    var g = rowItem.mapToItem(null, mouse.x, mouse.y)
                                    ctxMenu.show(g.x, g.y, modelData.index)
                                }
                            }
                        }
                    }
                }

                // 专辑视图（Cover Flow 3D 轮播）
                Item {
                    id: albumView
                    anchors.fill: parent
                    visible: !root.showLyrics && root.viewIndex === 1

                    CoverFlow {
                        id: coverflow
                        anchors.fill: parent
                        anchors.leftMargin: 40
                        anchors.rightMargin: 40
                        anchors.topMargin: 6
                        anchors.bottomMargin: 70
                        model: root.albums
                        onItemClicked: function(idx, album) { root.openAlbum(album) }
                    }

                    RoundButton {
                        id: cfPrev
                        anchors.left: parent.left; anchors.leftMargin: 6; anchors.verticalCenter: coverflow.verticalCenter; anchors.verticalCenterOffset: -48
                        implicitWidth: 36; implicitHeight: 36
                        hoverEnabled: true
                        scale: pressed ? 0.9 : 1.0
                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                        onClicked: coverflow.nudge(-1)
                        background: Rectangle { radius: 18; color: cfPrev.hovered ? "#22ffffff" : "#12ffffff"; Behavior on color { ColorAnimation { duration: 120 } } }
                        contentItem: Icon { kind: "prev"; color: "#dcdcff" }
                    }
                    RoundButton {
                        id: cfNext
                        anchors.right: parent.right; anchors.rightMargin: 6; anchors.verticalCenter: coverflow.verticalCenter; anchors.verticalCenterOffset: -48
                        implicitWidth: 36; implicitHeight: 36
                        hoverEnabled: true
                        scale: pressed ? 0.9 : 1.0
                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                        onClicked: coverflow.nudge(1)
                        background: Rectangle { radius: 18; color: cfNext.hovered ? "#22ffffff" : "#12ffffff"; Behavior on color { ColorAnimation { duration: 120 } } }
                        contentItem: Icon { kind: "next"; color: "#dcdcff" }
                    }
                }

                // 专辑详情弹窗（挂到窗口根级，避免被底部栏压住）
                Rectangle {
                    id: albumDetailOverlay
                    parent: root.contentItem
                    anchors.fill: parent
                    color: "#990c0e13"
                    visible: false
                    z: 230
                    MouseArea {
                        anchors.fill: parent
                        onClicked: root.closeAlbum()
                        onWheel: function(w) { w.accepted = true }
                    }
                    Rectangle {
                        id: albumDetailPanel
                        anchors.centerIn: parent
                        width: Math.min(720, root.width - 64); height: Math.min(520, root.height - 64); radius: 18
                        // 吞掉面板内点击/滚轮，避免点文字误关闭
                        MouseArea {
                            anchors.fill: parent
                            acceptedButtons: Qt.AllButtons
                            onWheel: function(w) { w.accepted = true }
                            onClicked: function(m) { m.accepted = true }
                        }
                        color: "#f0222630"; border.color: "#33ffffff"
                        opacity: 0
                        Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                        scale: 0.95
                        Behavior on scale { NumberAnimation { duration: 190; easing.type: Easing.OutCubic } }
                        RowLayout {
                            anchors.fill: parent; anchors.margins: 22; spacing: 22
                            Column {
                                width: 240
                                Item {
                                    width: 220; height: 220
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    Rectangle {
                                        id: albumCoverCard
                                        anchors.fill: parent
                                        radius: 18; color: "#22ffffff"; border.color: "#2affffff"
                                        clip: true
                                        scale: albumCoverMouse.containsMouse ? 1.05 : 1.0
                                        Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                        transform: [
                                            Rotation { origin.x: 110; origin.y: 110; axis: Qt.vector3d(0, 1, 0); angle: albumCoverMouse.containsMouse ? (albumCoverMouse.mx - 0.5) * 24 : 0; Behavior on angle { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } } },
                                            Rotation { origin.x: 110; origin.y: 110; axis: Qt.vector3d(1, 0, 0); angle: albumCoverMouse.containsMouse ? (0.5 - albumCoverMouse.my) * 24 : 0; Behavior on angle { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } } }
                                        ]
                                        Image {
                                            anchors.fill: parent
                                            source: backend.coverRoundedData(root.albumDetail.index || 0, 440)
                                            fillMode: Image.PreserveAspectCrop
                                            smooth: true
                                        }
                                        Rectangle {
                                            anchors.fill: parent; radius: 18
                                            opacity: albumCoverMouse.containsMouse ? 0.5 : 0
                                            Behavior on opacity { NumberAnimation { duration: 200 } }
                                            rotation: (albumCoverMouse.mx - 0.5) * 40
                                            gradient: Gradient {
                                                GradientStop { position: 0.0; color: "transparent" }
                                                GradientStop { position: 0.42; color: "#24ffffff" }
                                                GradientStop { position: 1.0; color: "transparent" }
                                            }
                                        }
                                    }
                                    MouseArea {
                                        id: albumCoverMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        property real mx: 0.5
                                        property real my: 0.5
                                        onPositionChanged: function(mouse) { mx = mouse.x / width; my = mouse.y / height }
                                    }
                                }
                                Text { width: 220; text: root.albumDetail.name || ""; color: "white"; font.pixelSize: 18; font.bold: true; elide: Text.ElideRight; topPadding: 12; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap }
                                Text { width: 220; text: (root.albumDetail.artist || "") + " · " + (root.albumDetail.count || 0) + " 首"; color: "#aaffffff"; font.pixelSize: 12; topPadding: 4; horizontalAlignment: Text.AlignHCenter }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true; Layout.fillHeight: true
                                RowLayout {
                                    Layout.fillWidth: true
                                    Text { text: "专辑曲目"; color: "white"; font.pixelSize: 15; font.bold: true }
                                    Item { Layout.fillWidth: true }
                                    Button {
                                        id: playAllBtn
                                        text: "▶ 播放全部"; implicitHeight: 30; hoverEnabled: true
                                        scale: pressed ? 0.95 : 1.0
                                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                                        onClicked: { if (root.albumTracks.length) backend.play(root.albumTracks[0].index) }
                                        background: Rectangle { radius: 9; color: playAllBtn.hovered ? "#8b6cff" : "#7d5cf0"; Behavior on color { ColorAnimation { duration: 120 } } }
                                        contentItem: Text { text: parent.text; color: "white"; font.pixelSize: 12; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
                                    }
                                    Button {
                                        id: albumCloseBtn
                                        implicitWidth: 28; implicitHeight: 28; hoverEnabled: true
                                        onClicked: root.closeAlbum()
                                        background: Rectangle { radius: 6; color: albumCloseBtn.hovered ? "#22ffffff" : "transparent"; Behavior on color { ColorAnimation { duration: 120 } } }
                                        contentItem: Icon { kind: "close"; color: "#ccffffff" }
                                    }
                                }
                                ListView {
                                    id: albumTrackView
                                    Layout.fillWidth: true; Layout.fillHeight: true
                                    clip: true
                                    model: root.albumTracks
                                    delegate: Rectangle {
                                        width: albumTrackView.width; height: 40; radius: 8
                                        color: atRow.containsMouse ? "#22ffffff" : "transparent"
                                        Behavior on color { ColorAnimation { duration: 120 } }
                                        RowLayout {
                                            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
                                            Text { text: (index + 1); color: "#99ffffff"; font.pixelSize: 12; Layout.preferredWidth: 26 }
                                            Text { text: modelData.title; color: "white"; font.pixelSize: 13; Layout.fillWidth: true; elide: Text.ElideRight }
                                            Text { text: fmt(modelData.duration); color: "#99ffffff"; font.pixelSize: 12 }
                                        }
                                        MouseArea { id: atRow; anchors.fill: parent; hoverEnabled: true; onClicked: backend.play(modelData.index) }
                                    }
                                }
                            }
                        }
                    }
                }

                // 艺人视图（圆形头像网格）
                Item {
                    id: artistView
                    anchors.fill: parent
                    visible: !root.showLyrics && root.viewIndex === 2
                    GridView {
                        id: artistGrid
                        anchors.fill: parent
                        anchors.margins: 6
                        cellWidth: 150; cellHeight: 132
                        clip: true
                        footer: Item { width: artistGrid.width; height: 78 }
                        model: root.artists
                        ScrollBar.vertical: ScrollBar {
                            policy: ScrollBar.AsNeeded
                            width: 10
                            contentItem: Rectangle { radius: 3; color: "#7a9b86ff" }
                        }
                        delegate: Item {
                            id: artistCell
                            width: 142; height: 124
                            property string avatar: backend.coverCircle(modelData.index, 160)
                            Column {
                                anchors.centerIn: parent
                                spacing: 7
                                scale: artistMa.containsMouse ? 1.06 : 1.0
                                Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                                Rectangle {
                                    width: 78; height: 78; radius: 39
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    color: "#1affffff"; border.color: "#2affffff"
                                    Image {
                                        anchors.fill: parent
                                        source: avatar
                                        fillMode: Image.PreserveAspectCrop
                                        smooth: true; asynchronous: true
                                    }
                                    Text {
                                        anchors.centerIn: parent
                                        text: modelData.name ? modelData.name[0] : "?"
                                        color: "#99ffffff"; font.pixelSize: 30; font.bold: true
                                        visible: avatar === ""
                                    }
                                }
                                Text {
                                    width: 134
                                    text: modelData.name
                                    color: "white"; font.pixelSize: 12
                                    elide: Text.ElideRight; horizontalAlignment: Text.AlignHCenter
                                }
                                Text {
                                    text: modelData.count + " 首"
                                    color: "#99ffffff"; font.pixelSize: 10
                                    horizontalAlignment: Text.AlignHCenter
                                }
                            }
                            MouseArea {
                                id: artistMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.openArtist(modelData)
                            }
                        }
                    }
                }

                // 艺人详情弹窗
                Rectangle {
                    id: artistDetailOverlay
                    parent: root.contentItem
                    anchors.fill: parent
                    color: "#990c0e13"
                    visible: false
                    z: 231
                    MouseArea {
                        anchors.fill: parent
                        onClicked: root.closeArtist()
                        onWheel: function(w) { w.accepted = true }
                    }
                    Rectangle {
                        id: artistPanel
                        anchors.centerIn: parent
                        width: Math.min(640, root.width - 64); height: Math.min(500, root.height - 64); radius: 18
                        color: "#f0222630"; border.color: "#33ffffff"
                        MouseArea {
                            anchors.fill: parent
                            acceptedButtons: Qt.AllButtons
                            onWheel: function(w) { w.accepted = true }
                            onClicked: function(m) { m.accepted = true }
                        }
                        opacity: 0
                        Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                        scale: 0.95
                        Behavior on scale { NumberAnimation { duration: 190; easing.type: Easing.OutCubic } }
                        property string av: backend.coverCircle(root.artistDetail.index || 0, 320)
                        RowLayout {
                            anchors.fill: parent; anchors.margins: 24; spacing: 24
                            Column {
                                width: 200
                                Rectangle {
                                    width: 150; height: 150; radius: 75
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    color: "#1affffff"; border.color: "#2affffff"
                                    Image {
                                        anchors.fill: parent
                                        source: artistPanel.av
                                        fillMode: Image.PreserveAspectCrop
                                        smooth: true
                                    }
                                    Text {
                                        anchors.centerIn: parent
                                        text: root.artistDetail.name ? root.artistDetail.name[0] : "?"
                                        color: "#99ffffff"; font.pixelSize: 52; font.bold: true
                                        visible: artistPanel.av === ""
                                    }
                                }
                                Text { width: 200; text: root.artistDetail.name || ""; color: "white"; font.pixelSize: 20; font.bold: true; elide: Text.ElideRight; horizontalAlignment: Text.AlignHCenter; topPadding: 12 }
                                Text { width: 200; text: (root.artistDetail.count || 0) + " 首 · " + root.artistAlbums.length + " 张专辑"; color: "#aaffffff"; font.pixelSize: 12; horizontalAlignment: Text.AlignHCenter; topPadding: 4 }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true; Layout.fillHeight: true
                                RowLayout {
                                    Layout.fillWidth: true
                                    Text { text: "专辑"; color: "white"; font.pixelSize: 15; font.bold: true }
                                    Item { Layout.fillWidth: true }
                                    Button {
                                        id: artistCloseBtn
                                        implicitWidth: 28; implicitHeight: 28; hoverEnabled: true
                                        onClicked: root.closeArtist()
                                        background: Rectangle { radius: 6; color: artistCloseBtn.hovered ? "#22ffffff" : "transparent"; Behavior on color { ColorAnimation { duration: 120 } } }
                                        contentItem: Icon { kind: "close"; color: "#ccffffff" }
                                    }
                                }
                                GridView {
                                    id: artistAlbumsView
                                    Layout.fillWidth: true; Layout.fillHeight: true
                                    cellWidth: 130; cellHeight: 150
                                    clip: true
                                    model: root.artistAlbums
                                    delegate: Item {
                                        width: 122; height: 142
                                        Column {
                                            anchors.centerIn: parent
                                            spacing: 6
                                            Rectangle {
                                                width: 96; height: 96; radius: 12
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                color: "#22ffffff"
                                                Image {
                                                    anchors.fill: parent
                                                    source: backend.coverRoundedData(modelData.index, 200)
                                                    fillMode: Image.PreserveAspectCrop
                                                    smooth: true; asynchronous: true
                                                }
                                            }
                                            Text { width: 116; text: modelData.name; color: "white"; font.pixelSize: 11; elide: Text.ElideRight; horizontalAlignment: Text.AlignHCenter }
                                            Text { text: modelData.count + " 首"; color: "#99ffffff"; font.pixelSize: 10; horizontalAlignment: Text.AlignHCenter }
                                        }
                                        MouseArea {
                                            anchors.fill: parent
                                            hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onClicked: root.openAlbum(modelData)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

            }
        }
    }

    // ---------- 底部控制条（悬浮磨砂玻璃胶囊：真模糊 + 圆角 mask，居中不压侧栏） ----------
    Rectangle {
        id: bottombar
        anchors.bottom: parent.bottom; anchors.horizontalCenter: parent.horizontalCenter
        anchors.horizontalCenterOffset: 95   // 侧栏宽 190 的一半，让胶囊在主内容区居中
        anchors.bottomMargin: 12
        width: Math.min(720, parent.width - 230)
        height: 58
        radius: 22
        z: 10
        color: "transparent"

        // 截取内容区对应区域的快照
        ShaderEffectSource {
            id: barBackSource
            anchors.fill: parent
            sourceItem: contentArea
            sourceRect: Qt.rect(0, 0, bottombar.width, bottombar.height)
            live: true
            visible: false
        }
        // 圆角遮罩（把模糊裁成胶囊圆角）
        ShaderEffectSource {
            id: barMaskSource
            sourceItem: barMask
            width: bottombar.width; height: bottombar.height
            visible: false
        }
        Rectangle {
            id: barMask
            width: bottombar.width; height: bottombar.height
            radius: bottombar.radius
            color: "white"
            visible: false
        }
        // 模糊层（圆角 mask + 适中强度，避免光晕）
        MultiEffect {
            anchors.fill: parent
            source: barBackSource
            maskEnabled: true
            maskSource: barMaskSource
            maskThresholdMin: 0.5
            blurEnabled: true
            blurMax: 30
            blur: 0.85
            autoPaddingEnabled: false
        }
        // 近乎不透明的深色底（保证可读性，完全遮住后面文字；叠在模糊之上仍保留一点玻璃质感）
        Rectangle {
            anchors.fill: parent
            radius: bottombar.radius
            color: "#f210141e"
        }
        border.color: "#22ffffff"
        // 吞掉胶囊空白处的点击/滚轮/悬停，避免穿透到下面内容（含列表行 hover 高亮）
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            hoverEnabled: true
            onWheel: function(w) { w.accepted = true }
            onPressed: function(m) { m.accepted = true }
            onReleased: function(m) { m.accepted = true }
            onClicked: function(m) { m.accepted = true }
        }
        RowLayout {
            anchors.fill: parent; anchors.leftMargin: 18; anchors.rightMargin: 18
            spacing: 10

            // 控制按钮
            RoundButton {
                id: btnPrev
                implicitWidth: 34; implicitHeight: 34
                hoverEnabled: true
                scale: pressed ? 0.88 : 1.0
                Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                onClicked: backend.prev()
                background: Rectangle { radius: width / 2; color: btnPrev.hovered ? "#20ffffff" : "#12ffffff"; Behavior on color { ColorAnimation { duration: 140 } } }
                contentItem: Icon { kind: "prev"; color: "#dcdcff" }
            }
            RoundButton {
                id: btnPlay
                implicitWidth: 40; implicitHeight: 40
                hoverEnabled: true
                scale: pressed ? 0.9 : 1.0
                Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                onClicked: {
                    if (root.st.state === "playing" || root.st.state === "paused") backend.toggle()
                    else if (root.list.length > 0) backend.play(0)
                    else root.showError("曲库为空，请先添加歌曲")
                }
                background: Rectangle { radius: width / 2; color: btnPlay.hovered ? "#8b6cff" : "#7d5cf0"; border.color: btnPlay.hovered ? "#667d5cf0" : "#337d5cf0"; border.width: 1.5; Behavior on color { ColorAnimation { duration: 140 } } }
                contentItem: Icon { kind: root.st.state === "playing" ? "pause" : "play"; color: "#ffffff" }
            }
            RoundButton {
                id: btnNext
                implicitWidth: 34; implicitHeight: 34
                hoverEnabled: true
                scale: pressed ? 0.88 : 1.0
                Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                onClicked: backend.next()
                background: Rectangle { radius: width / 2; color: btnNext.hovered ? "#20ffffff" : "#12ffffff"; Behavior on color { ColorAnimation { duration: 140 } } }
                contentItem: Icon { kind: "next"; color: "#dcdcff" }
            }

            // 进度
            Text { id: timeCurrent; text: fmt(root.st.position || 0); color: "#aaffffff"; font.pixelSize: 12 }
            Slider {
                id: progressSlider
                Layout.fillWidth: true
                implicitHeight: 24
                from: 0; to: Math.max(1, root.st.duration || 1)
                property bool dragMoved: false
                onMoved: { dragMoved = true; timeCurrent.text = fmt(value) }
                // 拖动中只更新界面，松手才真正 seek（避免每移动一步就重启 ffmpeg 造成卡顿）
                onPressedChanged: if (!pressed) { if (dragMoved) backend.seek(value); dragMoved = false }
                background: Rectangle {
                    x: progressSlider.leftPadding
                    y: progressSlider.topPadding + progressSlider.availableHeight / 2 - height / 2
                    width: progressSlider.availableWidth
                    height: 4
                    radius: 2
                    color: "#2affffff"
                    Rectangle {
                        width: progressSlider.visualPosition * parent.width
                        height: parent.height
                        radius: 2
                        color: "#9b86ff"
                    }
                }
                handle: Rectangle {
                    x: progressSlider.leftPadding + progressSlider.visualPosition * (progressSlider.availableWidth - width)
                    y: progressSlider.topPadding + (progressSlider.availableHeight - height) / 2
                    width: 12; height: 12; radius: 6; color: "white"
                    transformOrigin: Item.Center
                    scale: progressSlider.pressed ? 1.45 : 1.0
                    Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.OutBack } }
                }
            }
            Text { id: timeTotal; text: fmt(root.st.duration || 0); color: "#aaffffff"; font.pixelSize: 12 }

            // 模式 / 静音 / 音量
            RoundButton {
                id: btnMode
                implicitWidth: 32; implicitHeight: 32
                hoverEnabled: true
                scale: pressed ? 0.88 : 1.0
                Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                onClicked: backend.cycleMode()
                background: Rectangle { radius: width / 2; color: btnMode.hovered ? "#20ffffff" : "#12ffffff"; Behavior on color { ColorAnimation { duration: 140 } } }
                contentItem: Icon { kind: root.modeIcon(); color: "#dcdcff" }
            }
            RoundButton {
                id: btnMute
                implicitWidth: 32; implicitHeight: 32
                hoverEnabled: true
                scale: pressed ? 0.88 : 1.0
                Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                onClicked: backend.toggleMute()
                background: Rectangle { radius: width / 2; color: btnMute.hovered ? "#20ffffff" : "#12ffffff"; Behavior on color { ColorAnimation { duration: 140 } } }
                contentItem: Icon { kind: root.st.muted ? "muted" : "volume"; color: "#dcdcff" }
            }
            Slider {
                id: volumeSlider
                from: 0; to: 1
                implicitHeight: 24
                onMoved: backend.setVolume(value)
                onPressedChanged: if (!pressed) backend.flushConfig()
                Layout.preferredWidth: 80
                background: Rectangle {
                    x: volumeSlider.leftPadding
                    y: volumeSlider.topPadding + volumeSlider.availableHeight / 2 - height / 2
                    width: volumeSlider.availableWidth
                    height: 4
                    radius: 2
                    color: "#2affffff"
                    Rectangle {
                        width: volumeSlider.visualPosition * parent.width
                        height: parent.height
                        radius: 2
                        color: "#9b86ff"
                    }
                }
                handle: Rectangle {
                    x: volumeSlider.leftPadding + volumeSlider.visualPosition * (volumeSlider.availableWidth - width)
                    y: volumeSlider.topPadding + (volumeSlider.availableHeight - height) / 2
                    width: 12; height: 12; radius: 6; color: "white"
                    transformOrigin: Item.Center
                    scale: volumeSlider.pressed ? 1.45 : 1.0
                    Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.OutBack } }
                }
            }

            // 音质
            Combo {
                id: qualityCombo
                comboWidth: 96
                model: ["auto", "44100", "48000", "96000", "192000", "384000"]
                currentIndex: model.indexOf(root.quality)
                onActivated: backend.setQuality(currentText)
            }
            RoundButton {
                id: btnImmersive
                implicitWidth: 32; implicitHeight: 32
                hoverEnabled: true
                scale: pressed ? 0.88 : 1.0
                Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                onClicked: root.showImmersive = true
                background: Rectangle { radius: 16; color: btnImmersive.hovered ? "#22ffffff" : "#12ffffff"; Behavior on color { ColorAnimation { duration: 140 } } }
                contentItem: Icon { kind: "expand"; color: "#dcdcff" }
            }
        }
    }

    // ---------- 设置面板 ----------
    Rectangle {
        id: settingsBackdrop
        anchors.fill: parent
        color: "#990c0e13"
        visible: false
        z: 235
        opacity: 0
        Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
        MouseArea {
            anchors.fill: parent
            onClicked: root.showSettings = false
            onWheel: function(wheel) { wheel.accepted = true }
        }
        Rectangle {
            id: settingsShadow
            anchors.centerIn: parent
            anchors.verticalCenterOffset: 8
            width: Math.min(480, root.width - 64); height: Math.min(640, root.height - 64); radius: 18
            color: "#40000000"
        }
        Rectangle {
            id: settingsPanel
            anchors.centerIn: parent
            width: Math.min(480, root.width - 64); height: Math.min(640, root.height - 64); radius: 18
            color: "#f0222630"; border.color: "#33ffffff"
            opacity: 0
            Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
            scale: 0.96
            Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
            // 吞掉面板空白处的鼠标事件，防止点穿到下面的歌曲列表；滚轮也一并拦住
            MouseArea {
                anchors.fill: parent
                onWheel: function(wheel) { wheel.accepted = true }
            }
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 18
                spacing: 14
                RowLayout {
                    Layout.fillWidth: true
                    Text { text: "设置"; color: "white"; font.pixelSize: 16; font.bold: true }
                    Item { Layout.fillWidth: true }
                    Button {
                        id: settingsCloseBtn
                        implicitWidth: 28; implicitHeight: 28
                        hoverEnabled: true
                        onClicked: root.showSettings = false
                        background: Rectangle { radius: 6; color: settingsCloseBtn.hovered ? "#22ffffff" : "transparent"; Behavior on color { ColorAnimation { duration: 120 } } }
                        contentItem: Icon { kind: "close"; color: "#ccffffff" }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Text { text: "均衡器 (Hz)"; color: "#aaffffff"; font.pixelSize: 12 }
                    Item { Layout.fillWidth: true }
                    Toggle { id: eqToggle; checked: root.st.eq_enabled !== false; onToggled: backend.setEqEnabled(checked) }
                }
                Row {
                    Layout.fillWidth: true; Layout.preferredHeight: 130
                    spacing: 6
                    Repeater {
                        model: 10
                        delegate: Column {
                            width: (settingsPanel.width - 36 - 54) / 10
                            spacing: 4
                            Slider {
                                id: eqSlider
                                from: -12; to: 12
                                value: root.eqGains[index] !== undefined ? root.eqGains[index] : 0
                                orientation: Qt.Vertical
                                width: 18; height: 100
                                onMoved: backend.setEq(index, value)
                                onPressedChanged: if (!pressed) backend.flushConfig()
                                background: Rectangle {
                                    x: eqSlider.leftPadding + (eqSlider.availableWidth - width) / 2
                                    y: eqSlider.topPadding
                                    width: 4
                                    height: eqSlider.availableHeight
                                    radius: 2
                                    color: "#2affffff"
                                }
                                handle: Rectangle {
                                    x: eqSlider.leftPadding + (eqSlider.availableWidth - width) / 2
                                    y: eqSlider.topPadding + eqSlider.visualPosition * (eqSlider.availableHeight - height)
                                    width: 12; height: 12; radius: 6; color: "white"
                                    transformOrigin: Item.Center
                                    scale: eqSlider.pressed ? 1.5 : 1.0
                                    Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.OutBack } }
                                }
                            }
                            Text { text: [31,62,125,250,500,1000,2000,4000,8000,16000][index]; color: "#99ffffff"; font.pixelSize: 10; anchors.horizontalCenter: parent.horizontalCenter }
                        }
                    }
                }
                RowLayout { spacing: 10
                    Button {
                        id: preFlat
                        text: "平直"; implicitHeight: 30; hoverEnabled: true
                        scale: pressed ? 0.92 : 1.0
                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                        onClicked: { var g = [0,0,0,0,0,0,0,0,0,0]; root.eqGains = g; backend.setEqAll(g); backend.flushConfig() }
                        background: Rectangle { radius: 8; color: preFlat.hovered ? "#22ffffff" : "#1affffff"; border.color: "#22ffffff"; Behavior on color { ColorAnimation { duration: 120 } } }
                        contentItem: Text { text: preFlat.text; color: "#ddffffff"; font.pixelSize: 12; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
                    }
                    Button {
                        id: preRock
                        text: "摇滚"; implicitHeight: 30; hoverEnabled: true
                        scale: pressed ? 0.92 : 1.0
                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                        onClicked: { var g = [5,3,-1,-2,2,3,3,2,2,3]; root.eqGains = g; backend.setEqAll(g); backend.flushConfig() }
                        background: Rectangle { radius: 8; color: preRock.hovered ? "#22ffffff" : "#1affffff"; border.color: "#22ffffff"; Behavior on color { ColorAnimation { duration: 120 } } }
                        contentItem: Text { text: preRock.text; color: "#ddffffff"; font.pixelSize: 12; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
                    }
                    Button {
                        id: prePop
                        text: "流行"; implicitHeight: 30; hoverEnabled: true
                        scale: pressed ? 0.92 : 1.0
                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                        onClicked: { var g = [-1,1,3,4,3,0,-1,-1,0,0]; root.eqGains = g; backend.setEqAll(g); backend.flushConfig() }
                        background: Rectangle { radius: 8; color: prePop.hovered ? "#22ffffff" : "#1affffff"; border.color: "#22ffffff"; Behavior on color { ColorAnimation { duration: 120 } } }
                        contentItem: Text { text: prePop.text; color: "#ddffffff"; font.pixelSize: 12; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
                    }
                    Button {
                        id: preBass
                        text: "低音"; implicitHeight: 30; hoverEnabled: true
                        scale: pressed ? 0.92 : 1.0
                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                        onClicked: { var g = [6,5,3,1,0,0,-1,-2,-3,-4]; root.eqGains = g; backend.setEqAll(g); backend.flushConfig() }
                        background: Rectangle { radius: 8; color: preBass.hovered ? "#22ffffff" : "#1affffff"; border.color: "#22ffffff"; Behavior on color { ColorAnimation { duration: 120 } } }
                        contentItem: Text { text: preBass.text; color: "#ddffffff"; font.pixelSize: 12; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
                    }
                }
                RowLayout {
                    Text { text: "ReplayGain 响度均衡"; color: "#aaffffff"; Layout.fillWidth: true }
                    Toggle { checked: root.st.replaygain || false; onToggled: backend.setReplayGain(checked) }
                }
                RowLayout {
                    Text { text: "WASAPI 独占 (bit-perfect)"; color: "#aaffffff"; Layout.fillWidth: true }
                    Toggle { checked: root.st.exclusive || false; onToggled: backend.setExclusive(checked) }
                }
                RowLayout {
                    Text { text: "输出设备"; color: "#aaffffff"; Layout.fillWidth: true }
                    Combo {
                        id: deviceCombo
                        fillWidth: true
                        model: deviceNames()
                        onActivated: backend.setDevice(root.devices[currentIndex].id)
                    }
                }
                RowLayout {
                    Text { text: "玻璃强度"; color: "#aaffffff"; Layout.fillWidth: true }
                    Slider {
                        id: glassSlider
                        Layout.fillWidth: true
                        implicitHeight: 24
                        from: 0; to: 100
                        value: root.glassIntensity
                        onMoved: root.glassIntensity = value
                        onPressedChanged: if (!pressed) backend.setGlass(value)
                        background: Rectangle {
                            x: glassSlider.leftPadding
                            y: glassSlider.topPadding + glassSlider.availableHeight / 2 - height / 2
                            width: glassSlider.availableWidth
                            height: 4
                            radius: 2
                            color: "#2affffff"
                            Rectangle {
                                width: glassSlider.visualPosition * parent.width
                                height: parent.height
                                radius: 2
                                color: "#9b86ff"
                            }
                        }
                        handle: Rectangle {
                            x: glassSlider.leftPadding + glassSlider.visualPosition * (glassSlider.availableWidth - width)
                            y: glassSlider.topPadding + (glassSlider.availableHeight - height) / 2
                            width: 12; height: 12; radius: 6; color: "white"
                            transformOrigin: Item.Center
                            scale: glassSlider.pressed ? 1.45 : 1.0
                            Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.OutBack } }
                        }
                    }
                }
                RowLayout {
                    Text { text: "壁纸"; color: "#aaffffff"; Layout.fillWidth: true }
                    Button {
                        text: root.wallpaperUrl === "" ? "选择图片" : "清除壁纸"
                        onClicked: { if (root.wallpaperUrl === "") wallpaperDialog.open(); else { root.wallpaperUrl = ""; backend.setWallpaper("") } }
                        background: Rectangle { radius: 8; color: "#1affffff"; border.color: "#22ffffff" }
                        contentItem: Text { text: parent.text; color: "white"; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
                    }
                }
            }
        }
    }

    // ---------- 文件对话框 ----------
    FolderDialog {
        id: folderDialog
        onAccepted: backend.addFolder(urlToPath(selectedFolder))
    }
    FileDialog {
        id: fileDialog
        fileMode: FileDialog.OpenFiles
        nameFilters: ["音频文件 (*.mp3 *.flac *.wav *.ogg *.opus *.oga *.aac *.m4a *.mp4 *.alac *.ape *.dsf *.dff *.wma *.aiff *.aif *.caf)"]
        onAccepted: {
            var paths = []
            for (var i = 0; i < selectedFiles.length; i++)
                paths.push(urlToPath(selectedFiles[i]))
            backend.addPaths(paths)
        }
    }
    FileDialog {
        id: wallpaperDialog
        fileMode: FileDialog.OpenFile
        nameFilters: ["图片 (*.png *.jpg *.jpeg *.webp *.bmp)"]
        onAccepted: {
            var p = urlToPath(selectedFile)
            root.wallpaperUrl = "file:///" + p
            backend.setWallpaper(p)
        }
    }

    // ---------- 函数 ----------
    function urlToPath(u) {
        var s = String(u)
        if (s.indexOf("file:///") === 0) s = s.substring(8)
        s = decodeURIComponent(s.replace(/\+/g, "%20"))
        return s
    }
    function fmt(sec) {
        sec = Math.max(0, Math.floor(sec || 0))
        var m = Math.floor(sec / 60), s = sec % 60
        return m + ":" + (s < 10 ? "0" + s : s)
    }
    function showError(msg) {
        root.errorText = msg
        errorTimer.restart()
    }
    function modeIcon() {
        var m = root.st.mode || "sequence"
        if (m === "repeat_one") return "repeatOne"
        if (m === "shuffle") return "shuffle"
        return "repeat"
    }
    function deviceNames() {
        var a = []
        for (var i = 0; i < root.devices.length; i++) a.push(root.devices[i].name)
        return a
    }
    function syncDeviceCombo() {
        // 把保存的输出设备回显到下拉框；device 为空表示“系统默认输出”(id -1)
        var dev = root.st.device
        var idx = 0
        for (var i = 0; i < root.devices.length; i++) {
            var id = root.devices[i].id
            if (dev === null || dev === undefined) {
                if (id === -1) { idx = i; break }
            } else if (id === dev) { idx = i; break }
        }
        deviceCombo.currentIndex = idx
    }

    function _cmpStr(a, b) {
        a = (a === undefined || a === null) ? "" : String(a)
        b = (b === undefined || b === null) ? "" : String(b)
        return a.toLowerCase().localeCompare(b.toLowerCase())
    }
    function _yearNum(t) {
        return parseInt(String((t.year === undefined ? "" : t.year)).substring(0, 4)) || 0
    }
    function _initRank(t) {
        var a = t.initial || "#"
        if (a === "#") return 27
        var c = a.charCodeAt(0)
        if (c >= 65 && c <= 90) return c - 65
        return 26
    }
    property var filteredList: {
        var arr = root.list.slice()
        var q = root.search.toLowerCase()
        if (q) arr = arr.filter(function(t) {
            var hay
            if (root.searchScope === 1) hay = t.title
            else if (root.searchScope === 2) hay = t.artist
            else if (root.searchScope === 3) hay = t.album
            else hay = t.title + t.artist + t.album
            return hay.toLowerCase().indexOf(q) >= 0
        })
        if (root.grouped) {
            arr.sort(function(a, b) {
                var ra = root._initRank(a), rb = root._initRank(b)
                if (ra !== rb) return ra - rb
                var r = root._cmpStr(a.title, b.title)
                if (r === 0) r = (a.index || 0) - (b.index || 0)
                return r
            })
            return arr
        }
        var by = root.sortBy
        if (by >= 1) {
            arr.sort(function(a, b) {
                var r
                if (by === 4) {
                    r = (a.duration || 0) - (b.duration || 0)
                } else if (by === 5) {
                    r = root._cmpStr(a.filename, b.filename)
                } else if (by === 6) {
                    r = root._yearNum(a) - root._yearNum(b)
                } else if (by === 7) {
                    r = (a.sample_rate || 0) - (b.sample_rate || 0)
                } else if (by === 8) {
                    r = (a.added_at || 0) - (b.added_at || 0)
                } else if (by === 1) {
                    r = root._cmpStr(a.title, b.title)
                } else if (by === 2) {
                    r = root._cmpStr(a.artist, b.artist)
                    if (r === 0) r = root._cmpStr(a.album, b.album)
                } else {
                    r = root._cmpStr(a.album, b.album)
                    if (r === 0) r = root._cmpStr(a.artist, b.artist)
                }
                if (r === 0) r = root._cmpStr(a.title, b.title)
                if (r === 0) r = (a.index || 0) - (b.index || 0)
                return root.sortDesc ? -r : r
            })
        } else if (root.sortDesc) {
            arr.reverse()
        }
        return arr
    }
    property int viewIndex: 0

    // ---------- 后端信号连接 ----------
    Connections {
        target: backend
        function onStatusChanged(s) {
            root.st = s
            if (!progressSlider.pressed) {
                progressSlider.value = s.position || 0
                timeCurrent.text = fmt(s.position || 0)
            }
            if (!volumeSlider.pressed)
                volumeSlider.value = s.volume !== undefined ? s.volume : 0.8
            if (s.eq)
                root.eqGains = s.eq
            // 歌词当前行
            if (root.lyrics.length > 0) {
                var idx = -1
                for (var i = 0; i < root.lyrics.length; i++) {
                    if (root.lyrics[i].t <= s.position) idx = i; else break
                }
                root.currentLine = idx
            }
        }
        function onTrackChanged(title, artist, album, dur, fmt, rate) {
            // 切歌时不重设 root.list（否则列表会跳回第一行，点歌时还可能点错）
            root.coverUrl = backend.cover(-1)
            root.coverRoundUrl = backend.coverRoundedData(-1, 208)
            root.coverColor = backend.coverColor(-1)
            root.lyrics = backend.lyrics(-1)
            root.currentLine = -1
        }
        function onSpectrumChanged(sp) { root.spectrum = sp }
        function onPlaylistChanged() { refreshLibrary() }
        function onStateChanged(s) {
            if (!root.st) return
            var cp = {}
            for (var k in root.st) cp[k] = root.st[k]
            cp.state = s
            root.st = cp
        }
        function onScanProgress(cur, total) { root.scanCurrent = cur; root.scanTotal = total; root.scanning = true }
        function onScanDone(added) {
            root.scanning = false; root.scanCurrent = 0; root.scanTotal = 0
            refreshLibrary()
        }
        function onErrorOccurred(msg) { root.showError(msg) }
    }

    // ---------- 导入进度条 ----------
    Rectangle {
        anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
        height: 4; visible: root.scanning
        color: "#22ffffff"
        Rectangle {
            height: 4
            width: parent.width * (root.scanTotal > 0 ? root.scanCurrent / root.scanTotal : 0)
            color: "#7d5cf0"
        }
    }
    Text {
        anchors.horizontalCenter: parent.horizontalCenter; anchors.top: parent.top; anchors.topMargin: 58
        visible: root.scanning
        text: "正在导入 " + root.scanCurrent + " / " + root.scanTotal
        color: "#ddffffff"; font.pixelSize: 12
    }

    // ---------- 全屏沉浸式正在播放（Apple Music 桌面风：环境模糊背景 + 大封面 + 侧栏信息/控制） ----------
    Rectangle {
        id: immersiveOverlay
        anchors.fill: parent
        visible: root.showImmersive
        z: 260
        color: root.coverColor
        // 大封面尺寸：横屏按高度自适应，竖屏按宽度自适应
        property int artSize: root.width > root.height ? Math.max(220, Math.min(380, root.height - 250))
                                                       : Math.max(180, Math.min(300, root.width - 100))

        // 环境模糊背景（大封面模糊 + 暗角）
        Item {
            anchors.fill: parent
            opacity: 0.6
            Image {
                id: immBgImg
                anchors.fill: parent
                source: root.coverUrl !== "" ? root.coverUrl : ""
                fillMode: Image.PreserveAspectCrop
                smooth: true
                visible: root.coverUrl !== ""
            }
            MultiEffect {
                anchors.fill: parent
                source: immBgImg
                visible: root.coverUrl !== ""
                blurEnabled: true
                blurMax: 80
                blur: 1.0
                autoPaddingEnabled: true
            }
        }
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0.0; color: "#99000000" }
                GradientStop { position: 0.5; color: "#55000000" }
                GradientStop { position: 1.0; color: "#b0000000" }
            }
        }
        // 进入动画（淡入 + 封面从 0.72 放大，模拟从小封面过渡）
        opacity: 0
        property real enterScale: 0.72
        Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
        onVisibleChanged: {
            if (visible) {
                opacity = 0
                enterScale = 0.72
                Qt.callLater(function() { opacity = 1; enterScale = 1.0 })
                root.wakeImmersive()
            }
        }

        // 大封面：阴影 + 光泽 + 倒影（圆角跟随图片自身圆角，避免双重圆角）
        component ImmArt: Item {
            width: immersiveOverlay.artSize
            height: immersiveOverlay.artSize + immersiveOverlay.artSize * 0.45 + 6
            Rectangle {
                anchors.fill: coverRect
                anchors.topMargin: 12
                radius: immersiveOverlay.artSize / 8
                color: "#4d000000"
            }
            Rectangle {
                id: coverRect
                width: immersiveOverlay.artSize; height: immersiveOverlay.artSize
                radius: immersiveOverlay.artSize / 8
                color: "#22000000"; border.color: "#2affffff"
                clip: true
                scale: artMa.containsMouse ? 1.025 : immersiveOverlay.enterScale
                Behavior on scale { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
                Image {
                    anchors.fill: parent
                    source: root.coverRoundUrl !== "" ? root.coverRoundUrl : root.coverUrl
                    fillMode: Image.PreserveAspectCrop
                    smooth: true
                }
                Rectangle {
                    anchors.fill: parent; radius: immersiveOverlay.artSize / 8
                    opacity: artMa.containsMouse ? 0.4 : 0
                    Behavior on opacity { NumberAnimation { duration: 200 } }
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: "transparent" }
                        GradientStop { position: 0.42; color: "#22ffffff" }
                        GradientStop { position: 1.0; color: "transparent" }
                    }
                }
            }
            // 倒影（分片渐隐，无硬边）
            Reflect {
                x: 0; y: immersiveOverlay.artSize + 2
                width: immersiveOverlay.artSize
                source: root.coverRoundUrl !== "" ? root.coverRoundUrl : root.coverUrl
                coverSize: immersiveOverlay.artSize
                topOpacity: 0.35
                refRatio: 0.45
            }
            // 封面悬停（只在封面范围内触发）
            MouseArea {
                id: artMa
                anchors.fill: coverRect
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: root.wakeImmersive()
                onPositionChanged: root.wakeImmersive()
                onClicked: {
                    var alb = root.findAlbum(root.st.artist, root.st.album)
                    if (alb) {
                        root.closeImmersive()
                        root.openAlbum(alb)
                    }
                }
            }
        }

        // 文字信息（歌名 / 歌手 / 专辑 / 当前歌词预览）
        component ImmMeta: ColumnLayout {
            id: meta
            property bool centered: false
            spacing: 6
            Text {
                Layout.fillWidth: true
                text: root.st.track || "未在播放"
                color: "#ffffff"; font.pixelSize: 32; font.bold: true
                elide: Text.ElideRight
                horizontalAlignment: meta.centered ? Text.AlignHCenter : Text.AlignLeft
            }
            Text {
                Layout.fillWidth: true
                text: root.st.artist || "—"
                color: "#d0ffffff"; font.pixelSize: 18
                elide: Text.ElideRight
                horizontalAlignment: meta.centered ? Text.AlignHCenter : Text.AlignLeft
            }
            Text {
                Layout.fillWidth: true
                visible: (root.st.album || "") !== ""
                text: root.st.album || ""
                color: "#99ffffff"; font.pixelSize: 14
                elide: Text.ElideRight
                horizontalAlignment: meta.centered ? Text.AlignHCenter : Text.AlignLeft
            }
            Text {
                Layout.fillWidth: true
                Layout.topMargin: 16
                visible: root.lyricLineText() !== ""
                text: root.lyricLineText()
                color: "#e6ffffff"; font.pixelSize: 18
                elide: Text.ElideRight; wrapMode: Text.Wrap
                horizontalAlignment: meta.centered ? Text.AlignHCenter : Text.AlignLeft
            }
        }

        // 进度条 + 时间
        component ImmProgress: ColumnLayout {
            Slider {
                id: immProgress
                Layout.fillWidth: true
                implicitHeight: 24
                from: 0; to: Math.max(1, root.st.duration || 1)
                value: root.st.position || 0
                onMoved: root.st.position = value
                onPressedChanged: if (!pressed) backend.seek(value)
                background: Rectangle {
                    x: immProgress.leftPadding
                    y: immProgress.topPadding + immProgress.availableHeight / 2 - height / 2
                    width: immProgress.availableWidth; height: 4; radius: 2; color: "#33ffffff"
                    Rectangle { width: immProgress.visualPosition * parent.width; height: parent.height; radius: 2; color: "#ffffff" }
                }
                handle: Rectangle {
                    x: immProgress.leftPadding + immProgress.visualPosition * (immProgress.availableWidth - width)
                    y: immProgress.topPadding + (immProgress.availableHeight - height) / 2
                    width: 12; height: 12; radius: 6; color: "#ffffff"
                    scale: immProgress.pressed ? 1.45 : 1.0
                    Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.OutBack } }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                Text { text: fmt(root.st.position || 0); color: "#c0ffffff"; font.pixelSize: 12 }
                Item { Layout.fillWidth: true }
                Text { text: fmt(root.st.duration || 0); color: "#c0ffffff"; font.pixelSize: 12 }
            }
        }

        // 上一首 / 播放暂停 / 下一首
        component ImmTransport: RowLayout {
            spacing: 24
            RoundButton {
                id: immPrev
                implicitWidth: 44; implicitHeight: 44
                hoverEnabled: true
                scale: pressed ? 0.88 : 1.0
                Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                onClicked: backend.prev()
                background: Rectangle { radius: 22; color: immPrev.hovered ? "#22ffffff" : "#14ffffff"; Behavior on color { ColorAnimation { duration: 120 } } }
                contentItem: Icon { kind: "prev"; color: "#ffffff" }
            }
            RoundButton {
                id: immPlay
                implicitWidth: 64; implicitHeight: 64
                hoverEnabled: true
                scale: pressed ? 0.9 : 1.0
                Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                onClicked: backend.toggle()
                background: Rectangle { radius: 32; color: immPlay.hovered ? "#e6ffffff" : "#ffffff"; Behavior on color { ColorAnimation { duration: 120 } } }
                contentItem: Icon { kind: root.st.state === "playing" ? "pause" : "play"; color: "#14161e" }
            }
            RoundButton {
                id: immNext
                implicitWidth: 44; implicitHeight: 44
                hoverEnabled: true
                scale: pressed ? 0.88 : 1.0
                Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                onClicked: backend.next()
                background: Rectangle { radius: 22; color: immNext.hovered ? "#22ffffff" : "#14ffffff"; Behavior on color { ColorAnimation { duration: 120 } } }
                contentItem: Icon { kind: "next"; color: "#ffffff" }
            }
        }

        // 音量
        component ImmVolume: RowLayout {
            spacing: 10
            RoundButton {
                id: immMute
                implicitWidth: 32; implicitHeight: 32
                hoverEnabled: true
                onClicked: backend.toggleMute()
                background: Rectangle { radius: 16; color: immMute.hovered ? "#22ffffff" : "#14ffffff" }
                contentItem: Icon { kind: root.st.muted ? "muted" : "volume"; color: "#ffffff" }
            }
            Slider {
                id: immVolume
                Layout.fillWidth: true
                from: 0; to: 1
                implicitHeight: 24
                value: root.st.volume !== undefined ? root.st.volume : 0.8
                onMoved: backend.setVolume(value)
                background: Rectangle {
                    x: immVolume.leftPadding
                    y: immVolume.topPadding + immVolume.availableHeight / 2 - height / 2
                    width: immVolume.availableWidth; height: 4; radius: 2; color: "#33ffffff"
                    Rectangle { width: immVolume.visualPosition * parent.width; height: parent.height; radius: 2; color: "#ffffff" }
                }
                handle: Rectangle {
                    x: immVolume.leftPadding + immVolume.visualPosition * (immVolume.availableWidth - width)
                    y: immVolume.topPadding + (immVolume.availableHeight - height) / 2
                    width: 12; height: 12; radius: 6; color: "#ffffff"
                }
            }
        }

        // 唤醒控制：窗口内背景区域移动即显示控制（声明在内容之前，封面/按钮仍优先响应）
        MouseArea {
            id: immWake
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.NoButton
            onPositionChanged: root.wakeImmersive()
            onEntered: root.wakeImmersive()
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.leftMargin: 44; anchors.rightMargin: 44; anchors.topMargin: 22; anchors.bottomMargin: 28
            spacing: 0

            // 顶栏（随控制一起隐藏）
            Item {
                Layout.fillWidth: true
                implicitHeight: 34
                opacity: root.immControls ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
                RowLayout {
                    anchors.fill: parent
                    Button {
                        id: immClose
                        implicitWidth: 34; implicitHeight: 34
                        hoverEnabled: true
                        scale: pressed ? 0.9 : 1.0
                        Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
                        onClicked: root.closeImmersive()
                        background: Rectangle { radius: 17; color: immClose.hovered ? "#22ffffff" : "#14ffffff"; Behavior on color { ColorAnimation { duration: 120 } } }
                        contentItem: Icon { kind: "chevronDown"; color: "#ffffff" }
                    }
                    Text { text: "正在播放"; color: "#ddffffff"; font.pixelSize: 15; font.bold: true }
                    Item { Layout.fillWidth: true }
                    RoundButton {
                        id: immMode
                        implicitWidth: 34; implicitHeight: 34
                        hoverEnabled: true
                        onClicked: backend.cycleMode()
                        background: Rectangle { radius: 17; color: immMode.hovered ? "#22ffffff" : "#14ffffff"; Behavior on color { ColorAnimation { duration: 120 } } }
                        contentItem: Icon { kind: root.modeIcon(); color: "#ffffff" }
                    }
                }
            }

            // —— 横屏：大封面左 + 信息与控制右（桌面 Apple Music 风） ——
            RowLayout {
                visible: root.width > root.height
                Layout.fillWidth: true; Layout.fillHeight: true
                Layout.topMargin: 18; Layout.bottomMargin: 6
                spacing: 64
                ImmArt { Layout.alignment: Qt.AlignVCenter }
                ColumnLayout {
                    Layout.fillWidth: true; Layout.fillHeight: true
                    ImmMeta { Layout.fillWidth: true; centered: false; Layout.alignment: Qt.AlignTop }
                    Item { Layout.fillHeight: true }
                    Item {
                        Layout.fillWidth: true
                        implicitHeight: 184
                        opacity: root.immControls ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
                        ColumnLayout {
                            anchors.fill: parent
                            ImmProgress { Layout.fillWidth: true }
                            ImmTransport { Layout.alignment: Qt.AlignHCenter; Layout.topMargin: 14 }
                            ImmVolume { Layout.fillWidth: true; Layout.topMargin: 14 }
                        }
                    }
                }
            }

            // —— 竖屏/近方：大封面上 + 信息和控件下 ——
            ColumnLayout {
                visible: root.width <= root.height
                Layout.fillWidth: true; Layout.fillHeight: true
                Layout.topMargin: 14
                spacing: 0
                ImmArt { Layout.alignment: Qt.AlignHCenter }
                ImmMeta { Layout.fillWidth: true; centered: true; Layout.topMargin: 22 }
                Item { Layout.fillHeight: true }
                Item {
                    Layout.fillWidth: true
                    implicitHeight: 184
                    opacity: root.immControls ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
                    ColumnLayout {
                        anchors.fill: parent
                        ImmProgress { Layout.fillWidth: true }
                        ImmTransport { Layout.alignment: Qt.AlignHCenter; Layout.topMargin: 14 }
                        ImmVolume { Layout.fillWidth: true; Layout.topMargin: 14 }
                    }
                }
            }
        }
    }

    // ---------- 错误提示 ----------
    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: bottombar.top
        anchors.bottomMargin: 14
        z: 300
        visible: root.errorText !== ""
        height: 34
        width: Math.min(root.width - 80, errLabel.implicitWidth + 36)
        radius: 10
        color: "#dd5a1f1f"
        border.color: "#66ff9b9b"
        Text { id: errLabel; anchors.centerIn: parent; text: root.errorText; color: "white"; font.pixelSize: 12; elide: Text.ElideRight; width: parent.width - 24 }
    }
    Timer { id: errorTimer; interval: 4000; onTriggered: root.errorText = "" }

    // ---------- 歌曲右键菜单 ----------
    Rectangle {
        id: ctxMenu
        visible: false
        z: 240
        width: 210
        height: ctxCol.height + 8
        radius: 12
        color: "#f0222630"
        border.color: "#33ffffff"
        opacity: 0
        Behavior on opacity { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
        scale: 0.96
        Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
        property int menuIndex: -1

        Column {
            id: ctxCol
            anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
            anchors.margins: 4
            spacing: 2
            Repeater {
                model: ["播放", "在资源管理器中打开", "复制文件路径", "音轨信息", "从曲库移除"]
                delegate: Rectangle {
                    width: ctxCol.width; height: 34; radius: 8
                    color: mi.containsMouse ? "#22ffffff" : "transparent"
                    Behavior on color { ColorAnimation { duration: 100 } }
                    Text { anchors.centerIn: parent; text: modelData; color: "#eaffffff"; font.pixelSize: 13 }
                    MouseArea { id: mi; anchors.fill: parent; hoverEnabled: true; onClicked: ctxMenu.trigger(index) }
                }
            }
        }

        function show(x, y, idx) {
            menuIndex = idx
            ctxMenu.x = Math.max(8, Math.min(root.width - width - 8, x))
            ctxMenu.y = Math.max(8, Math.min(root.height - height - 8, y))
            visible = true
            scale = 0.96
            opacity = 0
            Qt.callLater(function() { scale = 1; opacity = 1 })
        }
        function trigger(idx) {
            var i = menuIndex
            if (idx === 0) backend.play(i)
            else if (idx === 1) backend.revealInExplorer(i)
            else if (idx === 2) backend.copyPath(i)
            else if (idx === 3) showTrackInfo(i)
            else if (idx === 4) backend.removeTrack(i)
            visible = false
        }
    }

    // ---------- 音轨信息弹窗 ----------
    Rectangle {
        id: infoOverlay
        anchors.fill: parent
        color: "#990c0e13"
        visible: false
        z: 250
        MouseArea {
            anchors.fill: parent
            onClicked: closeInfo()
            onWheel: function(w) { w.accepted = true }
        }
        Rectangle {
            id: infoShadow
            anchors.centerIn: parent
            anchors.verticalCenterOffset: 8
            width: Math.min(440, root.width - 64); height: Math.min(280, root.height - 64); radius: 18
            color: "#40000000"
        }
        Rectangle {
            id: infoPanel
            anchors.centerIn: parent
            width: Math.min(440, root.width - 64); height: Math.min(280, root.height - 64); radius: 18
            color: "#f0222630"; border.color: "#33ffffff"
            opacity: 0
            Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
            scale: 0.95
            Behavior on scale { NumberAnimation { duration: 190; easing.type: Easing.OutCubic } }
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                onWheel: function(w) { w.accepted = true }
                onClicked: function(m) { m.accepted = true }
            }
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 18; spacing: 10
                RowLayout {
                    Layout.fillWidth: true
                    Text { text: "音轨信息"; color: "white"; font.pixelSize: 16; font.bold: true }
                    Item { Layout.fillWidth: true }
                    Button {
                        id: infoCloseBtn
                        implicitWidth: 28; implicitHeight: 28
                        hoverEnabled: true
                        onClicked: closeInfo()
                        background: Rectangle { radius: 6; color: infoCloseBtn.hovered ? "#22ffffff" : "transparent"; Behavior on color { ColorAnimation { duration: 120 } } }
                        contentItem: Icon { kind: "close"; color: "#ccffffff" }
                    }
                }
                Text {
                    id: infoText
                    Layout.fillWidth: true; Layout.fillHeight: true
                    color: "#ddffffff"; font.pixelSize: 13
                    wrapMode: Text.Wrap; textFormat: Text.PlainText
                }
            }
        }
    }

    function showTrackInfo(i) {
        var info = backend.trackInfo(i)
        if (!info || !info.path) return
        var s = "标题：" + info.title + "\n"
              + "歌手：" + (info.artist || "—") + "\n"
              + "专辑：" + (info.album || "—") + "\n"
              + "年份：" + (info.year || "—") + "\n"
              + "时长：" + fmt(info.duration) + "\n"
              + "格式：" + (info.format || "—") + "\n"
              + "采样率：" + (info.sample_rate ? info.sample_rate + " Hz" : "—") + "\n"
              + "声道：" + (info.channels ? info.channels : "—") + "\n"
              + "路径：" + info.path
        infoText.text = s
        infoCloseAnim.stop()
        infoOverlay.visible = true
        infoPanel.scale = 0.95
        infoPanel.opacity = 0
        Qt.callLater(function() { infoPanel.scale = 1; infoPanel.opacity = 1 })
    }
    function closeInfo() {
        infoPanel.scale = 0.95
        infoPanel.opacity = 0
        infoCloseAnim.restart()
    }
    Timer { id: infoCloseAnim; interval: 180; onTriggered: infoOverlay.visible = false }

    function openAlbum(a) {
        // 同一时刻只开一个详情：先关掉艺人详情，避免专辑详情被盖住
        artistDetailOverlay.visible = false
        artistCloseAnim.stop()
        albumCloseAnim.stop()
        root.albumDetail = a
        root.albumTracks = backend.albumTracks(a.artist || "", a.name)
        albumDetailOverlay.visible = true
        albumDetailPanel.scale = 0.95
        albumDetailPanel.opacity = 0
        Qt.callLater(function() {
            if (!albumDetailOverlay.visible) return
            albumDetailPanel.scale = 1; albumDetailPanel.opacity = 1
            albumTrackView.positionViewAtBeginning()
        })
    }
    function closeAlbum() {
        albumDetailPanel.scale = 0.95
        albumDetailPanel.opacity = 0
        albumCloseAnim.restart()
    }
    Timer { id: albumCloseAnim; interval: 180; onTriggered: albumDetailOverlay.visible = false }

    function openArtist(a) {
        albumDetailOverlay.visible = false
        albumCloseAnim.stop()
        artistCloseAnim.stop()
        root.artistDetail = a
        var n = a.name.toLowerCase()
        var unknown = (a.name === "(未知艺术家)")
        root.artistAlbums = root.albums.filter(function(alb) {
            var pa = (alb.primaryArtist || alb.artist || "").toLowerCase()
            if (unknown) return !pa
            return pa === n
        })
        artistDetailOverlay.visible = true
        artistPanel.scale = 0.95
        artistPanel.opacity = 0
        Qt.callLater(function() {
            if (!artistDetailOverlay.visible) return
            artistPanel.scale = 1; artistPanel.opacity = 1
            artistAlbumsView.positionViewAtBeginning()
        })
    }
    function closeArtist() {
        artistPanel.scale = 0.95
        artistPanel.opacity = 0
        artistCloseAnim.restart()
    }
    Timer { id: artistCloseAnim; interval: 180; onTriggered: artistDetailOverlay.visible = false }

    // 曲库变化后刷新歌曲/专辑/艺人（新增或移除后各视图保持一致）
    function refreshLibrary() {
        root.list = backend.playlist()
        root.albums = backend.albums()
        root.artists = backend.artists()
        if (albumDetailOverlay.visible && root.albumDetail.name)
            root.albumTracks = backend.albumTracks(root.albumDetail.artist || "", root.albumDetail.name)
        if (artistDetailOverlay.visible && root.artistDetail.name) {
            var n = (root.artistDetail.name || "").toLowerCase()
            var unknown = (root.artistDetail.name === "(未知艺术家)")
            root.artistAlbums = root.albums.filter(function(alb) {
                var pa = (alb.primaryArtist || alb.artist || "").toLowerCase()
                if (unknown) return !pa
                return pa === n
            })
        }
    }

    // Esc 关闭最上层
    function closeTopmost() {
        if (ctxMenu.visible) { ctxMenu.visible = false; return }
        if (infoOverlay.visible) { closeInfo(); return }
        if (albumDetailOverlay.visible) { closeAlbum(); return }
        if (artistDetailOverlay.visible) { closeArtist(); return }
        if (root.showSettings) { root.showSettings = false; return }
        if (root.showImmersive) { closeImmersive(); return }
        if (root.showLyrics) { root.showLyrics = false; return }
        if (root.search !== "") { searchField.text = ""; root.search = "" }
    }

    // 关闭沉浸（先淡出再隐藏，避免硬切）
    function closeImmersive() {
        immersiveOverlay.opacity = 0
        immExitTimer.restart()
    }
    Timer { id: immExitTimer; interval: 210; onTriggered: root.showImmersive = false }

    function jumpToArtist() {
        var name = primaryArtistName(root.st.artist)
        if (!name) return
        var nl = name.toLowerCase()
        for (var i = 0; i < root.artists.length; i++) {
            if (root.artists[i].name.toLowerCase() === nl) {
                root.viewIndex = 2
                openArtist(root.artists[i])
                return
            }
        }
    }

    function lyricLineText() {
        if (!root.lyrics || root.lyrics.length === 0) return ""
        var i = root.currentLine
        if (i < 0 || i >= root.lyrics.length) return ""
        return root.lyrics[i].text || ""
    }

    function primaryArtistName(s) {
        if (!s) return ""
        s = String(s).trim()
        var parts = s.split(/\s*(?:feat\.?|featuring|ft\.?|vs\.?|x)\s+|\s*[&,;/]\s*|\s+with\s+/i)
        return (parts[0] || "").trim()
    }

    function findAlbum(artist, name) {
        var n = ((name || "").trim() || "(未知专辑)").toLowerCase()
        var a = ((artist || "").trim()).toLowerCase()
        for (var i = 0; i < root.albums.length; i++) {
            if ((root.albums[i].name || "").toLowerCase() === n
                && (root.albums[i].artist || "").toLowerCase() === a)
                return root.albums[i]
        }
        return null
    }

    function syncBarBlur() {
        var p = contentArea.mapFromItem(bottombar, 0, 0)
        var x = Math.max(0, p.x)
        var y = Math.max(0, p.y)
        var w = Math.min(bottombar.width, contentArea.width - x)
        var h = Math.min(bottombar.height, contentArea.height - y)
        if (w > 0 && h > 0)
            barBackSource.sourceRect = Qt.rect(x, y, w, h)
    }

    // ---------- 初始化 ----------
    Component.onCompleted: {
        root.st = backend.status()
        root.list = backend.playlist()
        root.albums = backend.albums()
        root.artists = backend.artists()
        root.devices = backend.devices()
        root.quality = backend.quality()
        var ui = backend.uiSettings()
        if (ui.glass !== undefined) root.glassIntensity = ui.glass
        if (ui.wallpaper) root.wallpaperUrl = "file:///" + ui.wallpaper
        if (root.st.eq) root.eqGains = root.st.eq
        progressSlider.value = root.st.position || 0
        timeCurrent.text = fmt(root.st.position || 0)
        volumeSlider.value = root.st.volume !== undefined ? root.st.volume : 0.8
        syncDeviceCombo()
        syncBarBlur()
        barBlurTimer.restart()
        if (root.st.track) {
            root.coverUrl = backend.cover(-1)
            root.coverRoundUrl = backend.coverRoundedData(-1, 208)
            root.coverColor = backend.coverColor(-1)
            root.lyrics = backend.lyrics(-1)
        }
    }

    // ---------- 无边框窗口边缘/四角缩放（z 高于沉浸层，沉浸时也能缩放） ----------
    MouseArea { x: 5; y: 0; width: root.width - 10; height: 5; z: 310; cursorShape: Qt.SizeVerCursor; onPressed: root.startSystemResize(Qt.TopEdge) }
    MouseArea { x: 5; y: root.height - 5; width: root.width - 10; height: 5; z: 310; cursorShape: Qt.SizeVerCursor; onPressed: root.startSystemResize(Qt.BottomEdge) }
    MouseArea { x: 0; y: 5; width: 5; height: root.height - 10; z: 310; cursorShape: Qt.SizeHorCursor; onPressed: root.startSystemResize(Qt.LeftEdge) }
    MouseArea { x: root.width - 5; y: 5; width: 5; height: root.height - 10; z: 310; cursorShape: Qt.SizeHorCursor; onPressed: root.startSystemResize(Qt.RightEdge) }
    // 四角（斜向缩放）
    MouseArea { x: 0; y: 0; width: 10; height: 10; z: 311; cursorShape: Qt.SizeFDiagCursor; onPressed: root.startSystemResize(Qt.LeftEdge | Qt.TopEdge) }
    MouseArea { x: root.width - 10; y: 0; width: 10; height: 10; z: 311; cursorShape: Qt.SizeBDiagCursor; onPressed: root.startSystemResize(Qt.RightEdge | Qt.TopEdge) }
    MouseArea { x: 0; y: root.height - 10; width: 10; height: 10; z: 311; cursorShape: Qt.SizeBDiagCursor; onPressed: root.startSystemResize(Qt.LeftEdge | Qt.BottomEdge) }
    MouseArea { x: root.width - 10; y: root.height - 10; width: 10; height: 10; z: 311; cursorShape: Qt.SizeFDiagCursor; onPressed: root.startSystemResize(Qt.RightEdge | Qt.BottomEdge) }

    // ---------- 迷你悬浮窗 ----------
    Window {
        id: miniWin
        width: 320; height: 96
        minimumWidth: 260; minimumHeight: 84
        visible: false
        flags: Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
        color: "transparent"

        // 拖动（空白处移动窗口；声明在内容之前，按钮仍优先响应）
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton
            onPressed: miniWin.startSystemMove()
        }
        Rectangle {
            anchors.fill: parent
            radius: 16
            color: root.coverColor
            border.color: "#22ffffff"
            Rectangle { anchors.fill: parent; radius: 16; color: "#66000000" }
            RowLayout {
                anchors.fill: parent; anchors.margins: 10; spacing: 12
                Rectangle {
                    width: 72; height: 72; radius: 10
                    color: "#22ffffff"
                    Image {
                        anchors.fill: parent
                        source: root.coverRoundUrl !== "" ? root.coverRoundUrl : root.coverUrl
                        fillMode: Image.PreserveAspectCrop; smooth: true
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true; spacing: 3
                    Text { Layout.fillWidth: true; text: root.st.track || "未在播放"; color: "#ffffff"; font.pixelSize: 13; font.bold: true; elide: Text.ElideRight }
                    Text { Layout.fillWidth: true; text: root.st.artist || "—"; color: "#c0ffffff"; font.pixelSize: 11; elide: Text.ElideRight }
                }
                RowLayout {
                    spacing: 2
                    RoundButton {
                        id: miniPrev
                        implicitWidth: 28; implicitHeight: 28; hoverEnabled: true
                        onClicked: backend.prev()
                        background: Rectangle { radius: 14; color: miniPrev.hovered ? "#22ffffff" : "transparent" }
                        contentItem: Icon { kind: "prev"; color: "#ffffff"; width: 16; height: 16 }
                    }
                    RoundButton {
                        id: miniPlay
                        implicitWidth: 32; implicitHeight: 32; hoverEnabled: true
                        onClicked: backend.toggle()
                        background: Rectangle { radius: 16; color: miniPlay.hovered ? "#e6ffffff" : "#ffffff" }
                        contentItem: Icon { kind: root.st.state === "playing" ? "pause" : "play"; color: "#14161e"; width: 16; height: 16 }
                    }
                    RoundButton {
                        id: miniNext
                        implicitWidth: 28; implicitHeight: 28; hoverEnabled: true
                        onClicked: backend.next()
                        background: Rectangle { radius: 14; color: miniNext.hovered ? "#22ffffff" : "transparent" }
                        contentItem: Icon { kind: "next"; color: "#ffffff"; width: 16; height: 16 }
                    }
                    RoundButton {
                        id: miniClose
                        implicitWidth: 24; implicitHeight: 24; hoverEnabled: true
                        onClicked: miniWin.visible = false
                        background: Rectangle { radius: 12; color: miniClose.hovered ? "#33ffffff" : "transparent" }
                        contentItem: Icon { kind: "close"; color: "#ccffffff"; width: 12; height: 12 }
                    }
                }
            }
        }
    }
    Connections {
        target: backend
        function onMiniRequested() { miniWin.visible = !miniWin.visible }
    }
}
