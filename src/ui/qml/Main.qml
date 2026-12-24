pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Shapes
import QtQuick.Effects

Window {
    id: root
    width: 1280
    height: 720
    visible: false
    color: "transparent"
    title: "Radial Launcher Overlay"
    flags: Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint

    property int activeIndex: 0
    readonly property bool isSearching: appCatalog.searchQuery.trim().length > 0

    function contrastColorFor(bgColor) {
        var c = Qt.color(bgColor);
        var luminance = 0.299 * c.r + 0.587 * c.g + 0.114 * c.b;
        return luminance > 0.55 ? config.selectedIconColor : config.primaryIconColor;
    }

    function launchActiveSlot() {
        var app = wheelContainer.slotApp(activeIndex);
        if (!app || !app.desktopId) {
            return;
        }
        appCatalog.launch(app.desktopId);
        mainWrapper.active = false;
    }

    onVisibleChanged: {
        if (visible) {
            appCatalog.refreshIfStale();
            searchField.text = "";
            appCatalog.searchQuery = "";
            activeIndex = 0;
            mainWrapper.active = true;
            searchField.forceActiveFocus();
        }
    }

    Connections {
        target: overlayController
        function onCloseRequested() {
            mainWrapper.active = false;
        }
    }

    Item {
        id: mainWrapper
        anchors.fill: parent
        opacity: 0
        scale: 0.97

        property bool active: false

        states: [
            State {
                name: "visible"
                when: root.visible && mainWrapper.active
                PropertyChanges {
                    mainWrapper.opacity: 1
                    mainWrapper.scale: 1.0
                }
            },
            State {
                name: "hidden"
                when: !root.visible || !mainWrapper.active
                PropertyChanges {
                    mainWrapper.opacity: 0
                    mainWrapper.scale: 0.97
                }
            }
        ]

        transitions: [
            Transition {
                from: "hidden"
                to: "visible"
                NumberAnimation {
                    properties: "opacity,scale"
                    duration: config.animationDurationMs
                    easing.type: Easing.OutCubic
                }
            },
            Transition {
                from: "visible"
                to: "hidden"
                SequentialAnimation {
                    NumberAnimation {
                        properties: "opacity,scale"
                        duration: config.animationDurationMs
                        easing.type: Easing.InCubic
                    }
                    ScriptAction { script: { overlayController.finishHide(); } }
                }
            }
        ]

        // Transparent click-outside catcher (desktop remains untouched)
        MouseArea {
            anchors.fill: parent
            onClicked: mainWrapper.active = false
        }

        // Responsive radial wheel container
        Item {
            id: wheelContainer
            anchors.centerIn: parent

            readonly property real activeOutset: 5
            readonly property real wheelMargin: 12
            readonly property real radialGapPx: 3
            readonly property real innerRadius: Math.max(24, config.ringInnerRadius)
            readonly property real outerRadius: Math.max(innerRadius + 24, config.ringOuterRadius)
            readonly property real iconDim: Math.max(16, config.iconSize)
            readonly property real wheelDiameter: (outerRadius + activeOutset + wheelMargin) * 2

            width: wheelDiameter
            height: wheelDiameter

            readonly property int wedgeCount: Math.min(root.isSearching ? appCatalog.count : appCatalog.wheelApps.length, 8)
            readonly property var activeApp: slotApp(root.activeIndex)

            function slotApp(idx) {
                var _query = appCatalog.searchQuery;
                var _count = appCatalog.count;
                var _wheel = appCatalog.wheelApps;
                if (idx < 0 || idx >= wedgeCount) {
                    return null;
                }
                return _query.trim().length > 0 ? appCatalog.filteredAppAt(idx) : _wheel[idx];
            }

            function getSlotIndex(mx, my) {
                if (wedgeCount <= 0) {
                    return -1;
                }
                var dx = mx - width / 2;
                var dy = my - height / 2;
                var dist = Math.sqrt(dx * dx + dy * dy);
                if (dist < innerRadius || dist > outerRadius + activeOutset) {
                    return -1;
                }

                var angle = Math.atan2(dy, dx);
                var step = 2 * Math.PI / wedgeCount;
                var normalizedAngle = angle + Math.PI / 2 + (step / 2);
                if (normalizedAngle < 0) {
                    normalizedAngle += 2 * Math.PI;
                }
                return Math.floor(normalizedAngle / step) % wedgeCount;
            }

            MouseArea {
                anchors.fill: parent
                hoverEnabled: true

                onPositionChanged: function(mouse) {
                    var idx = wheelContainer.getSlotIndex(mouse.x, mouse.y);
                    if (idx !== -1) {
                        root.activeIndex = idx;
                    }
                }

                onClicked: function(mouse) {
                    var idx = wheelContainer.getSlotIndex(mouse.x, mouse.y);
                    if (idx !== -1) {
                        root.activeIndex = idx;
                        root.launchActiveSlot();
                    } else {
                        mainWrapper.active = false;
                    }
                }
            }

            // Pooled 8-slot wheel (avoids creating/destroying delegates or Canvas buffers during search)
            Repeater {
                model: 8

                delegate: Item {
                    id: slot
                    required property int index
                    anchors.fill: parent
                    visible: index < wheelContainer.wedgeCount
                    z: isActive ? 2 : 1

                    readonly property var appData: wheelContainer.slotApp(index)
                    readonly property bool isActive: index === root.activeIndex && visible
                    readonly property int countSafe: Math.max(1, wheelContainer.wedgeCount)
                    readonly property real cx: wheelContainer.width / 2
                    readonly property real cy: wheelContainer.height / 2
                    readonly property real rInner: wheelContainer.innerRadius
                    readonly property real rOuterTarget: wheelContainer.outerRadius + (isActive ? wheelContainer.activeOutset : 0)
                    property real rOuter: rOuterTarget

                    Behavior on rOuter {
                        NumberAnimation {
                            duration: config.animationDurationMs
                            easing.type: Easing.OutCubic
                        }
                    }

                    readonly property real halfStep: Math.PI / countSafe
                    readonly property real midAngle: -Math.PI / 2 + index * (2 * Math.PI / countSafe)
                    readonly property real halfGap: wheelContainer.radialGapPx / 2
                    readonly property real outerDelta: Math.min(halfStep * 0.85, Math.asin(Math.min(0.9, halfGap / Math.max(1, rOuter))))
                    readonly property real innerDelta: Math.min(halfStep * 0.85, Math.asin(Math.min(0.9, halfGap / Math.max(1, rInner))))

                    readonly property real startOuter: midAngle - halfStep + outerDelta
                    readonly property real endOuter: midAngle + halfStep - outerDelta
                    readonly property real startInner: midAngle - halfStep + innerDelta
                    readonly property real endInner: midAngle + halfStep - innerDelta

                    readonly property real radToDeg: 180 / Math.PI
                    readonly property real startOuterDeg: startOuter * radToDeg
                    readonly property real outerSweepDeg: (endOuter - startOuter) * radToDeg
                    readonly property real endInnerDeg: endInner * radToDeg
                    readonly property real innerSweepDeg: (startInner - endInner) * radToDeg

                    readonly property color sectorFill: isActive ? config.wedgeHighlightColor : config.wedgeColor
                    readonly property color sectorBorder: isActive ? config.borderHighlightColor : config.borderColor

                    Shape {
                        id: wedgeShape
                        anchors.fill: parent
                        visible: slot.visible && wheelContainer.wedgeCount >= 2
                        preferredRendererType: Shape.CurveRenderer

                        ShapePath {
                            id: wedgePath
                            fillColor: slot.sectorFill
                            strokeColor: slot.sectorBorder
                            strokeWidth: slot.isActive ? 1.25 : 1.0
                            joinStyle: ShapePath.BevelJoin

                            Behavior on fillColor { ColorAnimation { duration: config.animationDurationMs } }
                            Behavior on strokeColor { ColorAnimation { duration: config.animationDurationMs } }

                            startX: slot.cx + slot.rOuter * Math.cos(slot.startOuter)
                            startY: slot.cy + slot.rOuter * Math.sin(slot.startOuter)

                            PathAngleArc {
                                centerX: slot.cx
                                centerY: slot.cy
                                radiusX: slot.rOuter
                                radiusY: slot.rOuter
                                startAngle: slot.startOuterDeg
                                sweepAngle: slot.outerSweepDeg
                                moveToStart: false
                            }
                            PathLine {
                                x: slot.cx + slot.rInner * Math.cos(slot.endInner)
                                y: slot.cy + slot.rInner * Math.sin(slot.endInner)
                            }
                            PathAngleArc {
                                centerX: slot.cx
                                centerY: slot.cy
                                radiusX: slot.rInner
                                radiusY: slot.rInner
                                startAngle: slot.endInnerDeg
                                sweepAngle: slot.innerSweepDeg
                                moveToStart: false
                            }
                            PathLine {
                                x: wedgePath.startX
                                y: wedgePath.startY
                            }
                        }
                    }

                    Shape {
                        id: singleRingShape
                        anchors.fill: parent
                        visible: slot.visible && wheelContainer.wedgeCount === 1 && index === 0
                        preferredRendererType: Shape.CurveRenderer

                        ShapePath {
                            fillColor: slot.sectorFill
                            strokeColor: slot.sectorBorder
                            strokeWidth: slot.isActive ? 1.25 : 1.0
                            fillRule: ShapePath.OddEvenFill

                            Behavior on fillColor { ColorAnimation { duration: config.animationDurationMs } }
                            Behavior on strokeColor { ColorAnimation { duration: config.animationDurationMs } }

                            startX: slot.cx + slot.rOuter
                            startY: slot.cy

                            PathAngleArc {
                                centerX: slot.cx
                                centerY: slot.cy
                                radiusX: slot.rOuter
                                radiusY: slot.rOuter
                                startAngle: 0
                                sweepAngle: 180
                                moveToStart: false
                            }
                            PathAngleArc {
                                centerX: slot.cx
                                centerY: slot.cy
                                radiusX: slot.rOuter
                                radiusY: slot.rOuter
                                startAngle: 180
                                sweepAngle: 180
                                moveToStart: false
                            }
                            PathAngleArc {
                                centerX: slot.cx
                                centerY: slot.cy
                                radiusX: slot.rInner
                                radiusY: slot.rInner
                                startAngle: 0
                                sweepAngle: 180
                                moveToStart: true
                            }
                            PathAngleArc {
                                centerX: slot.cx
                                centerY: slot.cy
                                radiusX: slot.rInner
                                radiusY: slot.rInner
                                startAngle: 180
                                sweepAngle: 180
                                moveToStart: false
                            }
                        }
                    }

                    // Application icon / monogram centered on sector radial midpoint
                    Item {
                        id: iconContainer
                        width: wheelContainer.iconDim
                        height: wheelContainer.iconDim

                        readonly property real iconRadius: (slot.rInner + slot.rOuter) / 2
                        x: slot.cx + iconRadius * Math.cos(slot.midAngle) - width / 2
                        y: slot.cy + iconRadius * Math.sin(slot.midAngle) - height / 2

                        scale: slot.isActive ? 1.07 : 1.0
                        opacity: slot.isActive ? 1.0 : 0.85

                        Behavior on scale {
                            NumberAnimation {
                                duration: config.animationDurationMs
                                easing.type: Easing.OutCubic
                            }
                        }
                        Behavior on opacity {
                            NumberAnimation {
                                duration: config.animationDurationMs
                                easing.type: Easing.OutCubic
                            }
                        }

                        Image {
                            anchors.fill: parent
                            source: slot.appData && slot.appData.hasIcon ? "image://appicon/" + slot.appData.iconName : ""
                            visible: slot.appData ? slot.appData.hasIcon : false
                            fillMode: Image.PreserveAspectFit
                            sourceSize: Qt.size(wheelContainer.iconDim * 2, wheelContainer.iconDim * 2)
                            smooth: true
                            mipmap: true
                        }

                        Rectangle {
                            anchors.centerIn: parent
                            width: wheelContainer.iconDim * 0.78
                            height: width
                            radius: width / 2
                            visible: slot.appData ? !slot.appData.hasIcon : false
                            color: "transparent"
                            border.width: 1
                            border.color: slot.isActive ? root.contrastColorFor(config.wedgeHighlightColor) : config.borderColor

                            Text {
                                anchors.centerIn: parent
                                text: slot.appData ? slot.appData.firstLetter : ""
                                color: slot.isActive ? root.contrastColorFor(config.wedgeHighlightColor) : config.primaryIconColor
                                font.family: config.fontFamily
                                font.weight: Font.Medium
                                font.pixelSize: wheelContainer.iconDim * 0.36
                            }
                        }
                    }
                }
            }
        }

        // Minimal central hub: localized shadow, selected app icon, name, search, and launch hint
        Item {
            id: centerCircle
            anchors.centerIn: parent
            width: Math.max(64, wheelContainer.innerRadius * 1.8)
            height: width

            Rectangle {
                id: centerBg
                anchors.fill: parent
                radius: width / 2
                color: config.secondarySurfaceColor
                border.color: searchField.activeFocus ? "#4A4A4A" : config.borderColor
                border.width: 1
                visible: false

                Behavior on border.color { ColorAnimation { duration: config.animationDurationMs } }
            }

            MultiEffect {
                source: centerBg
                anchors.fill: centerBg
                shadowEnabled: true
                shadowColor: "#66000000"
                shadowBlur: 0.45
                shadowVerticalOffset: 3
                shadowHorizontalOffset: 0
                autoPaddingEnabled: true
            }

            MouseArea {
                anchors.fill: parent
                onClicked: searchField.forceActiveFocus()
            }

            Column {
                anchors.centerIn: parent
                width: parent.width * 0.74
                spacing: 5

                // Selected application icon
                Item {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 22
                    height: 22
                    opacity: wheelContainer.activeApp ? 1.0 : 0.0

                    Image {
                        anchors.fill: parent
                        source: wheelContainer.activeApp && wheelContainer.activeApp.hasIcon
                                ? "image://appicon/" + wheelContainer.activeApp.iconName
                                : ""
                        visible: wheelContainer.activeApp ? wheelContainer.activeApp.hasIcon : false
                        fillMode: Image.PreserveAspectFit
                        sourceSize: Qt.size(44, 44)
                        smooth: true
                        mipmap: true
                    }

                    Rectangle {
                        anchors.fill: parent
                        radius: width / 2
                        visible: wheelContainer.activeApp ? !wheelContainer.activeApp.hasIcon : false
                        color: "transparent"
                        border.width: 1
                        border.color: config.borderColor

                        Text {
                            anchors.centerIn: parent
                            text: wheelContainer.activeApp ? wheelContainer.activeApp.firstLetter : ""
                            color: config.primaryIconColor
                            font.family: config.fontFamily
                            font.weight: Font.Medium
                            font.pixelSize: 10
                        }
                    }
                }

                // Selected application name
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width
                    text: wheelContainer.activeApp
                          ? wheelContainer.activeApp.name
                          : (root.isSearching ? "No matches" : "")
                    color: wheelContainer.activeApp ? config.primaryTextColor : config.secondaryTextColor
                    font.family: config.fontFamily
                    font.pixelSize: 13
                    font.weight: Font.Medium
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                }

                // Clean hairline search field
                TextField {
                    id: searchField
                    width: parent.width
                    height: 26
                    horizontalAlignment: TextInput.AlignHCenter
                    verticalAlignment: TextInput.AlignVCenter
                    font.family: config.fontFamily
                    font.pixelSize: 13
                    color: config.primaryTextColor
                    placeholderText: "Search"
                    placeholderTextColor: config.secondaryTextColor
                    selectionColor: config.primaryTextColor
                    selectedTextColor: config.selectedIconColor
                    selectByMouse: true
                    topPadding: 0
                    bottomPadding: 4
                    leftPadding: 4
                    rightPadding: 4

                    background: Item {
                        Rectangle {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            height: 1
                            color: (searchField.activeFocus || searchField.text.length > 0)
                                   ? config.wedgeHighlightColor
                                   : config.borderColor

                            Behavior on color { ColorAnimation { duration: config.animationDurationMs } }
                        }
                    }

                    Keys.onPressed: function(event) {
                        if (event.key === Qt.Key_Escape) {
                            if (text.length > 0) {
                                text = "";
                            } else {
                                mainWrapper.active = false;
                            }
                            event.accepted = true;
                        } else if (event.key === Qt.Key_Down || event.key === Qt.Key_Right) {
                            if (wheelContainer.wedgeCount > 0) {
                                root.activeIndex = (root.activeIndex + 1) % wheelContainer.wedgeCount;
                            }
                            event.accepted = true;
                        } else if (event.key === Qt.Key_Up || event.key === Qt.Key_Left) {
                            if (wheelContainer.wedgeCount > 0) {
                                root.activeIndex = (root.activeIndex - 1 + wheelContainer.wedgeCount) % wheelContainer.wedgeCount;
                            }
                            event.accepted = true;
                        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                            root.launchActiveSlot();
                            event.accepted = true;
                        }
                    }

                    onTextChanged: {
                        appCatalog.searchQuery = text;
                        root.activeIndex = 0;
                    }
                }

                // Understated launch hint
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width
                    text: wheelContainer.activeApp ? "Enter to launch" : ""
                    color: config.secondaryTextColor
                    font.family: config.fontFamily
                    font.pixelSize: 10
                    horizontalAlignment: Text.AlignHCenter
                    opacity: wheelContainer.activeApp ? 1.0 : 0.0

                    Behavior on opacity { NumberAnimation { duration: config.animationDurationMs } }
                }
            }
        }
    }
}
