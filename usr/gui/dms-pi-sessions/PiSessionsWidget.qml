import QtQuick
import Quickshell
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Modules.Plugins

PluginComponent {
    id: root

    layerNamespacePlugin: "pi-sessions"
    popoutWidth: 460

    property var sessions: PluginService.getGlobalVar("piSessions", "sessions", []) || []
    readonly property string homeDir: Quickshell.env("HOME") || ""

    Connections {
        target: PluginService
        function onGlobalVarChanged(pid, varName) {
            if (pid === "piSessions" && varName === "sessions") {
                root.sessions = PluginService.getGlobalVar("piSessions", "sessions", []) || [];
            }
        }
    }

    function statusColor(state) {
        switch (state) {
        case "working":
            return Theme.primary;
        case "waiting":
            return Theme.warning;
        case "unseen":
            return Theme.success;
        case "disconnected":
            return Theme.error;
        default:
            return Theme.onSurfaceVariant;
        }
    }

    function statusLabel(state) {
        switch (state) {
        case "working":
            return "Working";
        case "waiting":
            return "Waiting";
        case "unseen":
            return "Done";
        case "disconnected":
            return "Disconnected";
        default:
            return "Idle";
        }
    }

    function statusIcon(state) {
        switch (state) {
        case "working":
            return "autorenew";
        case "waiting":
            return "help";
        case "unseen":
            return "mark_chat_unread";
        case "disconnected":
            return "link_off";
        default:
            return "terminal";
        }
    }

    function canFocus(session) {
        return !!(session && session.kitty && session.kitty.pid && session.state !== "disconnected");
    }

    function shortPath(path) {
        if (!path)
            return "";
        if (root.homeDir && path.startsWith(root.homeDir))
            return "~" + path.slice(root.homeDir.length);
        return path;
    }

    function formatTokens(value) {
        if (value === null || value === undefined)
            return "—";
        if (value < 1000)
            return String(value);
        return (value < 10000 ? (value / 1000).toFixed(1) : Math.round(value / 1000)) + "k";
    }

    function formatContext(session) {
        if (!session.contextWindow)
            return "Context unavailable";
        if (session.contextTokens === null || session.contextTokens === undefined)
            return "Context — / " + formatTokens(session.contextWindow);
        const pct = Math.round((session.contextTokens / session.contextWindow) * 100);
        return "Context " + formatTokens(session.contextTokens) + " / " + formatTokens(session.contextWindow) + " (" + pct + "%)";
    }

    function findNiriWindowForSession(session) {
        if (!session || !session.kitty || !session.kitty.pid)
            return null;
        const wins = NiriService.windows || [];
        const matches = wins.filter(w => w && w.pid === session.kitty.pid);
        if (matches.length === 0)
            return null;
        if (matches.length === 1)
            return matches[0];

        const hints = [];
        if (session.name)
            hints.push(session.name.toLowerCase());
        const shortCwd = shortPath(session.cwd);
        if (shortCwd)
            hints.push(shortCwd.toLowerCase());
        const base = session.cwd ? session.cwd.split("/").pop() : "";
        if (base)
            hints.push(base.toLowerCase());

        for (const hint of hints) {
            const found = matches.find(w => (w.title || "").toLowerCase().indexOf(hint) >= 0);
            if (found)
                return found;
        }
        return matches[0];
    }

    function focusSession(session) {
        if (!canFocus(session))
            return false;

        let focused = false;
        if (session.kitty.listenOn && session.kitty.windowId) {
            Quickshell.execDetached([
                "kitty", "@",
                "--to", session.kitty.listenOn,
                "focus-window",
                "--match", "id:" + session.kitty.windowId
            ]);
            focused = true;
        }

        const win = findNiriWindowForSession(session);
        if (win && win.id !== undefined && win.id !== null) {
            NiriService.focusWindow(win.id);
            focused = true;
        }

        return focused;
    }

    function summaryDotSessions() {
        const list = root.sessions || [];
        if (list.length <= 4)
            return list;
        return list.slice(0, 4);
    }

    horizontalBarPill: Component {
        Row {
            spacing: Theme.spacingXS

            DIcon {
                name: "terminal"
                size: root.iconSize
                color: root.sessions.length > 0 ? Theme.onSurface : Theme.onSurfaceVariant
                anchors.verticalCenter: parent.verticalCenter
            }

            Repeater {
                model: root.summaryDotSessions()
                Rectangle {
                    width: 7
                    height: 7
                    radius: 4
                    color: root.statusColor(modelData.state)
                    anchors.verticalCenter: parent.verticalCenter
                }
            }

            StyledText {
                visible: root.sessions.length > 0
                text: String(root.sessions.length)
                font.pixelSize: Theme.fontSizeSmall
                font.weight: Font.DemiBold
                color: Theme.onSurface
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }

    verticalBarPill: Component {
        Column {
            spacing: Theme.spacingXS

            DIcon {
                name: "terminal"
                size: root.iconSize
                color: root.sessions.length > 0 ? Theme.onSurface : Theme.onSurfaceVariant
                anchors.horizontalCenter: parent.horizontalCenter
            }

            StyledText {
                visible: root.sessions.length > 0
                text: String(root.sessions.length)
                font.pixelSize: Theme.fontSizeSmall
                font.weight: Font.DemiBold
                color: Theme.onSurface
                anchors.horizontalCenter: parent.horizontalCenter
            }
        }
    }

    popoutContent: Component {
        PopoutComponent {
            id: popoutColumn

            headerText: "Pi Sessions (" + root.sessions.length + ")"
            detailsText: root.sessions.length > 0
                ? "↑/↓ select · Enter focus Kitty tab · Esc close"
                : "No live Kitty Pi TUI sessions."

            property int selectedIndex: root.sessions.length > 0 ? 0 : -1

            function clampSelection() {
                const count = root.sessions.length;
                if (count === 0) {
                    selectedIndex = -1;
                } else if (selectedIndex < 0 || selectedIndex >= count) {
                    selectedIndex = 0;
                }
            }

            function moveSelection(delta) {
                const count = root.sessions.length;
                if (count === 0)
                    return;
                if (selectedIndex < 0)
                    selectedIndex = delta > 0 ? 0 : count - 1;
                else
                    selectedIndex = (selectedIndex + delta + count) % count;
                if (sessionList)
                    sessionList.positionViewAtIndex(selectedIndex, ListView.Contain);
            }

            function activateIndex(index) {
                if (index < 0 || index >= root.sessions.length)
                    return;
                const session = root.sessions[index];
                if (root.focusSession(session) && popoutColumn.closePopout) {
                    popoutColumn.closePopout();
                }
            }

            Connections {
                target: root
                function onSessionsChanged() {
                    popoutColumn.clampSelection();
                }
            }

            Connections {
                target: popoutColumn.parentPopout
                ignoreUnknownSignals: true
                function onShouldBeVisibleChanged() {
                    if (popoutColumn.parentPopout && popoutColumn.parentPopout.shouldBeVisible) {
                        popoutColumn.selectedIndex = root.sessions.length > 0 ? 0 : -1;
                        Qt.callLater(() => keyScope.forceActiveFocus());
                    }
                }
            }

            FocusScope {
                id: keyScope
                width: parent.width
                implicitHeight: root.sessions.length > 0
                    ? Math.min(440, Math.max(108, sessionList.contentHeight))
                    : 64
                focus: true

                Component.onCompleted: {
                    Qt.callLater(() => keyScope.forceActiveFocus());
                }

                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Down || event.key === Qt.Key_J || event.key === Qt.Key_Tab) {
                        popoutColumn.moveSelection(1);
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Up || event.key === Qt.Key_K || event.key === Qt.Key_Backtab) {
                        popoutColumn.moveSelection(-1);
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                        popoutColumn.activateIndex(popoutColumn.selectedIndex);
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Escape) {
                        if (popoutColumn.closePopout)
                            popoutColumn.closePopout();
                        event.accepted = true;
                    }
                }

                StyledText {
                    visible: root.sessions.length === 0
                    anchors.centerIn: parent
                    width: parent.width - Theme.spacingM * 2
                    text: "Start Pi inside Kitty to see sessions here."
                    color: Theme.onSurfaceVariant
                    font.pixelSize: Theme.fontSizeMedium
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                }

                ListView {
                    id: sessionList
                    visible: root.sessions.length > 0
                    anchors.fill: parent
                    clip: true
                    spacing: Theme.spacingS
                    model: root.sessions

                    delegate: Rectangle {
                        id: card
                        required property var modelData
                        required property int index

                        readonly property bool focusable: root.canFocus(modelData)
                        readonly property bool isSelected: popoutColumn.selectedIndex === index
                        readonly property color stateCol: root.statusColor(modelData.state)

                        width: sessionList.width
                        implicitHeight: cardColumn.implicitHeight + Theme.spacingS * 2
                        radius: Theme.cornerRadius
                        color: {
                            if (isSelected)
                                return Theme.withAlpha(Theme.primary, 0.22);
                            if (mouseArea.containsMouse && focusable)
                                return Theme.chipSurface;
                            return Theme.cardSurface;
                        }
                        border.width: isSelected ? 2 : 1
                        border.color: isSelected ? Theme.primary : Theme.outlineVariant

                        Column {
                            id: cardColumn
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: Theme.spacingS
                            spacing: 4

                            Row {
                                width: parent.width
                                spacing: Theme.spacingXS

                                DIcon {
                                    name: root.statusIcon(card.modelData.state)
                                    size: Theme.iconSizeSmall
                                    color: card.stateCol
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                StyledText {
                                    width: Math.max(60, parent.width - Theme.iconSizeSmall - statusBadge.implicitWidth - Theme.spacingXS * 2)
                                    text: card.modelData.name || "Pi"
                                    font.pixelSize: Theme.fontSizeMedium
                                    font.weight: Font.DemiBold
                                    color: Theme.onSurface
                                    elide: Text.ElideRight
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                StyledText {
                                    id: statusBadge
                                    text: card.focusable
                                        ? root.statusLabel(card.modelData.state)
                                        : root.statusLabel(card.modelData.state) + " · No focus"
                                    font.pixelSize: Theme.fontSizeSmall
                                    font.weight: Font.Medium
                                    color: card.stateCol
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                            }

                            StyledText {
                                width: parent.width
                                text: root.shortPath(card.modelData.cwd)
                                font.pixelSize: Theme.fontSizeSmall
                                color: Theme.onSurfaceVariant
                                elide: Text.ElideMiddle
                            }

                            StyledText {
                                width: parent.width
                                text: (card.modelData.model || "No model selected") + " · " + root.formatContext(card.modelData)
                                font.pixelSize: Theme.fontSizeSmall
                                color: Theme.onSurfaceVariant
                                elide: Text.ElideRight
                            }

                            StyledText {
                                visible: !!(card.modelData.recentPrompt && card.modelData.recentPrompt.length > 0)
                                width: parent.width
                                text: "Recent: " + (card.modelData.recentPrompt || "")
                                font.pixelSize: Theme.fontSizeSmall
                                color: Theme.onSurface
                                elide: Text.ElideRight
                            }
                        }

                        MouseArea {
                            id: mouseArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: card.focusable ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onEntered: popoutColumn.selectedIndex = card.index
                            onClicked: popoutColumn.activateIndex(card.index)
                        }
                    }
                }
            }
        }
    }
}
