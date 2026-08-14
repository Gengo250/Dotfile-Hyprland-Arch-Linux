import QtQuick
import QtQuick.Window
import QtCore
import "Session.js" as Session

Window {
    id: root

    visible: false
    color: "#080a0c"
    flags: Qt.FramelessWindowHint | Qt.Window
    title: "Wallpaper Selector Animated"
    screen: findTargetScreen()

    property bool finalized: false
    property bool wide: Session.screenWidth > 2200
    property int cardWidth: wide ? 410 : 290
    property int cardHeight: wide ? 820 : 580
    property int selectedLift: wide ? 34 : 26
    property int transitionDuration: 240
    property int initialTargetIndex: 0
    property bool transitionsEnabled: false
    property int demoSteps: 0

    function findTargetScreen() {
        for (let index = 0; index < Application.screens.length; index += 1) {
            if (Application.screens[index].name === Session.screenName)
                return Application.screens[index]
        }
        return Application.screens.length > 0 ? Application.screens[0] : null
    }

    function writeResult(status, wallpaperId) {
        resultStore.setValue("protocolVersion", 1)
        resultStore.setValue("status", status)
        resultStore.setValue("id", wallpaperId || "")
        resultStore.sync()
    }

    function acceptSelection() {
        if (finalized || carousel.count === 0)
            return
        finalized = true
        writeResult("selected", wallpaperModel.get(carousel.currentIndex).wallpaperId)
        exitFade.start()
    }

    function cancelSelection() {
        if (finalized)
            return
        finalized = true
        writeResult("cancelled", "")
        exitFade.start()
    }

    Settings {
        id: resultStore
        location: Session.resultUrl
    }

    ListModel {
        id: wallpaperModel
    }

    NumberAnimation {
        id: exitFade
        target: scene
        property: "opacity"
        to: 0
        duration: 110
        easing.type: Easing.OutCubic
        onFinished: Qt.quit()
    }

    Timer {
        id: demoTimer
        interval: 780
        repeat: true
        running: false
        onTriggered: {
            carousel.incrementCurrentIndex()
            root.demoSteps += 1
            if (root.demoSteps >= 5) {
                stop()
                demoStopTimer.start()
            }
        }
    }

    Timer {
        id: demoStopTimer
        interval: 1400
        onTriggered: root.cancelSelection()
    }

    Timer {
        id: revealTimer
        interval: 160
        onTriggered: {
            scene.opacity = 1
            entranceTimer.start()
        }
    }

    Timer {
        id: entranceTimer
        interval: 60
        onTriggered: {
            root.transitionsEnabled = true
            carousel.currentIndex = root.initialTargetIndex
            if (Session.demoMode)
                demoStartTimer.start()
        }
    }

    Timer {
        id: demoStartTimer
        interval: 500
        onTriggered: demoTimer.start()
    }

    Rectangle {
        id: scene
        anchors.fill: parent
        color: "#080a0c"
        opacity: 0

        Behavior on opacity {
            NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
        }

        Image {
            anchors.fill: parent
            source: Session.backgroundUrl
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: true
        }

        Rectangle {
            anchors.fill: parent
            color: "#18000000"

            MouseArea {
                anchors.fill: parent
                onClicked: root.cancelSelection()
            }
        }

        PathView {
            id: carousel
            anchors.centerIn: parent
            width: parent.width
            height: Math.min(parent.height - (root.wide ? 120 : 90), root.cardHeight + (root.wide ? 220 : 170))
            z: 2

            model: wallpaperModel
            pathItemCount: Session.visibleCount
            cacheItemCount: 2
            currentIndex: 0
            preferredHighlightBegin: 0.5
            preferredHighlightEnd: 0.5
            highlightRangeMode: PathView.StrictlyEnforceRange
            highlightMoveDuration: root.transitionsEnabled ? root.transitionDuration : 0
            snapMode: PathView.SnapOneItem
            interactive: true
            focus: true

            path: Path {
                startX: carousel.width * (root.wide ? 0.10 : 0.14)
                startY: carousel.height / 2 + (root.wide ? 24 : 18)

                PathAttribute { name: "cardScale"; value: 0.80 }
                PathAttribute { name: "cardOpacity"; value: 0.64 }

                PathLine {
                    x: carousel.width * (root.wide ? 0.365 : 0.32)
                    y: carousel.height / 2 + (root.wide ? 18 : 14)
                }
                PathAttribute { name: "cardScale"; value: 0.84 }
                PathAttribute { name: "cardOpacity"; value: 0.86 }

                PathLine {
                    x: carousel.width * 0.50
                    y: carousel.height / 2
                }
                PathAttribute { name: "cardScale"; value: 1.0 }
                PathAttribute { name: "cardOpacity"; value: 1.0 }

                PathLine {
                    x: carousel.width * (root.wide ? 0.635 : 0.68)
                    y: carousel.height / 2 + (root.wide ? 18 : 14)
                }
                PathAttribute { name: "cardScale"; value: 0.84 }
                PathAttribute { name: "cardOpacity"; value: 0.86 }

                PathLine {
                    x: carousel.width * (root.wide ? 0.90 : 0.86)
                    y: carousel.height / 2 + (root.wide ? 24 : 18)
                }
                PathAttribute { name: "cardScale"; value: 0.80 }
                PathAttribute { name: "cardOpacity"; value: 0.64 }
            }

            delegate: Item {
                id: delegateRoot

                required property string wallpaperId
                required property string portraitUrl
                required property int index

                width: root.cardWidth
                height: root.cardHeight + 58
                opacity: PathView.cardOpacity
                scale: PathView.cardScale
                z: PathView.isCurrentItem ? 20 : Math.round(PathView.cardScale * 10)

                transform: Translate {
                    id: selectedTranslation
                    y: delegateRoot.PathView.isCurrentItem ? -root.selectedLift : 0

                    Behavior on y {
                        NumberAnimation {
                            duration: root.transitionDuration
                            easing.type: Easing.OutCubic
                        }
                    }
                }

                Behavior on scale {
                    NumberAnimation {
                        duration: root.transitionDuration
                        easing.type: Easing.OutCubic
                    }
                }

                Behavior on opacity {
                    NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                }

                Rectangle {
                    id: card
                    anchors.top: parent.top
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: root.cardWidth
                    height: root.cardHeight
                    radius: root.wide ? 19 : 17
                    color: "#111318"
                    border.width: delegateRoot.PathView.isCurrentItem ? 3 : 1
                    border.color: delegateRoot.PathView.isCurrentItem ? "#d9ffffff" : "#28ffffff"
                    clip: true

                    Behavior on border.color {
                        ColorAnimation { duration: 170 }
                    }

                    Image {
                        anchors.fill: parent
                        source: portraitUrl
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: false
                        cache: true
                        retainWhileLoading: true
                        sourceSize.width: 360
                        sourceSize.height: 720
                    }

                    Rectangle {
                        anchors.fill: parent
                        radius: parent.radius
                        color: delegateRoot.PathView.isCurrentItem ? "#00000000" : "#14000000"

                        Behavior on color { ColorAnimation { duration: 180 } }
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (delegateRoot.PathView.isCurrentItem)
                                root.acceptSelection()
                            else
                                carousel.currentIndex = delegateRoot.index
                        }
                    }
                }

                Text {
                    anchors.top: card.bottom
                    anchors.topMargin: root.wide ? 16 : 12
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: wallpaperId
                    color: "#c8ffffff"
                    font.family: "Iosevka"
                    font.pixelSize: root.wide ? 17 : 15
                    opacity: delegateRoot.PathView.isCurrentItem ? 1 : 0

                    Behavior on opacity {
                        NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
                    }
                }
            }

            Keys.onPressed: function(event) {
                if (event.key === Qt.Key_Left || event.key === Qt.Key_Up) {
                    decrementCurrentIndex()
                    event.accepted = true
                } else if (event.key === Qt.Key_Right || event.key === Qt.Key_Down) {
                    incrementCurrentIndex()
                    event.accepted = true
                } else if (event.key === Qt.Key_Home) {
                    currentIndex = 0
                    event.accepted = true
                } else if (event.key === Qt.Key_End) {
                    currentIndex = count - 1
                    event.accepted = true
                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                    root.acceptSelection()
                    event.accepted = true
                } else if (event.key === Qt.Key_Escape) {
                    root.cancelSelection()
                    event.accepted = true
                }
            }

            WheelHandler {
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onWheel: function(event) {
                    if (event.angleDelta.y > 0 || event.angleDelta.x < 0)
                        carousel.decrementCurrentIndex()
                    else if (event.angleDelta.y < 0 || event.angleDelta.x > 0)
                        carousel.incrementCurrentIndex()
                    event.accepted = true
                }
            }
        }
    }

    onClosing: function(close) {
        if (!finalized) {
            finalized = true
            writeResult("cancelled", "")
        }
        close.accepted = true
    }

    Component.onCompleted: {
        for (let index = 0; index < Session.items.length; index += 1)
            wallpaperModel.append(Session.items[index])

        root.initialTargetIndex = Math.max(0, Math.min(Session.currentIndex, wallpaperModel.count - 1))
        carousel.currentIndex = (root.initialTargetIndex - 1 + wallpaperModel.count) % wallpaperModel.count
        visibility = Window.FullScreen
        Qt.callLater(function() {
            requestActivate()
            carousel.forceActiveFocus()
            writeResult("ready", "")
            revealTimer.start()
        })
    }
}
