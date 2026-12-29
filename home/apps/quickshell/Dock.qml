import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Pipewire
import Quickshell.Wayland
import Quickshell.Widgets

// The dock at the bottom edge of every screen: the Vicinae launcher, the pinned
// applications, a separator, and the running applications that are not pinned,
// with a dot per window up to three, and a line for more. Icons near the pointer
// grow; icons can be dragged to a new place, and a running one dragged among the
// pinned ones is pinned. A right click opens the application's menu, a card that
// grows out of the dock. Hovering an application with several windows fans out
// a live picture of each in an arc above its icon; a click on one focuses that
// window, a right click offers to close it. A speaker on an icon marks an
// application playing sound; a click on it mutes or unmutes the application,
// and the one on an arc tile only that window.
Scope {
    id: root

    property var pinned: []
    readonly property var windows: ToplevelManager.toplevels.values
    readonly property var running: windows.map(w => appKey(w)).filter((key, i, keys) => keys.indexOf(key) === i)
    readonly property var unpinned: running.filter(key => !pinned.includes(key))

    // The desktop entry a window belongs to, or its app id when none matches.
    // Quickshell reads the desktop entries after it starts, and its lookups do
    // not notify; reading the entry list makes every binding that calls this
    // look again once the entries are there.
    function appKey(window): string {
        DesktopEntries.applications.values;
        return DesktopEntries.heuristicLookup(window.appId)?.id ?? window.appId;
    }

    function windowsOf(id): var {
        return windows.filter(w => appKey(w) === id);
    }

    // Through UWSM, so the application runs in a unit of its own and is not
    // stopped with quickshell.service
    function launch(id): void {
        Quickshell.execDetached(["uwsm", "app", "--", id + ".desktop"]);
    }

    function setPinned(list): void {
        pinned = list;
        dockState.pinned = list;
        stateFile.writeAdapter();
    }

    function movePinned(from, to): void {
        const list = pinned.slice();
        list.splice(to, 0, ...list.splice(from, 1));
        setPinned(list);
    }

    function pin(id, at): void {
        if (pinned.includes(id))
            return;
        const list = pinned.slice();
        list.splice(at, 0, id);
        setPinned(list);
    }

    function unpin(id): void {
        setPinned(pinned.filter(p => p !== id));
    }

    // Starts the application, or focuses its window; with one of its windows
    // already focused, the next one
    function focusOrCycle(id): void {
        const list = windowsOf(id);
        if (list.length === 0) {
            launch(id);
            return;
        }
        list[(list.findIndex(w => w.activated) + 1) % list.length].activate();
    }

    // Audio output streams, and those a link is feeding now
    readonly property var streams: Pipewire.nodes.values.filter(n => n.isStream)
    readonly property var audioStreams: streams.filter(n => n.properties["media.class"] === "Stream/Output/Audio")
    readonly property var playingStreams: Pipewire.linkGroups.values.filter(g => g.state === PwLinkState.Active).map(g => g.source).filter(n => audioStreams.includes(n))
    // Hyprland's process id of each window, in the order of windows
    readonly property var windowPids: windows.map(w => Array.from(Hyprland.toplevels.values).find(t => t.wayland === w)?.lastIpcObject?.pid ?? -1)
    // Parents of stream processes no window has (see streamOwner)
    property var parentPids: ({})
    // Processes of PipeWire clients whose streams do not name one (see
    // streamPid)
    property var clientPids: ({})
    // Applications, and windows from the arc, muted from the dock; new streams
    // of theirs are muted too
    property var mutedApps: []
    property var mutedWindows: []
    // A new array whenever any PipeWire node changes; these change only with
    // the streams themselves
    readonly property string streamKey: audioStreams.map(s => s.id).join(" ")
    readonly property string orphanPids: [...new Set(audioStreams.map(s => streamPid(s)).filter(p => p > 0 && !windowPids.includes(p) && !(p in parentPids)))].join(",")
    readonly property string unknownClients: [...new Set(audioStreams.filter(s => !s.properties["application.process.id"]).map(s => s.properties["client.id"]).filter(c => c && !(c in clientPids)))].join(" ")

    // The window process ids come from Hyprland's window list, which is read
    // only on request
    onStreamKeyChanged: Hyprland.refreshToplevels()
    onWindowsChanged: {
        Hyprland.refreshToplevels();
        // A relaunched application starts unmuted
        if (mutedApps.some(id => windowsOf(id).length === 0))
            mutedApps = mutedApps.filter(id => windowsOf(id).length > 0);
        if (mutedWindows.some(w => !windows.includes(w)))
            mutedWindows = mutedWindows.filter(w => windows.includes(w));
    }
    // Later, as each check writes the map its trigger is read from
    onOrphanPidsChanged: Qt.callLater(checkParents)
    onUnknownClientsChanged: Qt.callLater(checkClients)

    // Asked once, like checkParents
    function checkClients(): void {
        if (clientCheck.running || unknownClients === "")
            return;
        const map = Object.assign({}, clientPids);
        for (const id of unknownClients.split(" "))
            map[id] = -1;
        clientCheck.command = ["sh", "-c", "for c; do pw-cli info \"$c\"; done", "sh", ...unknownClients.split(" ")];
        clientPids = map;
        clientCheck.running = true;
    }

    function checkParents(): void {
        if (parentCheck.running || orphanPids === "")
            return;
        // Asked once: a process ps does not find (gone, or a sandbox's own
        // id) keeps none
        const map = Object.assign({}, parentPids);
        for (const pid of orphanPids.split(","))
            map[pid] = -1;
        parentCheck.command = ["ps", "-o", "pid=,ppid=", "-p", orphanPids];
        parentPids = map;
        parentCheck.running = true;
    }

    // Native PipeWire players (mpv) name their process only on their client
    function streamPid(stream): int {
        return parseInt(stream.properties["application.process.id"]) || (clientPids[stream.properties["client.id"]] ?? -1);
    }

    // The process whose windows a stream belongs to: its own, or its parent's,
    // as Chromium and Electron play from a child of the window's process
    function streamOwner(stream): int {
        const pid = streamPid(stream);
        return windowPids.includes(pid) ? pid : parentPids[pid] ?? -1;
    }

    function streamWindows(stream): var {
        const owner = streamOwner(stream);
        return owner > 0 ? windows.filter((w, i) => windowPids[i] === owner) : [];
    }

    // The one window a stream plays in, or null when its process has several:
    // a browser plays every tab from its main process, and names a stream
    // after the page the tab first played on, so nothing ties it to a window
    function streamWindow(stream): var {
        const list = streamWindows(stream);
        return list.length === 1 ? list[0] : null;
    }

    function windowStreams(window, list): var {
        return list.filter(s => streamWindow(s) === window);
    }

    // Whether the dock muted the stream's application or window
    function mutedByDock(stream): bool {
        const window = streamWindow(stream);
        return (window !== null && mutedWindows.includes(window)) || streamWindows(stream).some(w => mutedApps.includes(appKey(w)));
    }

    // Applications that share one process (Chrome and its web apps) share
    // their streams
    function appStreams(id, list): var {
        return list.filter(s => streamWindows(s).some(w => appKey(w) === id));
    }

    // Also when its sound was muted elsewhere
    function appMuted(id): bool {
        if (mutedApps.includes(id))
            return true;
        const playing = appStreams(id, playingStreams);
        return playing.length > 0 && playing.every(s => s.audio?.muted);
    }

    function toggleAppMute(id): void {
        const mute = !appMuted(id);
        mutedApps = mute ? [...mutedApps, id] : mutedApps.filter(a => a !== id);
        if (!mute)
            mutedWindows = mutedWindows.filter(w => appKey(w) !== id);
        for (const stream of appStreams(id, audioStreams))
            if (stream.ready)
                stream.audio.muted = mute;
    }

    function windowMuted(window): bool {
        if (mutedWindows.includes(window) || mutedApps.includes(appKey(window)))
            return true;
        const playing = windowStreams(window, playingStreams);
        return playing.length > 0 && playing.every(s => s.audio?.muted);
    }

    function toggleWindowMute(window): void {
        const mute = !windowMuted(window);
        const id = appKey(window);
        // Unmuting one window of a muted application keeps its others muted
        if (!mute && mutedApps.includes(id)) {
            mutedWindows = [...mutedWindows, ...windowsOf(id).filter(w => w !== window && !mutedWindows.includes(w))];
            mutedApps = mutedApps.filter(a => a !== id);
        }
        mutedWindows = mute ? [...mutedWindows, window] : mutedWindows.filter(w => w !== window);
        for (const stream of windowStreams(window, audioStreams))
            if (stream.ready)
                stream.audio.muted = mute;
    }

    // Volume, mute and properties are only valid on bound nodes, and a link
    // group's state only on a bound group
    PwObjectTracker {
        objects: [...root.streams, ...Pipewire.linkGroups.values]
    }

    // Mutes a stream of a muted application or window once it is known whose
    // it is, which can be after it starts; only a click unmutes
    Variants {
        model: root.audioStreams

        QtObject {
            required property PwNode modelData
            // The node is gone first when its stream ends
            readonly property bool want: (modelData?.ready ?? false) && root.mutedByDock(modelData)

            onWantChanged: if (want)
                modelData.audio.muted = true
            Component.onCompleted: if (want)
                modelData.audio.muted = true
        }
    }

    Process {
        id: parentCheck

        stdout: StdioCollector {
            onStreamFinished: {
                const map = Object.assign({}, root.parentPids);
                for (const line of text.trim().split("\n")) {
                    const [pid, ppid] = line.trim().split(/\s+/).map(Number);
                    if (pid > 0)
                        map[pid] = ppid;
                }
                root.parentPids = map;
            }
        }
        // Streams that appeared while it ran
        onRunningChanged: if (!running)
            Qt.callLater(root.checkParents)
    }

    Process {
        id: clientCheck

        stdout: StdioCollector {
            onStreamFinished: {
                const map = Object.assign({}, root.clientPids);
                let client = "";
                for (const line of text.split("\n")) {
                    const id = line.match(/^\s*id: (\d+)/);
                    const pid = line.match(/application\.process\.id = "(\d+)"/);
                    if (id)
                        client = id[1];
                    else if (pid && client)
                        map[client] = Number(pid[1]);
                }
                root.clientPids = map;
            }
        }
        onRunningChanged: if (!running)
            Qt.callLater(root.checkClients)
    }

    FileView {
        id: stateFile

        path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/quickshell/dock.json"
        // Missing on a fresh profile, which is expected
        printErrors: false
        onLoaded: root.pinned = Array.from(dockState.pinned)

        JsonAdapter {
            id: dockState

            property list<string> pinned: []
        }
    }

    component SpeakerBadge: Rectangle {
        id: badge

        property bool muted: false

        signal clicked

        radius: width / 2
        color: Theme.background
        border.color: Theme.accent
        border.width: 1

        // Glyphs, because the icon theme has no speaker icons
        Text {
            anchors.centerIn: parent
            text: badge.muted ? "\u{F075F}" : "\u{F057E}"
            color: badge.muted ? Theme.accent : Theme.text
            font.family: Theme.font
            font.pixelSize: Math.round(parent.width * 0.7)
        }

        // Exclusive, so the press does not reach the icon's tap and drag
        // handlers; a right click still opens the icon's menu
        TapHandler {
            gesturePolicy: TapHandler.ReleaseWithinBounds
            onTapped: badge.clicked()
        }
    }

    component DockApp: Item {
        id: app

        required property string appId
        property BarTooltip tooltipWindow: null
        property real size: Theme.dockIconSize
        // Moves the icon off its place while it, or one next to it, is dragged
        property real shift: 0
        // Its windows are spread above it, which take the tooltip's place
        property bool spread: false
        // Read again once the desktop entries are loaded (see appKey)
        readonly property var entry: {
            DesktopEntries.applications.values;
            return DesktopEntries.byId(appId) ?? DesktopEntries.heuristicLookup(appId);
        }
        readonly property var appWindows: root.windowsOf(appId)
        readonly property int windowCount: appWindows.length
        // The window's title while there is one window; with more, the arc shows
        // the titles
        readonly property string tooltipText: windowCount === 1 && appWindows[0].title ? appWindows[0].title : entry?.name ?? appId
        readonly property bool playing: root.appStreams(appId, root.playingStreams).length > 0

        signal dragStarted
        signal dragMoved(real dx)
        signal dragEnded
        signal menuRequested
        signal hoverChanged(bool hovered)

        onSpreadChanged: if (spread)
            tooltipWindow?.hide(face)
        onTooltipTextChanged: if (tooltipWindow?.target === face)
            tooltipWindow.text = tooltipText

        implicitWidth: size + 12
        implicitHeight: Theme.dockHeight + Theme.dockMagnifiedSize - Theme.dockIconSize

        // Grows upwards out of the dock with the icon, so the magnified part
        // takes clicks and the tooltip shows above it
        Item {
            id: face

            anchors.bottom: parent.bottom
            width: parent.width
            height: Theme.dockHeight + app.size - Theme.dockIconSize
            transform: Translate {
                x: app.shift

                Behavior on x {
                    enabled: !drag.active

                    NumberAnimation {
                        duration: 150
                        easing.type: Easing.OutCubic
                    }
                }
            }

            IconImage {
                id: appIcon

                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: (Theme.dockHeight - Theme.dockIconSize) / 2
                implicitSize: app.size
                source: Quickshell.iconPath(app.entry?.icon ?? "", "application-x-executable")
            }

            // Over the icon's corner, within the face so it takes clicks
            SpeakerBadge {
                visible: app.playing || root.mutedApps.includes(app.appId)
                anchors.top: appIcon.top
                anchors.right: appIcon.right
                anchors.topMargin: -2
                anchors.rightMargin: -4
                width: Math.round(app.size * 0.4)
                height: width
                muted: root.appMuted(app.appId)
                onClicked: root.toggleAppMute(app.appId)
            }

            // A dot per window up to three; more get a line under the icon
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 2
                spacing: 3

                Repeater {
                    model: app.windowCount > 3 ? 0 : app.windowCount

                    Rectangle {
                        width: 5
                        height: 5
                        radius: 2.5
                        color: Theme.accent
                    }
                }
            }

            Rectangle {
                visible: app.windowCount > 3
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 3
                width: app.size * 0.75
                height: 3
                radius: 1.5
                color: Theme.accent
            }

            HoverHandler {
                onHoveredChanged: {
                    if (hovered && !app.spread)
                        app.tooltipWindow?.show(face, app.tooltipText);
                    else
                        app.tooltipWindow?.hide(face);
                    app.hoverChanged(hovered);
                }
            }

            DragHandler {
                id: drag

                target: null
                yAxis.enabled: false
                onActiveChanged: {
                    if (active) {
                        app.tooltipWindow?.hide(face);
                        app.dragStarted();
                    } else {
                        app.dragEnded();
                    }
                }
                onActiveTranslationChanged: if (active)
                    app.dragMoved(activeTranslation.x)
            }

            // Left click starts, focuses or cycles; middle click starts another
            // instance; right click opens the menu
            TapHandler {
                acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                onTapped: (point, pressed) => {
                    if (pressed === Qt.LeftButton) {
                        root.focusOrCycle(app.appId);
                    } else if (pressed === Qt.MiddleButton) {
                        root.launch(app.appId);
                    } else {
                        app.tooltipWindow?.hide(face);
                        app.menuRequested();
                    }
                }
            }
        }
    }

    component MenuRow: Item {
        id: row

        property string text: ""
        property bool dim: false

        signal activated

        Layout.fillWidth: true
        implicitWidth: label.implicitWidth + 20
        implicitHeight: 30

        Rectangle {
            anchors.fill: parent
            radius: 6
            color: rowHover.hovered ? Theme.raised : "transparent"
        }

        Text {
            id: label

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            text: row.text
            elide: Text.ElideRight
            color: row.dim ? Theme.dim : Theme.text
            font.family: Theme.font
            font.pixelSize: 13
        }

        HoverHandler {
            id: rowHover
        }

        // Exclusive, so a tap does not reach an arc tile under the tile menu
        TapHandler {
            gesturePolicy: TapHandler.ReleaseWithinBounds
            onTapped: row.activated()
        }
    }

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: dock

            required property var modelData
            readonly property HyprlandMonitor monitor: Hyprland.monitorFor(modelData)
            // Hidden, the dock moves down out of the window
            readonly property real slide: (1 - autoHide.progress) * height

            // Magnification. Every icon's size comes from the pointer's distance to
            // where the icon sits unmagnified, which does not move; the section is
            // then shifted so that the point under the pointer stays under it.
            readonly property real slot: Theme.dockIconSize + 12
            readonly property real separatorWidth: separator.visible ? separator.implicitWidth + separator.Layout.leftMargin + separator.Layout.rightMargin : 0
            readonly property int pinnedCount: root.pinned.length
            readonly property int slots: 1 + pinnedCount + root.unpinned.length
            readonly property real baseRowX: (width - slots * slot - separatorWidth) / 2
            // Window x of the pointer, kept while magnification fades out
            property real pointerX: 0
            // 0 to 1: how much the icons near the pointer grow
            property real magnify: dockHover.hovered && autoHide.shown && dragKind === "" && menuApp === "" ? 1 : 0
            readonly property var sizes: {
                const sizes = [], range = 3 * slot;
                for (let k = 0; k < slots; k++) {
                    const d = Math.abs(pointerX - baseLeft(k) - slot / 2);
                    const near = d < range ? (1 + Math.cos(Math.PI * d / range)) / 2 : 0;
                    sizes.push(Theme.dockIconSize + (Theme.dockMagnifiedSize - Theme.dockIconSize) * magnify * near);
                }
                return sizes;
            }
            readonly property real shift: {
                let shift = 0;
                for (let k = 0; k < slots; k++)
                    shift += (sizes[k] - Theme.dockIconSize) * Math.max(0, Math.min(1, (pointerX - baseLeft(k)) / slot));
                return shift;
            }

            // Dragging: the icon at dragIndex of the pinned or unpinned group
            // (dragKind) follows the pointer by dragDx, and the icons it passes make
            // room for it. A pinned icon moves to the pinned index dragTo; a running
            // one dropped left of the separator is pinned at dragTo (otherwise -1).
            property string dragKind: ""
            property int dragIndex: -1
            property real dragDx: 0
            readonly property int dragTo: {
                if (dragKind === "pinned")
                    return Math.max(0, Math.min(pinnedCount - 1, dragIndex + Math.round(dragDx / slot)));
                if (dragKind !== "unpinned")
                    return -1;
                const middle = baseLeft(1 + pinnedCount + dragIndex) + slot / 2 + dragDx;
                if (middle >= baseRowX + (1 + pinnedCount) * slot + separatorWidth / 2)
                    return -1;
                return Math.max(0, Math.min(pinnedCount, Math.floor((middle - baseLeft(1)) / slot + 0.5)));
            }

            // The application whose menu is open; menuFor stays set while the menu
            // slides shut
            property string menuApp: ""
            property string menuFor: ""
            property Item menuIcon: null
            property real menuReveal: menuApp !== "" ? 1 : 0
            readonly property var menuWindows: menuFor !== "" ? root.windowsOf(menuFor) : []
            // The actions in the application's desktop entry (KMail's New Message,
            // Claude's New Chat). A new-window action repeats the menu's own.
            readonly property var menuEntry: {
                DesktopEntries.applications.values;
                return menuFor !== "" ? DesktopEntries.byId(menuFor) ?? DesktopEntries.heuristicLookup(menuFor) : null;
            }
            readonly property var menuActions: (menuEntry?.actions ?? []).filter(a => a.id !== "new-window")
            readonly property real menuWidth: Math.max(180, Math.min(360, menuColumn.implicitWidth + 2 * 8))
            readonly property real menuHeight: menuColumn.implicitHeight + 2 * 8
            // Centred over its icon, kept on the screen, and snapped to an end of
            // the dock when it comes within a corner of it
            readonly property var menuPlace: {
                const b0 = section.x + section.bodyX, b1 = b0 + section.bodyWidth, r = Theme.barRadius;
                const middle = menuIcon ? icons.x + menuIcon.x + menuIcon.width / 2 : (b0 + b1) / 2;
                let x = Math.max(0, Math.min(width - menuWidth, middle - menuWidth / 2));
                if (Math.abs(x - b0) < r)
                    x = b0;
                else if (Math.abs(x + menuWidth - b1) < r)
                    x = b1 - menuWidth;
                return { x, b0, b1, atLeft: false, atRight: false };
            }

            // The windows of spreadApp fan out above its icon (spreadIcon) in an
            // arc: on a circle around the magnified icon's centre, the middle one
            // straight up. spreadFor stays set while the arc folds back.
            property string hoverApp: ""
            property Item hoverIcon: null
            property string spreadApp: ""
            property string spreadFor: ""
            property Item spreadIcon: null
            property real spreadReveal: spreadApp !== "" ? 1 : 0
            readonly property var spreadWindows: spreadFor !== "" ? root.windowsOf(spreadFor) : []
            // spreadWindows is a new array whenever any window opens or closes
            readonly property int spreadCount: spreadWindows.length
            // The arc tile whose menu is open, and where it opened in the arc;
            // the menu holds the arc open like the application menu holds the dock
            property Toplevel tileMenuWindow: null
            property point tileMenuAt
            readonly property real tileSize: Theme.dockMagnifiedSize
            readonly property real arcCentreX: spreadIcon ? icons.x + spreadIcon.x + spreadIcon.width / 2 : 0
            readonly property real arcCentreY: height - (Theme.dockHeight - Theme.dockIconSize) / 2 - Theme.dockMagnifiedSize / 2
            // From the window's bottom edge to the top of the arc; not from height,
            // which grows with it
            readonly property real arcHeight: (Theme.dockHeight - Theme.dockIconSize) / 2 + Theme.dockMagnifiedSize / 2 + arcRadius + tileSize / 2
            // Grown until the outer tiles clear a magnified neighbour, so its hover
            // does not take over
            readonly property real arcRadius: {
                const n = spreadWindows.length, lift = Theme.dockMagnifiedSize / 2 + 8 + tileSize / 2;
                let r = 112;
                while (n > 1 && r * Math.cos((n - 1) / 2 * arcStep(r)) < lift)
                    r += 8;
                return r;
            }
            readonly property real arcSpan: arcRadius * Math.sin((spreadWindows.length - 1) / 2 * arcStep(arcRadius)) + tileSize / 2
            // Moves the fan back onto the screen near its edges
            readonly property real arcShift: Math.max(arcSpan - arcCentreX, Math.min(0, width - arcCentreX - arcSpan))
            readonly property real arcTop: height - arcHeight

            // The angle between neighbouring tiles, which keeps them 8 px apart
            function arcStep(r): real {
                return 2 * Math.asin((tileSize + 8) / (2 * r));
            }

            function iconHover(appId, icon, hovered): void {
                if (hovered) {
                    hoverApp = appId;
                    hoverIcon = icon;
                } else if (hoverApp === appId) {
                    hoverApp = "";
                }
                spreadDelay.restart();
            }

            // Opens over the hovered icon of an application with several windows;
            // stays while the pointer is on its icon or the arc
            function updateSpread(): void {
                if (spreadApp !== "" && (tileMenuWindow || arcHover.hovered || hoverApp === spreadApp))
                    return;
                if (hoverApp === "" || dragKind !== "" || menuApp !== "" || root.windowsOf(hoverApp).length < 2) {
                    spreadApp = "";
                    return;
                }
                Hyprland.refreshToplevels();
                spreadIcon = hoverIcon;
                spreadFor = hoverApp;
                spreadApp = hoverApp;
            }

            // Slot 0 is the launcher, then the pinned icons, the separator and the rest
            function baseLeft(k): real {
                return baseRowX + k * slot + (k > pinnedCount ? separatorWidth : 0);
            }

            function pinnedShift(i): real {
                if (dragKind === "pinned") {
                    if (i === dragIndex)
                        return dragDx;
                    if (dragIndex < i && i <= dragTo)
                        return -slot;
                    if (dragTo <= i && i < dragIndex)
                        return slot;
                }
                if (dragKind === "unpinned" && dragTo >= 0 && i >= dragTo)
                    return slot;
                return 0;
            }

            function unpinnedShift(i): real {
                if (dragKind !== "unpinned")
                    return 0;
                if (i === dragIndex)
                    return dragDx;
                return dragTo >= 0 && i < dragIndex ? slot : 0;
            }

            function startDrag(kind, index): void {
                spreadApp = "";
                dragDx = 0;
                dragIndex = index;
                dragKind = kind;
            }

            // Later: the change recreates the dragged delegate
            function endDrag(appId): void {
                const kind = dragKind, from = dragIndex, to = dragTo;
                dragKind = "";
                if (kind === "pinned" && to !== from)
                    Qt.callLater(root.movePinned, from, to);
                else if (kind === "unpinned" && to >= 0)
                    Qt.callLater(root.pin, appId, to);
            }

            function toggleMenu(appId, icon): void {
                spreadApp = "";
                if (menuApp === appId) {
                    menuApp = "";
                    return;
                }
                menuIcon = icon;
                menuFor = appId;
                menuApp = appId;
                menuColumn.forceActiveFocus();
            }

            // The arc then folds unless the pointer is still on it
            function closeTileMenu(): void {
                tileMenuWindow = null;
                spreadDelay.restart();
            }

            Behavior on magnify {
                NumberAnimation {
                    duration: 150
                    easing.type: Easing.OutCubic
                }
            }

            Behavior on menuReveal {
                NumberAnimation {
                    duration: 200
                    easing.type: Easing.OutCubic
                }
            }

            onMenuRevealChanged: if (menuReveal === 0)
                menuFor = ""

            Behavior on spreadReveal {
                NumberAnimation {
                    duration: 200
                    easing.type: Easing.OutCubic
                }
            }

            onSpreadRevealChanged: if (spreadReveal === 0)
                spreadFor = ""
            onSpreadAppChanged: if (spreadApp === "")
                tileMenuWindow = null
            // The tiles move, so the menu could end up over another window
            onSpreadCountChanged: if (tileMenuWindow)
                closeTileMenu()
            // Folds when the application is down to one window, or its icon went
            // (pinned or unpinned elsewhere).
            // shortcut: the running icons are rebuilt whenever any window opens or
            // closes, which also folds an unpinned application's arc; give the
            // Repeaters stable models if that gets in the way
            onSpreadWindowsChanged: if (spreadApp !== "" && spreadWindows.length < 2)
                spreadApp = ""
            onSpreadIconChanged: if (!spreadIcon)
                spreadApp = ""
            // A destroyed icon never reports that the pointer left it
            onHoverIconChanged: if (!hoverIcon)
                hoverApp = ""

            Timer {
                id: spreadDelay

                interval: 300
                onTriggered: dock.updateSpread()
            }

            screen: modelData
            anchors.bottom: true
            anchors.left: true
            anchors.right: true
            // Room for the magnified icons from the start, so only they animate;
            // grown once more while a menu or an arc shows
            implicitHeight: Math.max(Theme.dockHeight + Theme.dockMagnifiedSize - Theme.dockIconSize, menuFor !== "" ? Theme.dockHeight + menuHeight + Theme.barFillet : 0, spreadFor !== "" ? arcHeight + 8 : 0)
            exclusionMode: ExclusionMode.Ignore
            exclusiveZone: 0
            color: "transparent"

            WlrLayershell.namespace: "quickshell-dock"
            WlrLayershell.layer: WlrLayer.Top
            // Esc closes the menus
            WlrLayershell.keyboardFocus: menuApp !== "" || tileMenuWindow ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

            HyprlandFocusGrab {
                windows: [dock]
                active: dock.menuApp !== "" || dock.tileMenuWindow !== null
                onCleared: {
                    dock.menuApp = "";
                    if (dock.tileMenuWindow)
                        dock.closeTileMenu();
                }
            }

            // The dock takes input where it is shown, above it while icons are
            // magnified, and on its menu or arc; hidden, a 2 px strip at the bottom
            // edge does, to bring it back
            mask: autoHide.shown ? dockMask : edgeMask

            Region {
                id: dockMask

                x: section.x
                y: dock.height - Theme.dockHeight - (dock.magnify > 0 ? Theme.dockMagnifiedSize - Theme.dockIconSize : 0)
                width: section.width
                height: dock.height - y

                Region {
                    x: dock.menuPlace.x
                    y: section.y - dock.menuHeight
                    width: dock.menuFor !== "" ? dock.menuWidth : 0
                    height: dock.menuFor !== "" ? dock.menuHeight : 0
                }

                Region {
                    item: dock.spreadFor !== "" ? arc : null
                }
            }

            Region {
                id: edgeMask

                y: dock.height - 2
                width: dock.width
                height: 2
            }

            // shortcut: the input region changing under a pointer resting on the
            // bottom edge can end this hover without the pointer leaving; the next
            // motion restores it within the 300 ms hide delay
            HoverHandler {
                id: dockHover

                // Held while an arc is open, so its icon keeps its size and place
                onPointChanged: if (hovered && dock.spreadApp === "")
                    dock.pointerX = point.position.x
            }

            EdgeAutoHide {
                id: autoHide

                empty: (dock.monitor?.activeWorkspace?.toplevels.values.length ?? 0) === 0
                hovered: dockHover.hovered
                keep: dock.dragKind !== "" || dock.menuApp !== "" || dock.spreadApp !== ""
            }

            BarTooltip {
                id: tooltip

                anchor.window: dock
                above: true
            }

            // Under the section, which it slides out from
            CardFrame {
                visible: dock.menuFor !== ""
                atBottom: true
                y: section.y - dock.menuHeight - Theme.barFillet
                width: dock.width
                place: dock.menuPlace
                cardWidth: dock.menuWidth
                cardHeight: dock.menuHeight
                reveal: dock.menuReveal

                ColumnLayout {
                    id: menuColumn

                    x: 8
                    y: 8
                    width: dock.menuWidth - 2 * 8
                    spacing: 0
                    Keys.onEscapePressed: dock.menuApp = ""

                    Repeater {
                        model: dock.menuWindows

                        MenuRow {
                            required property var modelData

                            text: modelData.title || modelData.appId
                            onActivated: {
                                modelData.activate();
                                dock.menuApp = "";
                            }
                        }
                    }

                    Rectangle {
                        visible: dock.menuWindows.length > 0
                        Layout.fillWidth: true
                        Layout.topMargin: 4
                        Layout.bottomMargin: 4
                        implicitHeight: 1
                        color: Theme.raised
                    }

                    // Through UWSM, like the dock's own launches
                    Repeater {
                        model: dock.menuActions

                        MenuRow {
                            required property var modelData

                            text: modelData.name
                            onActivated: {
                                Quickshell.execDetached(["uwsm", "app", "--", `${dock.menuEntry.id}.desktop:${modelData.id}`]);
                                dock.menuApp = "";
                            }
                        }
                    }

                    Rectangle {
                        visible: dock.menuActions.length > 0
                        Layout.fillWidth: true
                        Layout.topMargin: 4
                        Layout.bottomMargin: 4
                        implicitHeight: 1
                        color: Theme.raised
                    }

                    MenuRow {
                        text: "New window"
                        onActivated: {
                            root.launch(dock.menuFor);
                            dock.menuApp = "";
                        }
                    }

                    MenuRow {
                        text: root.pinned.includes(dock.menuFor) ? "Unpin" : "Pin"
                        onActivated: {
                            if (root.pinned.includes(dock.menuFor))
                                root.unpin(dock.menuFor);
                            else
                                root.pin(dock.menuFor, root.pinned.length);
                            dock.menuApp = "";
                        }
                    }

                    MenuRow {
                        visible: dock.menuWindows.length > 0
                        text: dock.menuWindows.length > 1 ? "Close all windows" : "Close"
                        onActivated: {
                            dock.menuWindows.forEach(w => w.close());
                            dock.menuApp = "";
                        }
                    }
                }
            }

            // Only the background: the icons sit in a row of their own over it, as
            // tall as the window, so that the magnified part of an icon lies inside
            // its item and takes clicks
            BarSection {
                id: section

                atBottom: true
                sectionHeight: Theme.dockHeight
                x: dock.baseRowX - bodyX - Theme.barPadding - dock.shift
                y: dock.height - Theme.dockHeight + dock.slide

                Item {
                    implicitWidth: icons.implicitWidth
                    implicitHeight: Theme.dockHeight
                }
            }

            RowLayout {
                id: icons

                x: section.x + section.bodyX + Theme.barPadding
                y: section.y + Theme.dockHeight - height
                height: Theme.dockHeight + Theme.dockMagnifiedSize - Theme.dockIconSize
                spacing: 0

                // Vicinae, the same as Super+D; it grows upwards like the icons
                Item {
                    implicitWidth: dock.sizes[0] + 12
                    implicitHeight: icons.height

                    BarButton {
                        anchors.bottom: parent.bottom
                        width: parent.width
                        height: Theme.dockHeight + dock.sizes[0] - Theme.dockIconSize
                        text: ""
                        fontSize: dock.sizes[0] * 3 / 4
                        tooltip: "Launcher (Super+D)"
                        tooltipWindow: tooltip
                        onClicked: pressed => {
                            if (pressed === Qt.LeftButton)
                                Quickshell.execDetached(["vicinae", "toggle"]);
                        }
                    }
                }

                Repeater {
                    model: root.pinned

                    DockApp {
                        id: pinnedApp

                        required property string modelData
                        required property int index

                        appId: modelData
                        tooltipWindow: tooltip
                        size: dock.sizes[1 + index] ?? Theme.dockIconSize
                        shift: dock.pinnedShift(index)
                        onDragStarted: dock.startDrag("pinned", index)
                        onDragMoved: dx => dock.dragDx = dx
                        onDragEnded: dock.endDrag(appId)
                        onMenuRequested: dock.toggleMenu(appId, pinnedApp)
                        spread: dock.spreadApp === appId
                        onHoverChanged: hovered => dock.iconHover(appId, pinnedApp, hovered)
                    }
                }

                Rectangle {
                    id: separator

                    visible: root.unpinned.length > 0
                    Layout.leftMargin: 6
                    Layout.rightMargin: 6
                    Layout.alignment: Qt.AlignBottom
                    Layout.bottomMargin: Theme.dockHeight * 0.2
                    implicitWidth: 1
                    implicitHeight: Theme.dockHeight * 0.6
                    color: Theme.dim
                    transform: Translate {
                        x: dock.dragKind === "unpinned" && dock.dragTo >= 0 ? dock.slot : 0

                        Behavior on x {
                            NumberAnimation {
                                duration: 150
                                easing.type: Easing.OutCubic
                            }
                        }
                    }
                }

                Repeater {
                    model: root.unpinned

                    DockApp {
                        id: runningApp

                        required property string modelData
                        required property int index

                        appId: modelData
                        tooltipWindow: tooltip
                        size: dock.sizes[1 + dock.pinnedCount + index] ?? Theme.dockIconSize
                        shift: dock.unpinnedShift(index)
                        onDragStarted: dock.startDrag("unpinned", index)
                        onDragMoved: dx => dock.dragDx = dx
                        onDragEnded: dock.endDrag(appId)
                        onMenuRequested: dock.toggleMenu(appId, runningApp)
                        spread: dock.spreadApp === appId
                        onHoverChanged: hovered => dock.iconHover(appId, runningApp, hovered)
                    }
                }
            }

            // The arc's area reaches down to the icon, so the pointer can travel up
            // to it. Its tiles, and with them their window captures, exist only
            // while it is shown.
            Item {
                id: arc

                x: dock.arcCentreX + dock.arcShift - dock.arcSpan
                y: dock.arcTop
                width: 2 * dock.arcSpan
                height: dock.arcCentreY - Theme.dockMagnifiedSize / 2 - y
                visible: dock.spreadFor !== ""

                HoverHandler {
                    id: arcHover

                    onHoveredChanged: spreadDelay.restart()
                }

                Repeater {
                    model: dock.spreadWindows

                    // Grows out of the icon's centre to its place on the circle
                    WindowThumb {
                        id: tile

                        required property var modelData
                        required property int index
                        readonly property real angle: (index - (dock.spreadWindows.length - 1) / 2) * dock.arcStep(dock.arcRadius)
                        readonly property real centreX: dock.arcCentreX + dock.spreadReveal * (dock.arcShift + dock.arcRadius * Math.sin(angle)) - arc.x
                        readonly property real centreY: dock.arcCentreY - dock.spreadReveal * dock.arcRadius * Math.cos(angle) - arc.y
                        readonly property string title: modelData.title || modelData.appId
                        readonly property bool playing: root.windowStreams(modelData, root.playingStreams).length > 0

                        onTitleChanged: if (tooltip.target === tile)
                            tooltip.text = title

                        // Read again once Hyprland has matched the window
                        toplevel: Array.from(Hyprland.toplevels.values).find(t => t.wayland === modelData) ?? null
                        x: centreX - width / 2
                        y: centreY - height / 2
                        width: dock.tileSize
                        height: dock.tileSize
                        scale: dock.spreadReveal
                        opacity: dock.spreadReveal

                        HoverHandler {
                            onHoveredChanged: {
                                if (hovered)
                                    tooltip.show(tile, tile.title);
                                else
                                    tooltip.hide(tile);
                            }
                        }

                        // As on the icons, but for this window only; inside the tile
                        // so it stays within the arc's input
                        SpeakerBadge {
                            visible: tile.playing || root.mutedWindows.includes(tile.modelData)
                            anchors.top: parent.top
                            anchors.right: parent.right
                            width: Math.round(dock.tileSize * 0.4)
                            height: width
                            muted: root.windowMuted(tile.modelData)
                            onClicked: root.toggleWindowMute(tile.modelData)
                        }

                        // Left click focuses the window; right click opens or closes
                        // its menu
                        TapHandler {
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            onTapped: (point, pressed) => {
                                if (pressed === Qt.LeftButton) {
                                    tooltip.hide(tile);
                                    tile.modelData.activate();
                                    dock.spreadApp = "";
                                } else if (dock.tileMenuWindow === tile.modelData) {
                                    dock.closeTileMenu();
                                } else {
                                    dock.tileMenuAt = tile.mapToItem(arc, point.position.x, point.position.y);
                                    dock.tileMenuWindow = tile.modelData;
                                    tileMenuColumn.forceActiveFocus();
                                }
                            }
                        }
                    }
                }

                // At the pointer, kept inside the arc and with it inside the input
                // mask, over the tiles
                Rectangle {
                    visible: dock.tileMenuWindow !== null
                    z: 1
                    x: Math.max(0, Math.min(arc.width - width, dock.tileMenuAt.x))
                    y: Math.max(0, Math.min(arc.height - height, dock.tileMenuAt.y))
                    width: Math.max(96, tileMenuColumn.implicitWidth) + 2 * 4
                    height: tileMenuColumn.implicitHeight + 2 * 4
                    radius: 6
                    color: Theme.background
                    border.color: Theme.accent
                    border.width: 1

                    ColumnLayout {
                        id: tileMenuColumn

                        x: 4
                        y: 4
                        width: parent.width - 2 * 4
                        spacing: 0
                        Keys.onEscapePressed: dock.closeTileMenu()

                        MenuRow {
                            text: "Close"
                            onActivated: {
                                dock.tileMenuWindow?.close();
                                dock.closeTileMenu();
                            }
                        }
                    }
                }
            }
        }
    }
}
