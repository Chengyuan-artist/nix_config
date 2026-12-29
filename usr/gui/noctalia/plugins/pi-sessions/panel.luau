--!nonstrict

local selectedIndex = 1

local function resolveHomeDir()
    local dataDir = noctalia.pluginDataDir and noctalia.pluginDataDir() or ""
    if type(dataDir) == "string" and #dataDir > 0 then
        local home = string.match(dataDir, "^(.-)/%.local/share/")
        if home and #home > 0 then
            return home
        end
    end
    return ""
end

local HOME_DIR = resolveHomeDir()

local function loadSessions()
    local raw = noctalia.state.get("sessions")
    if type(raw) ~= "string" or #raw == 0 then
        return {}
    end
    local ok, parsed = pcall(noctalia.json.decode, raw)
    if ok and type(parsed) == "table" then
        return parsed
    end
    return {}
end

local function statusColor(state)
    if state == "working" then
        return "primary"
    elseif state == "waiting" then
        return "warning"
    elseif state == "unseen" then
        return "success"
    elseif state == "disconnected" then
        return "error"
    else
        return "on_surface_variant"
    end
end

local function statusLabel(state)
    if state == "working" then
        return "Working"
    elseif state == "waiting" then
        return "Waiting"
    elseif state == "unseen" then
        return "Done"
    elseif state == "disconnected" then
        return "Disconnected"
    else
        return "Idle"
    end
end

local function statusIcon(state)
    if state == "working" then
        return "refresh"
    elseif state == "waiting" then
        return "help-circle"
    elseif state == "unseen" then
        return "message-2-bolt"
    elseif state == "disconnected" then
        return "external-link-off"
    else
        return "terminal"
    end
end

local function canFocus(session)
    return session ~= nil
        and type(session.kitty) == "table"
        and type(session.kitty.pid) == "number"
        and session.state ~= "disconnected"
end

