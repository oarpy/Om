// The login screen of the OM desktop shell (an SDDM theme for Qt 6).
// Look: the shell's wallpaper under an ink veil, the brand palette (lima
// #9BEB46, ink #141414, bone #F4F1E8) and its green-to-light-lime gradient as
// the only accent. Nothing else is drawn: no other colors, shadows or glows.
// Uses only what SDDM gives a theme: userModel, sessionModel, sddm, config and
// keyboard.
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    id: root
    width: 1280
    height: 800
    color: ink

    readonly property color lima: "#9BEB46"
    readonly property color ink: "#141414"
    readonly property color bone: "#F4F1E8"
    readonly property string textFont: config.fontFamily ? config.fontFamily.split(",")[0].trim() : "Inter"
    readonly property string titleFont: config.titleFontFamily ? config.titleFontFamily.split(",")[0].trim() : "Fredoka"

    function login() {
        if (user.currentText.length === 0 || password.text.length === 0)
            return
        failure.visible = false
        sddm.login(user.currentText, password.text, session.currentIndex)
    }

    Image {
        anchors.fill: parent
        source: config.background ? config.background : "assets/oms-mono.png"
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
    }
    Rectangle {
        anchors.fill: parent
        color: root.ink
        opacity: 0.55
    }

    // Clock and date.
    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: parent.height * 0.08
        spacing: 4
        Text {
            id: clock
            anchors.horizontalCenter: parent.horizontalCenter
            text: Qt.formatTime(new Date(), "HH:mm")
            color: root.bone
            font.family: root.titleFont
            font.pixelSize: 96
            font.weight: Font.DemiBold
        }
        Text {
            id: dateText
            anchors.horizontalCenter: parent.horizontalCenter
            text: Qt.formatDate(new Date(), "dddd, d MMMM")
            color: root.bone
            font.family: root.textFont
            font.pixelSize: 22
        }
    }
    Timer {
        interval: 1000
        running: true
        repeat: true
        onTriggered: {
            clock.text = Qt.formatTime(new Date(), "HH:mm")
            dateText.text = Qt.formatDate(new Date(), "dddd, d MMMM")
        }
    }

    // The form.
    Rectangle {
        anchors.centerIn: parent
        width: 380
        height: form.implicitHeight + 64
        radius: 16
        color: Qt.rgba(20 / 255, 20 / 255, 20 / 255, 0.88)

        ColumnLayout {
            id: form
            anchors.fill: parent
            anchors.margins: 32
            spacing: 14

            Image {
                Layout.alignment: Qt.AlignHCenter
                source: "assets/om-symbol-white.svg"
                sourceSize.width: 72
                sourceSize.height: 72
            }

            ComboBox {
                id: user
                Layout.fillWidth: true
                model: userModel
                textRole: "name"
                currentIndex: userModel.lastIndex >= 0 ? userModel.lastIndex : 0
                font.family: root.textFont
                contentItem: Text {
                    leftPadding: 12
                    text: user.displayText
                    color: root.bone
                    font: user.font
                    verticalAlignment: Text.AlignVCenter
                }
                background: Rectangle {
                    implicitHeight: 44
                    radius: 8
                    color: "transparent"
                    border.color: root.bone
                    border.width: 1
                }
            }

            Item {
                Layout.fillWidth: true
                implicitHeight: 46
                TextField {
                    id: password
                    anchors.fill: parent
                    echoMode: TextInput.Password
                    placeholderText: qsTr("Password")
                    placeholderTextColor: root.bone
                    color: root.bone
                    font.family: root.textFont
                    leftPadding: 12
                    focus: true
                    onAccepted: root.login()
                    background: Rectangle {
                        radius: 8
                        color: "transparent"
                        border.color: root.bone
                        border.width: 1
                    }
                }
                // The accent: the brand gradient, under the field while it has focus.
                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: 3
                    radius: 2
                    visible: password.activeFocus
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0.0; color: "#2FD158" }
                        GradientStop { position: 1.0; color: "#D7FF3C" }
                    }
                }
            }

            Text {
                id: failure
                Layout.alignment: Qt.AlignHCenter
                visible: false
                text: qsTr("Wrong password. Try again.")
                color: root.bone
                font.family: root.textFont
                font.pixelSize: 15
            }

            ComboBox {
                id: session
                Layout.fillWidth: true
                model: sessionModel
                textRole: "name"
                currentIndex: sessionModel.lastIndex >= 0 ? sessionModel.lastIndex : 0
                font.family: root.textFont
                contentItem: Text {
                    leftPadding: 12
                    text: session.displayText
                    color: root.bone
                    font: session.font
                    verticalAlignment: Text.AlignVCenter
                }
                background: Rectangle {
                    implicitHeight: 40
                    radius: 8
                    color: "transparent"
                    border.color: root.bone
                    border.width: 1
                }
            }

            Button {
                Layout.fillWidth: true
                text: qsTr("Log in")
                font.family: root.textFont
                font.weight: Font.DemiBold
                onClicked: root.login()
                contentItem: Text {
                    text: parent.text
                    color: root.ink
                    font: parent.font
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
                background: Rectangle {
                    implicitHeight: 46
                    radius: 8
                    color: root.lima
                }
            }
        }
    }

    // Keyboard layout, when there is more than one.
    Text {
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        anchors.margins: 24
        visible: keyboard.layouts.length > 1
        text: keyboard.layouts.length > 1 ? keyboard.layouts[keyboard.currentLayout].shortName : ""
        color: root.bone
        font.family: root.textFont
        font.pixelSize: 16
    }

    // Power.
    Row {
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: 24
        spacing: 12
        Repeater {
            model: [
                { label: qsTr("Suspend"), can: sddm.canSuspend, run: function () { sddm.suspend() } },
                { label: qsTr("Restart"), can: sddm.canReboot, run: function () { sddm.reboot() } },
                { label: qsTr("Shut down"), can: sddm.canPowerOff, run: function () { sddm.powerOff() } }
            ]
            delegate: Button {
                required property var modelData
                visible: modelData.can
                text: modelData.label
                font.family: root.textFont
                onClicked: modelData.run()
                contentItem: Text {
                    text: parent.text
                    color: root.bone
                    font: parent.font
                    horizontalAlignment: Text.AlignHCenter
                }
                background: Rectangle {
                    implicitHeight: 36
                    radius: 8
                    color: "transparent"
                    border.color: root.bone
                    border.width: 1
                }
            }
        }
    }

    Connections {
        target: sddm
        function onLoginFailed() {
            failure.visible = true
            password.text = ""
            password.forceActiveFocus()
        }
    }

    Component.onCompleted: password.forceActiveFocus()
}
