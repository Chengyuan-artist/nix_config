--!nonstrict

local STALE_MS = 45000
local EXPIRY_MS = 300000
local MAX_SAFE_INT = 9007199254740991

local records = {}
local removed = {}

local VALID_STATES = {
    working = true,
    idle = true,
    unseen = true,
    waiting = true,
}

local function isSafeInt(value, minimum)
    return type(value) == "number"
        and value == value
        and value ~= math.huge
        and value ~= -math.huge
        and math.floor(value) == value
        and value >= minimum
        and value <= MAX_SAFE_INT
end

local function isSafeText(value, maxLen, allowEmpty)
    if type(value) ~= "string" then
        return false
    end
    if #value > maxLen then
        return false
    end
    if not allowEmpty and #value == 0 then
        return false
    end
    return string.find(value, "[%z\1-\31\127]") == nil
end

local function isValidIdentity(value)
    return type(value) == "table"
        and value.schema == 1
        and isSafeText(value.instanceId, 36, false)
        and string.match(value.instanceId, "^[0-9a-fA-F%-]+$") ~= nil
        and isSafeInt(value.sequence, 1)
end

local function sanitizeKitty(value)
    if value == nil then
        return nil, true
    end
    if type(value) ~= "table" then
        return nil, false
    end
    if not isSafeInt(value.pid, 1) then
        return nil, false
    end
    if not isSafeText(value.piStartTicks, 24, false)
        or string.match(value.piStartTicks, "^[1-9]%d*$") == nil then
        return nil, false
    end

    local windowId = nil
    if value.windowId ~= nil then
        if not isSafeText(value.windowId, 20, false)
            or string.match(value.windowId, "^[1-9]%d*$") == nil then
            return nil, false
        end
        windowId = value.windowId
    end

    local listenOn = nil
    if value.listenOn ~= nil then
        if not isSafeText(value.listenOn, 256, false)
            or (string.sub(value.listenOn, 1, 5) ~= "unix:" and string.sub(value.listenOn, 1, 4) ~= "tcp:") then
            return nil, false
        end
        listenOn = value.listenOn
    end

    return {
        pid = value.pid,
        windowId = windowId,
        listenOn = listenOn,
        piStartTicks = value.piStartTicks,
    }, true
end

local function sanitizeSnapshot(value, previous, now)
    if not isValidIdentity(value) then
        return nil
    end
    if not isSafeInt(value.pid, 1) or not isSafeInt(value.startedAt, 0) then
        return nil
    end
    if value.lastUsedAt ~= nil and not isSafeInt(value.lastUsedAt, 0) then
        return nil
    end
    if not isSafeText(value.sessionId, 256, false)
        or not isSafeText(value.name, 256, false)
        or not isSafeText(value.cwd, 2048, false)
        or not isSafeText(value.model, 512, true) then
        return nil
    end
    if value.contextTokens ~= nil and not isSafeInt(value.contextTokens, 0) then
        return nil
    end
    if value.contextWindow ~= nil and not isSafeInt(value.contextWindow, 1) then
        return nil
    end
    if value.recentPrompt ~= nil and not isSafeText(value.recentPrompt, 640, true) then
        return nil
    end
    if not VALID_STATES[value.state] then
        return nil
    end
    if value.focused ~= nil and type(value.focused) ~= "boolean" then
        return nil
    end
    if type(value.aborted) ~= "boolean" then
        return nil
    end

    local kitty, okKitty = sanitizeKitty(value.kitty)
    if not okKitty then
        return nil
    end

    local startedAt = previous and previous.value.startedAt or value.startedAt
    local lastUsedAt = value.lastUsedAt
    if lastUsedAt == nil then
        if previous and previous.value then
            local prev = previous.value
            local changed = prev.state ~= value.state
                or (value.focused == true and prev.focused ~= true)
                or (prev.recentPrompt or "") ~= (value.recentPrompt or "")
            lastUsedAt = changed and now or (prev.lastUsedAt or startedAt)
        else
            lastUsedAt = startedAt
        end
    end

    return {
        schema = 1,
        instanceId = value.instanceId,
        sequence = value.sequence,
        pid = value.pid,
        startedAt = startedAt,
        lastUsedAt = lastUsedAt,
        sessionId = value.sessionId,
        name = value.name,
        cwd = value.cwd,
        model = value.model,
        contextTokens = value.contextTokens,
        contextWindow = value.contextWindow,
        recentPrompt = value.recentPrompt or "",
        state = value.state,
        focused = value.focused,
        aborted = value.aborted,
        kitty = kitty,
    }
end

local function copyShallow(tbl)
    local out = {}
    for k, v in pairs(tbl) do
        out[k] = v
    end
    return out
end

local function buildSessionList()
    local list = {}
    for _, record in pairs(records) do
        if record and record.value then
            local item = copyShallow(record.value)
            if record.stale then
                item.state = "disconnected"
                item.focused = nil
            end
            table.insert(list, item)
        end
    end
    table.sort(list, function(a, b)
        local aDone = a.state == "unseen"
        local bDone = b.state == "unseen"
        if aDone ~= bDone then
            return aDone
        end
        local aUsed = a.lastUsedAt or a.startedAt or 0
        local bUsed = b.lastUsedAt or b.startedAt or 0
        if aUsed ~= bUsed then
            return aUsed > bUsed
        end
        if a.startedAt ~= b.startedAt then
            return a.startedAt > b.startedAt
        end
        return a.instanceId < b.instanceId
    end)
    return list
end

local function publish()
    local encoded = noctalia.json.encode(buildSessionList())
    noctalia.state.set("sessions", encoded)
end

local function prune()
    local now = noctalia.nowMs()
    local changed = false
    for id, record in pairs(records) do
        local age = now - record.receivedAt
        if age >= EXPIRY_MS then
            records[id] = nil
            changed = true
        elseif age >= STALE_MS and not record.stale then
            record.stale = true
            changed = true
        end
    end
    for id, removedAt in pairs(removed) do
        if now - removedAt >= EXPIRY_MS then
            removed[id] = nil
        end
    end
    if changed then
        publish()
    end
end

function onIpc(event, payload)
    if event == "upsert" then
        if type(payload) ~= "string" or #payload > 16384 then
            return
        end
        local ok, parsed = pcall(noctalia.json.decode, payload)
        if not ok or not isValidIdentity(parsed) then
            return
        end
        local id = parsed.instanceId
        if removed[id] then
            return
        end
        local previous = records[id]
        if previous and parsed.sequence <= previous.value.sequence then
            return
        end
        local now = noctalia.nowMs()
        local clean = sanitizeSnapshot(parsed, previous, now)
        if not clean then
            return
        end
        records[id] = {
            receivedAt = now,
            stale = false,
            value = clean,
        }
        publish()
    elseif event == "remove" then
        if type(payload) ~= "string" or #payload > 4096 then
            return
        end
        local ok, parsed = pcall(noctalia.json.decode, payload)
        if not ok or not isValidIdentity(parsed) then
            return
        end
        local id = parsed.instanceId
        local previous = records[id]
        if previous and parsed.sequence <= previous.value.sequence then
            return
        end
        records[id] = nil
        removed[id] = noctalia.nowMs()
        publish()
    end
end

function update()
    prune()
end

noctalia.setUpdateInterval(5000)
publish()