local function shortPath(path)
    if type(path) ~= "string" or #path == 0 then
        return ""
    end
    if #HOME_DIR > 0 and string.sub(path, 1, #HOME_DIR) == HOME_DIR then
        return "~" .. string.sub(path, #HOME_DIR + 1)
    end
    return path
end

local function baseName(path)
    if type(path) ~= "string" then
        return ""
    end
    local trimmed = string.gsub(path, "/+$", "")
    return string.match(trimmed, "([^/]+)$") or trimmed
end

local function formatTokens(value)
    if type(value) ~= "number" then
        return "—"
    end
    if value < 1000 then
        return tostring(value)
    end
    if value < 10000 then
        return string.format("%.1fk", value / 1000)
    end
    return tostring(math.floor(value / 1000 + 0.5)) .. "k"
end

local function formatContext(session)
    if type(session.contextWindow) ~= "number" or session.contextWindow <= 0 then
        return "Context unavailable"
    end
    if type(session.contextTokens) ~= "number" then
        return "Context — / " .. formatTokens(session.contextWindow)
    end
    local pct = math.floor((session.contextTokens / session.contextWindow) * 100 + 0.5)
    return "Context " .. formatTokens(session.contextTokens) .. " / " .. formatTokens(session.contextWindow) .. " (" .. tostring(pct) .. "%)"
end

local function pickNiriWindow(windows, session)
    if type(windows) ~= "table" or not session or not session.kitty then
        return nil
    end
    local matches = {}
    for _, w in ipairs(windows) do
        if type(w) == "table" and w.pid == session.kitty.pid then
            table.insert(matches, w)
        end
    end
    if #matches == 0 then
        return nil
    end
    if #matches == 1 then
        return matches[1]
    end

    local hints = {}
    if type(session.name) == "string" and #session.name > 0 then
        table.insert(hints, string.lower(session.name))
    end
    local sp = shortPath(session.cwd)
    if #sp > 0 then
        table.insert(hints, string.lower(sp))
    end
    local bn = baseName(session.cwd)
    if #bn > 0 then
        table.insert(hints, string.lower(bn))
    end

    for _, hint in ipairs(hints) do
        for _, w in ipairs(matches) do
            local title = type(w.title) == "string" and string.lower(w.title) or ""
            if string.find(title, hint, 1, true) ~= nil then
                return w
            end
        end
    end
    return matches[1]
end

local function focusSession(session)
    if not canFocus(session) then
        return false
    end

    if type(session.kitty.listenOn) == "string"
        and #session.kitty.listenOn > 0
        and type(session.kitty.windowId) == "string"
        and #session.kitty.windowId > 0 then
        noctalia.runAsync({
            "kitty", "@",
            "--to", session.kitty.listenOn,
            "focus-window",
            "--match", "id:" .. session.kitty.windowId,
        }, function() end)
    end

    noctalia.runAsync({ "niri", "msg", "--json", "windows" }, function(result)
        if not result or result.exitCode ~= 0 or type(result.stdout) ~= "string" then
            return
        end
        local ok, windows = pcall(noctalia.json.decode, result.stdout)
        if not ok then
            return
        end
        local win = pickNiriWindow(windows, session)
        if win and win.id ~= nil then
            noctalia.runAsync({
                "niri", "msg", "action", "focus-window", "--id", tostring(win.id),
            }, function() end)
        end
    end)

    return true
end

local render

local function activateIndex(index)
    local sessions = loadSessions()
    local session = sessions[index]
    if not session then
        return
    end
    if focusSession(session) then
        panel.close()
    end
end

render = function()
    local sessions = loadSessions()
    local count = #sessions
    if count == 0 then
        selectedIndex = 1
    elseif selectedIndex < 1 then
        selectedIndex = 1
    elseif selectedIndex > count then
        selectedIndex = count
    end

    local header = ui.row({ justify = "space_between", align = "center" }, {
        ui.row({ gap = 8, align = "center" }, {
            ui.glyph({ name = "terminal", size = 18, color = "primary" }),
            ui.label({ text = "Pi Sessions", fontSize = 15, fontWeight = "bold", color = "on_surface" }),
        }),
        ui.label({
            text = count == 0 and "None" or (tostring(count) .. " active"),
            fontSize = 12,
            color = "on_surface_variant",
        }),
    })

    if count == 0 then
        panel.render(
            ui.column({ gap = 12, padding = 14 }, {
                header,
                ui.column({ paddingV = 20, align = "center", gap = 6 }, {
                    ui.label({
                        text = "No active Kitty Pi sessions",
                        fontSize = 13,
                        color = "on_surface_variant",
                    }),
                }),
            })
        )
        return
    end

    local cards = {}
    for i, s in ipairs(sessions) do
        local isSelected = (i == selectedIndex)
        local focusable = canFocus(s)
        local stateCol = statusColor(s.state)
        local badgeText = focusable
            and statusLabel(s.state)
            or (statusLabel(s.state) .. " · No focus")

        local cardRows = {
            ui.row({ justify = "space_between", align = "center", gap = 8 }, {
                ui.row({ gap = 6, align = "center", flexGrow = 1 }, {
                    ui.glyph({ name = statusIcon(s.state), size = 15, color = stateCol }),
                    ui.label({
                        text = (type(s.name) == "string" and #s.name > 0) and s.name or "Pi",
                        fontSize = 13,
                        fontWeight = "semibold",
                        color = "on_surface",
                        maxLines = 1,
                        flexGrow = 1,
                    }),
                }),
                ui.label({
                    text = badgeText,
                    fontSize = 11,
                    fontWeight = "medium",
                    color = stateCol,
                    maxLines = 1,
                }),
            }),
            ui.label({
                text = shortPath(s.cwd),
                fontSize = 11,
                color = "on_surface_variant",
                maxLines = 1,
            }),
            ui.label({
                text = ((type(s.model) == "string" and #s.model > 0) and s.model or "No model selected") .. " · " .. formatContext(s),
                fontSize = 11,
                color = "on_surface_variant",
                maxLines = 1,
            }),
        }

        if type(s.recentPrompt) == "string" and #s.recentPrompt > 0 then
            table.insert(cardRows, ui.label({
                text = "Recent: " .. s.recentPrompt,
                fontSize = 11,
                color = "on_surface",
                maxLines = 1,
            }))
        end

        local idx = i
        table.insert(cards, ui.column({
            key = s.instanceId or tostring(i),
            gap = 4,
            padding = 10,
            radius = 10,
            fill = isSelected and "primary/0.18" or "surface_container",
            border = isSelected and "primary" or "outline_variant",
            borderWidth = isSelected and 2 or 1,
            onClick = function()
                selectedIndex = idx
                activateIndex(idx)
            end,
        }, cardRows))
    end

    panel.render(
        ui.column({ gap = 10, padding = 14 }, {
            header,
            ui.scroll({ maxHeight = 520 }, {
                ui.column({ gap = 8 }, cards),
            }),
        })
    )
end

function onOpen()
    selectedIndex = 1
    render()
end

function onKey(chord, pressed)
    if not pressed then
        return
    end
    local sessions = loadSessions()
    local count = #sessions
    if chord == "Escape" then
        panel.close()
        return
    end
    if count == 0 then
        return
    end
    if chord == "Up" or chord == "k" then
        selectedIndex = selectedIndex > 1 and (selectedIndex - 1) or count
        render()
    elseif chord == "Down" or chord == "j" then
        selectedIndex = selectedIndex < count and (selectedIndex + 1) or 1
        render()
    elseif chord == "Return" or chord == "KP_Enter" then
        activateIndex(selectedIndex)
    end
end

noctalia.state.watch("sessions", render)
render()
