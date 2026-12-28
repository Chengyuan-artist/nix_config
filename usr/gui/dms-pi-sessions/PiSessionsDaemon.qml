import QtQuick
import Quickshell.Io
import qs.Services
import qs.Modules.Plugins

PluginComponent {
    id: root

    readonly property int staleMs: 45000
    readonly property int expiryMs: 300000

    property var records: ({})
    property var removed: ({})

    function isSafeInt(value, minimum) {
        return typeof value === "number" && isFinite(value) && Math.floor(value) === value && value >= minimum && value <= 9007199254740991;
    }

    function isSafeText(value, maxLen, allowEmpty) {
        if (typeof value !== "string")
            return false;
        if (value.length > maxLen)
            return false;
        if (!allowEmpty && value.length === 0)
            return false;
        return !/[\x00-\x1f\x7f]/.test(value);
    }

    function isValidIdentity(value) {
        return value && typeof value === "object"
            && value.schema === 1
            && isSafeText(value.instanceId, 36, false)
            && /^[0-9a-fA-F-]+$/.test(value.instanceId)
            && isSafeInt(value.sequence, 1);
    }

    function sanitizeKitty(value) {
        if (value === null || value === undefined)
            return null;
        if (typeof value !== "object")
            return undefined;
        if (!isSafeInt(value.pid, 1))
            return undefined;
        if (!isSafeText(value.piStartTicks, 24, false) || !/^[1-9]\d*$/.test(value.piStartTicks))
            return undefined;

        let windowId = null;
        if (value.windowId !== null && value.windowId !== undefined) {
            if (!isSafeText(value.windowId, 20, false) || !/^[1-9]\d*$/.test(value.windowId))
                return undefined;
            windowId = value.windowId;
        }

        let listenOn = null;
        if (value.listenOn !== null && value.listenOn !== undefined) {
            if (!isSafeText(value.listenOn, 256, false) || !/^(unix|tcp):/.test(value.listenOn))
                return undefined;
            listenOn = value.listenOn;
        }

        return {
            pid: value.pid,
            windowId: windowId,
            listenOn: listenOn,
            piStartTicks: value.piStartTicks
        };
    }

    function sanitizeSnapshot(value, previous) {
        if (!isValidIdentity(value))
            return null;
        if (!isSafeInt(value.pid, 1) || !isSafeInt(value.startedAt, 0))
            return null;
        if (!isSafeText(value.sessionId, 256, false)
            || !isSafeText(value.name, 256, false)
            || !isSafeText(value.cwd, 2048, false)
            || !isSafeText(value.model, 512, true))
            return null;
        if (value.contextTokens !== null && value.contextTokens !== undefined && !isSafeInt(value.contextTokens, 0))
            return null;
        if (value.contextWindow !== null && value.contextWindow !== undefined && !isSafeInt(value.contextWindow, 1))
            return null;
        if (value.recentPrompt !== null && value.recentPrompt !== undefined && !isSafeText(value.recentPrompt, 640, true))
            return null;
        const validStates = ["working", "idle", "unseen", "waiting"];
        if (validStates.indexOf(value.state) < 0)
            return null;
        if (value.focused !== null && value.focused !== undefined && typeof value.focused !== "boolean")
            return null;
        if (typeof value.aborted !== "boolean")
            return null;

        const kitty = sanitizeKitty(value.kitty);
        if (kitty === undefined)
            return null;

        return {
            schema: 1,
            instanceId: value.instanceId,
            sequence: value.sequence,
            pid: value.pid,
            startedAt: previous ? previous.value.startedAt : value.startedAt,
            sessionId: value.sessionId,
            name: value.name,
            cwd: value.cwd,
            model: value.model,
            contextTokens: value.contextTokens ?? null,
            contextWindow: value.contextWindow ?? null,
            recentPrompt: value.recentPrompt || "",
            state: value.state,
            focused: value.focused ?? null,
            aborted: value.aborted,
            kitty: kitty
        };
    }

    function buildSessionList() {
        const list = [];
        for (const id in root.records) {
            const record = root.records[id];
            if (!record || !record.value)
                continue;
            const item = Object.assign({}, record.value);
            if (record.stale) {
                item.state = "disconnected";
                item.focused = null;
            }
            list.push(item);
        }
        list.sort((a, b) => {
            if (a.startedAt === b.startedAt)
                return a.instanceId < b.instanceId ? -1 : (a.instanceId > b.instanceId ? 1 : 0);
            return a.startedAt - b.startedAt;
        });
        return list;
    }

    function publish() {
        PluginService.setGlobalVar("piSessions", "sessions", buildSessionList());
    }

    function prune() {
        const now = Date.now();
        let changed = false;
        const nextRecords = Object.assign({}, root.records);
        for (const id in nextRecords) {
            const record = nextRecords[id];
            const age = now - record.receivedAt;
            if (age >= root.expiryMs) {
                delete nextRecords[id];
                changed = true;
            } else if (age >= root.staleMs && !record.stale) {
                nextRecords[id] = Object.assign({}, record, { stale: true });
                changed = true;
            }
        }
        const nextRemoved = Object.assign({}, root.removed);
        for (const id in nextRemoved) {
            if (now - nextRemoved[id] >= root.expiryMs)
                delete nextRemoved[id];
        }
        root.records = nextRecords;
        root.removed = nextRemoved;
        if (changed)
            publish();
    }

    Timer {
        interval: 5000
        running: true
        repeat: true
        onTriggered: root.prune()
    }

    IpcHandler {
        target: "piSessions"

        function upsert(payload: string): string {
            if (typeof payload !== "string" || payload.length > 16384)
                return "INVALID_PAYLOAD";
            let parsed;
            try {
                parsed = JSON.parse(payload);
            } catch (e) {
                return "INVALID_JSON";
            }
            if (!root.isValidIdentity(parsed))
                return "INVALID_IDENTITY";
            const id = parsed.instanceId;
            if (root.removed[id])
                return "IGNORED_REMOVED";
            const previous = root.records[id];
            if (previous && parsed.sequence <= previous.value.sequence)
                return "IGNORED_STALE_SEQ";

            const clean = root.sanitizeSnapshot(parsed, previous);
            if (!clean)
                return "INVALID_SNAPSHOT";

            const nextRecords = Object.assign({}, root.records);
            nextRecords[id] = {
                receivedAt: Date.now(),
                stale: false,
                value: clean
            };
            root.records = nextRecords;
            root.publish();
            return "OK";
        }

        function remove(payload: string): string {
            if (typeof payload !== "string" || payload.length > 4096)
                return "INVALID_PAYLOAD";
            let parsed;
            try {
                parsed = JSON.parse(payload);
            } catch (e) {
                return "INVALID_JSON";
            }
            if (!root.isValidIdentity(parsed))
                return "INVALID_IDENTITY";
            const id = parsed.instanceId;
            const previous = root.records[id];
            if (previous && parsed.sequence <= previous.value.sequence)
                return "IGNORED_STALE_SEQ";

            const nextRecords = Object.assign({}, root.records);
            delete nextRecords[id];
            root.records = nextRecords;

            const nextRemoved = Object.assign({}, root.removed);
            nextRemoved[id] = Date.now();
            root.removed = nextRemoved;

            root.publish();
            return "OK";
        }

        function list(): string {
            return JSON.stringify(root.buildSessionList());
        }
    }

    Component.onCompleted: {
        root.records = {};
        root.removed = {};
        publish();
    }

    Component.onDestruction: {
        PluginService.setGlobalVar("piSessions", "sessions", []);
    }
}
