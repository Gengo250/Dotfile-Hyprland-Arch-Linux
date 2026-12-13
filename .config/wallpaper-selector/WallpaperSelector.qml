import QtQuick
import QtQuick.Window
import QtCore
import "Session.js" as Session

Window {
    id: root

    visible: false
    color: "transparent"
    flags: Qt.FramelessWindowHint | Qt.Window
    title: "Wallpaper Selector Animated"
    screen: findTargetScreen()

    property bool finalized: false
    property bool wide: Session.screenWidth > 2200
    property bool compactSpacing: Session.compactSpacing
    property int cardWidth: wide ? 410 : 290
    property int cardHeight: wide ? 820 : 580
    property int selectedLift: wide ? 34 : 26
    property int transitionDuration: 210
    property int initialTargetIndex: 0
    property bool transitionsEnabled: false
    property int demoSteps: 0
    property int queuedWheelStep: 0
    property bool selectionExpanded: false
    property bool applicationFinished: false
    property bool applicationFailed: false
    property bool sceneRevealArmed: false
    property bool transitionStartPending: false
    property string transitionPortraitUrl: ""
    property string transitionWallpaperUrl: ""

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

        const selectedWallpaper = wallpaperModel.get(carousel.currentIndex)
        finalized = true
        queuedWheelStep = 0
        wheelStepTimer.stop()
        selectionExpanded = false
        applicationFinished = false
        applicationFailed = false
        transitionPortraitUrl = selectedWallpaper.portraitUrl
        transitionWallpaperUrl = selectedWallpaper.wallpaperUrl

        transitionStartPending = true

        writeResult("selected", selectedWallpaper.wallpaperId)
        applyPollTimer.start()
        applyTimeoutTimer.start()
        startSelectionTransitionIfReady()
    }

    function startSelectionTransitionIfReady() {
        if (!transitionStartPending || transitionFullImage.status === Image.Loading || transitionFullImage.status === Image.Null)
            return

        transitionStartPending = false
        transitionCard.width = root.cardWidth
        transitionCard.height = root.cardHeight
        transitionCard.radius = root.wide ? 19 : 17
        transitionCard.verticalOffset = -root.selectedLift - 29
        transitionLayer.visible = true
        selectionExpand.start()
    }

    function revealSceneIfReady() {
        if (!sceneRevealArmed || scene.opacity > 0 || sceneBackground.status === Image.Loading || sceneBackground.status === Image.Null)
            return

        scene.opacity = 1
        entranceTimer.start()
    }

    function preloadCurrentWallpaper() {
        if (finalized || carousel.count === 0)
            return

        const candidate = wallpaperModel.get(carousel.currentIndex)
        transitionPortraitUrl = candidate.portraitUrl
        transitionWallpaperUrl = candidate.wallpaperUrl
    }

    function cancelSelection() {
        if (finalized)
            return
        finalized = true
        writeResult("cancelled", "")
        exitFade.start()
    }

    function moveCarousel(step) {
        if (finalized || carousel.count < 2 || step === 0)
            return
        if (step < 0)
            carousel.decrementCurrentIndex()
        else
            carousel.incrementCurrentIndex()
    }

    function queueWheelStep(step) {
        if (step === 0)
            return
        if (wheelStepTimer.running) {
            queuedWheelStep = step
            return
        }
        moveCarousel(step)
        wheelStepTimer.restart()
    }

    function finishSelectionIfReady() {
        const imageUsable = transitionFullImage.status === Image.Ready || transitionFullImage.status === Image.Error
        if (!selectionExpanded || !applicationFinished || (!applicationFailed && !imageUsable) || selectionExit.running)
            return
        applyPollTimer.stop()
        applyTimeoutTimer.stop()
        selectionExit.start()
    }

    Settings {
        id: resultStore
        location: Session.resultUrl
    }

    Settings {
        id: applyStore
        location: Session.applyUrl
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

    ParallelAnimation {
        id: selectionExpand

        NumberAnimation {
            target: transitionCard
            property: "width"
            to: root.width
            duration: 320
            easing.type: Easing.OutCubic
        }

        NumberAnimation {
            target: transitionCard
            property: "height"
            to: root.height
            duration: 320
            easing.type: Easing.OutCubic
        }

        NumberAnimation {
            target: transitionCard
            property: "radius"
            to: 0
            duration: 260
            easing.type: Easing.OutCubic
        }

        NumberAnimation {
            target: transitionCard
            property: "verticalOffset"
            to: 0
            duration: 320
            easing.type: Easing.OutCubic
        }

        NumberAnimation {
            target: carousel
            property: "opacity"
            to: 0
            duration: 140
            easing.type: Easing.OutCubic
        }

        onFinished: {
            root.selectionExpanded = true
            root.finishSelectionIfReady()
        }
    }

    SequentialAnimation {
        id: selectionExit

        PauseAnimation { duration: 34 }
        ScriptAction { script: Qt.quit() }
    }

    Timer {
        id: demoTimer
        interval: 780
        repeat: true
        running: false
        onTriggered: {
            carousel.incrementCurrentIndex()
            root.demoSteps += 1
            if (Session.demoTransition && root.demoSteps >= 2) {
                stop()
                root.acceptSelection()
            } else if (!Session.demoTransition && root.demoSteps >= 5) {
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
        id: wheelStepTimer
        interval: 90
        repeat: false
        onTriggered: {
            if (root.queuedWheelStep === 0)
                return
            const step = root.queuedWheelStep
            root.queuedWheelStep = 0
            root.moveCarousel(step)
            restart()
        }
    }

    Timer {
        id: applyPollTimer
        interval: 40
        repeat: true
        running: false
        onTriggered: {
            applyStore.sync()
            const applyStatus = String(applyStore.value("status", "idle"))
            if (applyStatus !== "visible" && applyStatus !== "applied" && applyStatus !== "failed")
                return

            root.applicationFailed = applyStatus === "failed"
            root.applicationFinished = true
            stop()
            root.finishSelectionIfReady()
        }
    }

    Timer {
        id: preloadTimer
        interval: 70
        repeat: false
        onTriggered: root.preloadCurrentWallpaper()
    }

    Timer {
        id: applyTimeoutTimer
        interval: Session.applyTimeoutMs
        repeat: false
        running: false
        onTriggered: {
            root.applicationFailed = true
            root.applicationFinished = true
            applyPollTimer.stop()
            root.finishSelectionIfReady()
        }
    }

    Timer {
        id: revealTimer
        interval: 24
        onTriggered: {
            root.sceneRevealArmed = true
            root.revealSceneIfReady()
        }
    }

    Timer {
        id: entranceTimer
        interval: 30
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
            id: sceneBackground
            anchors.fill: parent
            source: Session.backgroundUrl
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: true

            onStatusChanged: root.revealSceneIfReady()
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
            width: root.compactSpacing
                ? Math.min(parent.width, root.cardWidth * (Math.min(count, 7) * 0.6 + 0.5))
                : parent.width
            height: Math.min(parent.height - (root.wide ? 120 : 90), root.cardHeight + (root.wide ? 220 : 170))
            z: 2

            model: wallpaperModel
            pathItemCount: Session.visibleCount
            cacheItemCount: 4
            currentIndex: 0
            preferredHighlightBegin: 0.5
            preferredHighlightEnd: 0.5
            highlightRangeMode: PathView.StrictlyEnforceRange
            highlightMoveDuration: root.transitionsEnabled ? root.transitionDuration : 0
            movementDirection: PathView.Shortest
            snapMode: PathView.SnapOneItem
            interactive: true
            focus: true

            onCurrentIndexChanged: preloadTimer.restart()

            path: Path {
                startX: carousel.width * -0.015
                startY: carousel.height / 2 + (root.wide ? 76 : 62)

                PathAttribute { name: "cardScale"; value: 0.42 }
                PathAttribute { name: "cardOpacity"; value: 0.09 }

                PathLine {
                    x: carousel.width * 0.055
                    y: carousel.height / 2 + (root.wide ? 68 : 56)
                }
                PathAttribute { name: "cardScale"; value: 0.48 }
                PathAttribute { name: "cardOpacity"; value: 0.14 }

                PathLine {
                    x: carousel.width * 0.13
                    y: carousel.height / 2 + (root.wide ? 59 : 49)
                }
                PathAttribute { name: "cardScale"; value: 0.55 }
                PathAttribute { name: "cardOpacity"; value: 0.22 }

                PathLine {
                    x: carousel.width * 0.215
                    y: carousel.height / 2 + (root.wide ? 49 : 41)
                }
                PathAttribute { name: "cardScale"; value: 0.64 }
                PathAttribute { name: "cardOpacity"; value: 0.34 }

                PathLine {
                    x: carousel.width * 0.31
                    y: carousel.height / 2 + (root.wide ? 38 : 32)
                }
                PathAttribute { name: "cardScale"; value: 0.73 }
                PathAttribute { name: "cardOpacity"; value: 0.49 }

                PathLine {
                    x: carousel.width * 0.415
                    y: carousel.height / 2 + (root.wide ? 24 : 20)
                }
                PathAttribute { name: "cardScale"; value: 0.84 }
                PathAttribute { name: "cardOpacity"; value: 0.70 }

                PathLine {
                    x: carousel.width * 0.50
                    y: carousel.height / 2
                }
                PathAttribute { name: "cardScale"; value: 1.0 }
                PathAttribute { name: "cardOpacity"; value: 1.0 }

                PathLine {
                    x: carousel.width * 0.585
                    y: carousel.height / 2 + (root.wide ? 24 : 20)
                }
                PathAttribute { name: "cardScale"; value: 0.84 }
                PathAttribute { name: "cardOpacity"; value: 0.70 }

                PathLine {
                    x: carousel.width * 0.69
                    y: carousel.height / 2 + (root.wide ? 38 : 32)
                }
                PathAttribute { name: "cardScale"; value: 0.73 }
                PathAttribute { name: "cardOpacity"; value: 0.49 }

                PathLine {
                    x: carousel.width * 0.785
                    y: carousel.height / 2 + (root.wide ? 49 : 41)
                }
                PathAttribute { name: "cardScale"; value: 0.64 }
                PathAttribute { name: "cardOpacity"; value: 0.34 }

                PathLine {
                    x: carousel.width * 0.87
                    y: carousel.height / 2 + (root.wide ? 59 : 49)
                }
                PathAttribute { name: "cardScale"; value: 0.55 }
                PathAttribute { name: "cardOpacity"; value: 0.22 }

                PathLine {
                    x: carousel.width * 0.945
                    y: carousel.height / 2 + (root.wide ? 68 : 56)
                }
                PathAttribute { name: "cardScale"; value: 0.48 }
                PathAttribute { name: "cardOpacity"; value: 0.14 }

                PathLine {
                    x: carousel.width * 1.015
                    y: carousel.height / 2 + (root.wide ? 76 : 62)
                }
                PathAttribute { name: "cardScale"; value: 0.42 }
                PathAttribute { name: "cardOpacity"; value: 0.09 }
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
                    root.moveCarousel(-1)
                    event.accepted = true
                } else if (event.key === Qt.Key_Right || event.key === Qt.Key_Down) {
                    root.moveCarousel(1)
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
                    const horizontalDelta = event.angleDelta.x !== 0 ? event.angleDelta.x : event.pixelDelta.x
                    const verticalDelta = event.angleDelta.y !== 0 ? event.angleDelta.y : event.pixelDelta.y
                    if (verticalDelta > 0 || horizontalDelta < 0)
                        root.queueWheelStep(-1)
                    else if (verticalDelta < 0 || horizontalDelta > 0)
                        root.queueWheelStep(1)
                    event.accepted = true
                }
            }
        }

        Item {
            id: transitionLayer
            anchors.fill: parent
            visible: false
            z: 100

            MouseArea {
                anchors.fill: parent
            }

            Rectangle {
                id: transitionCard

                property real verticalOffset: 0

                x: (parent.width - width) / 2
                y: (parent.height - height) / 2 + verticalOffset
                color: "#111318"
                clip: true
                antialiasing: true

                Image {
                    anchors.fill: parent
                    source: root.transitionPortraitUrl
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: false
                    cache: true
                    smooth: true
                }

                Image {
                    id: transitionFullImage
                    anchors.fill: parent
                    source: root.transitionWallpaperUrl
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    cache: true
                    retainWhileLoading: true
                    smooth: true
                    sourceSize.width: Session.screenWidth
                    sourceSize.height: Session.screenHeight
                    opacity: status === Image.Ready ? 1 : 0

                    onStatusChanged: {
                        root.startSelectionTransitionIfReady()
                        root.finishSelectionIfReady()
                    }

                    Behavior on opacity {
                        NumberAnimation {
                            duration: 90
                            easing.type: Easing.OutCubic
                        }
                    }
                }

                Rectangle {
                    anchors.fill: parent
                    color: root.applicationFailed ? "#18000000" : "#00000000"

                    Behavior on color {
                        ColorAnimation { duration: 160 }
                    }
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
        const initialWallpaper = wallpaperModel.get(root.initialTargetIndex)
        root.transitionPortraitUrl = initialWallpaper.portraitUrl
        root.transitionWallpaperUrl = initialWallpaper.wallpaperUrl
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
