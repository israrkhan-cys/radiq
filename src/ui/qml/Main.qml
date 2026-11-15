import QtQuick
import QtQuick.Controls

Window {
    id: root
    width: 1280
    height: 720
    visible: false
    color: "transparent"
    title: "Radial Launcher Overlay"
    flags: Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint

    property int activeIndex: 0
    readonly property bool isSearching: appCatalog.searchQuery.length > 0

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
        scale: 0.95

        property bool active: false

        states: [
            State {
                name: "visible"
                when: root.visible && mainWrapper.active
                PropertyChanges { target: mainWrapper; opacity: 1; scale: 1.0 }
            },
            State {
                name: "hidden"
                when: !root.visible || !mainWrapper.active
                PropertyChanges { target: mainWrapper; opacity: 0; scale: 0.95 }
            }
        ]

        transitions: [
            Transition {
                from: "hidden"
                to: "visible"
                NumberAnimation { properties: "opacity,scale"; duration: config.animationDurationMs; easing.type: Easing.OutQuad }
            },
            Transition {
                from: "visible"
                to: "hidden"
                SequentialAnimation {
                    NumberAnimation { properties: "opacity,scale"; duration: config.animationDurationMs; easing.type: Easing.InQuad }
                    ScriptAction { script: { overlayController.finishHide(); } }
                }
            }
        ]

        // Background Scrim (clicking here closes launcher)
        Rectangle {
            anchors.fill: parent
            color: config.scrimColor // Semi-transparent scrim bound to config

            MouseArea {
                anchors.fill: parent
                onClicked: {
                    mainWrapper.active = false;
                }
            }
        }

        // Radial Wheel Container
        Item {
            id: wheelContainer
            anchors.centerIn: parent
            width: 600
            height: 600
            readonly property int wedgeCount: Math.min(isSearching ? appCatalog.count : appCatalog.wheelApps.length, 8)

            // Math helper for mapping mouse coordinate to wedge index
            function getSlotIndex(mx, my) {
                var dx = mx - wheelContainer.width / 2;
                var dy = my - wheelContainer.height / 2;
                var dist = Math.sqrt(dx * dx + dy * dy);
                if (dist < config.ringInnerRadius || dist > config.ringOuterRadius) {
                    return -1; // outside the ring
                }
                
                var angle = Math.atan2(dy, dx);
                if (wedgeCount === 0) {
                    return -1;
                }
                var step = 2 * Math.PI / wedgeCount;
                var normalizedAngle = angle + Math.PI / 2 + (step / 2);
                if (normalizedAngle < 0) {
                    normalizedAngle += 2 * Math.PI;
                }
                
                var idx = Math.floor(normalizedAngle / step) % wedgeCount;
                return idx;
            }

            // Mouse interaction area for the wedges
            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                
                onPositionChanged: function(mouse) {
                    var idx = wheelContainer.getSlotIndex(mouse.x, mouse.y);
                    if (idx !== -1) {
                        activeIndex = idx;
                    }
                }
                
                onClicked: function(mouse) {
                    var idx = wheelContainer.getSlotIndex(mouse.x, mouse.y);
                    if (idx !== -1) {
                        var desktopId = isSearching
                            ? appCatalog.desktopIdAt(idx)
                            : appCatalog.wheelApps[idx].desktopId;
                        appCatalog.launch(desktopId);
                        mainWrapper.active = false;
                    }
                }
            }

            // Wheel slots (Wedges and Icons)
            Repeater {
                model: isSearching ? appCatalog : appCatalog.wheelApps

                delegate: Item {
                    id: slot
                    anchors.fill: parent
                    visible: index < wheelContainer.wedgeCount

                    readonly property var appData: isSearching
                        ? ({
                            desktopId: model.desktopId,
                            name: model.name,
                            iconName: model.iconName,
                            firstLetter: model.firstLetter,
                            hasIcon: model.hasIcon
                        })
                        : modelData
                    readonly property bool isActive: index === activeIndex
                    readonly property real angleStep: 2 * Math.PI / wheelContainer.wedgeCount
                    readonly property real midAngle: -Math.PI / 2 + index * angleStep
                    
                    // Angles for Canvas (with a small gap)
                    readonly property real gapAngle: 0.03
                    readonly property real canvasStartAngle: midAngle - angleStep / 2 + gapAngle
                    readonly property real canvasEndAngle: midAngle + angleStep / 2 - gapAngle

                    // Canvas to draw the wedge segment
                    Canvas {
                        id: wedgeCanvas
                        anchors.fill: parent
                        
                        property color fillColor: isActive ? config.wedgeHighlightColor : config.wedgeColor
                        property color strokeColor: isActive ? config.borderHighlightColor : config.borderColor
                        property real scaleFactor: isActive ? 1.04 : 1.0
                        
                        Behavior on fillColor { ColorAnimation { duration: config.animationDurationMs } }
                        Behavior on strokeColor { ColorAnimation { duration: config.animationDurationMs } }
                        Behavior on scaleFactor { NumberAnimation { duration: config.animationDurationMs; easing.type: Easing.OutQuad } }
                        
                        onFillColorChanged: requestPaint()
                        onStrokeColorChanged: requestPaint()
                        onScaleFactorChanged: requestPaint()

                        onPaint: {
                            var ctx = getContext("2d");
                            ctx.reset();
                            ctx.clearRect(0, 0, width, height);
                            
                            var centerX = width / 2;
                            var centerY = height / 2;
                            
                            ctx.save();
                            if (scaleFactor !== 1.0) {
                                ctx.translate(centerX, centerY);
                                ctx.scale(scaleFactor, scaleFactor);
                                ctx.translate(-centerX, -centerY);
                            }
                            
                            var rInner = config.ringInnerRadius;
                            var rOuter = config.ringOuterRadius;
                            
                            ctx.beginPath();
                            ctx.arc(centerX, centerY, rOuter, canvasStartAngle, canvasEndAngle, false);
                            ctx.lineTo(centerX + rInner * Math.cos(canvasEndAngle), centerY + rInner * Math.sin(canvasEndAngle));
                            ctx.arc(centerX, centerY, rInner, canvasEndAngle, canvasStartAngle, true);
                            ctx.closePath();
                            
                            ctx.fillStyle = fillColor;
                            ctx.fill();
                            
                            ctx.lineWidth = isActive ? 2.5 : 1.5;
                            ctx.strokeStyle = strokeColor;
                            ctx.stroke();
                            
                            ctx.restore();
                        }
                    }

                    // Icon / Text Fallback positioned at wedge midpoint radius
                    Item {
                        id: iconContainer
                        width: config.iconSize
                        height: config.iconSize
                        
                        readonly property real radius: (config.ringInnerRadius + config.ringOuterRadius) / 2
                        scale: isActive ? 1.25 : 1.0
                        opacity: isActive ? 1.0 : (activeIndex === -1 ? 1.0 : 0.6)
                        
                        x: wheelContainer.width / 2 + radius * Math.cos(midAngle) - width / 2
                        y: wheelContainer.height / 2 + radius * Math.sin(midAngle) - height / 2
                        
                        Behavior on scale { NumberAnimation { duration: config.animationDurationMs; easing.type: Easing.OutQuad } }
                        Behavior on opacity { NumberAnimation { duration: config.animationDurationMs; easing.type: Easing.OutQuad } }

                        Image {
                            anchors.fill: parent
                            source: appData.hasIcon ? "image://appicon/" + appData.iconName : ""
                            visible: appData.hasIcon
                            fillMode: Image.PreserveAspectFit
                        }

                        Rectangle {
                            anchors.fill: parent
                            visible: !appData.hasIcon
                            color: "transparent"

                            Text {
                                anchors.centerIn: parent
                                text: appData.firstLetter
                                color: isActive ? config.borderHighlightColor : "white"
                                font.family: config.fontFamily
                                font.bold: true
                                font.pixelSize: config.iconSize * 0.45
                            }
                        }
                    }
                }
            }
        }

        // Inner Center Circle & Search Input (Stays in center)
        Rectangle {
            id: centerCircle
            anchors.centerIn: parent
            width: config.ringInnerRadius * 1.8
            height: config.ringInnerRadius * 1.8
            radius: width / 2
            color: "#1A1B26"
            border.color: searchField.activeFocus ? config.borderHighlightColor : config.borderColor
            border.width: 2
            
            Behavior on border.color { ColorAnimation { duration: config.animationDurationMs } }

            Column {
                anchors.centerIn: parent
                width: parent.width * 0.85
                spacing: 8

                // Highlighted App Name
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: activeIndex >= 0 && activeIndex < wheelContainer.wedgeCount
                          ? (isSearching ? appCatalog.nameAt(activeIndex) : appCatalog.wheelApps[activeIndex].name)
                          : ""
                    color: "white"
                    font.family: config.fontFamily
                    font.pixelSize: 14
                    font.bold: true
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    width: parent.width
                    opacity: isSearching ? 0.3 : 1.0
                    Behavior on opacity { NumberAnimation { duration: config.animationDurationMs } }
                }

                // Search Input Field
                TextField {
                    id: searchField
                    width: parent.width
                    height: 36
                    horizontalAlignment: TextInput.AlignHCenter
                    verticalAlignment: TextInput.AlignVCenter
                    font.family: config.fontFamily
                    font.pixelSize: 14
                    color: "white"
                    placeholderText: "Search..."
                    placeholderTextColor: "#565F89"

                    background: Rectangle {
                        color: "#24283B"
                        radius: 18
                        border.color: searchField.activeFocus ? config.borderHighlightColor : config.borderColor
                        border.width: 1
                    }

                    selectByMouse: true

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
                                activeIndex = (activeIndex + 1) % wheelContainer.wedgeCount;
                            }
                            event.accepted = true;
                        } else if (event.key === Qt.Key_Up || event.key === Qt.Key_Left) {
                            if (wheelContainer.wedgeCount > 0) {
                                activeIndex = (activeIndex - 1 + wheelContainer.wedgeCount) % wheelContainer.wedgeCount;
                            }
                            event.accepted = true;
                        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                            if (activeIndex >= 0 && activeIndex < wheelContainer.wedgeCount) {
                                var desktopId = isSearching
                                    ? appCatalog.desktopIdAt(activeIndex)
                                    : appCatalog.wheelApps[activeIndex].desktopId;
                                appCatalog.launch(desktopId);
                                mainWrapper.active = false;
                            }
                            event.accepted = true;
                        }
                    }

                    onTextChanged: {
                        appCatalog.searchQuery = text;
                        activeIndex = 0;
                    }
                }

                // Search Status / Count Hint
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: isSearching ? (appCatalog.count + " matches") : "Active slot"
                    color: "#565F89"
                    font.family: config.fontFamily
                    font.pixelSize: 11
                    horizontalAlignment: Text.AlignHCenter
                }
            }
        }
    }
}
