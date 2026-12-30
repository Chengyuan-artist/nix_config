--!nonstrict

local function statusColor(state)
    if state == "working" then
        return "primary"
    elseif state == "waiting" then
        return "#d97706"
    elseif state == "unseen" then
        return "#16a34a"
    elseif state == "disconnected" then
        return "error"
    else
        return "on_surface_variant"
    end
end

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

local function countUnread(sessions)
    local unseenCount = 0
    local waitingCount = 0
    for _, s in ipairs(sessions) do
        if type(s) == "table" then
            if s.state == "unseen" then
                unseenCount = unseenCount + 1
            elseif s.state == "waiting" and s.focused == false then
                waitingCount = waitingCount + 1
            end
        end
    end
    return unseenCount, waitingCount
end

local function formatTooltip(count, unseenCount, waitingCount)
    if count == 0 then
        return "Pi Sessions (none)"
    end
    local details = { tostring(count) .. " active" }
    if waitingCount > 0 then
        table.insert(details, tostring(waitingCount) .. " waiting")
    end
    if unseenCount > 0 then
        table.insert(details, tostring(unseenCount) .. " unread")
    end
    return "Pi Sessions (" .. table.concat(details, " · ") .. ")"
end

local function render()
    local sessions = loadSessions()
    local count = #sessions
    local unseenCount, waitingCount = countUnread(sessions)
    local unreadCount = unseenCount + waitingCount
    local children = {
        ui.glyph({
            name = "terminal",
            size = 15,
            color = count > 0 and "on_surface" or "on_surface_variant",
        }),
    }

    if count > 0 then
        table.insert(children, ui.label({
            text = tostring(count),
            fontSize = 12,
            fontWeight = "semibold",
            color = "on_surface",
        }))

        local shown = math.min(count, 4)
        for i = 1, shown do
            table.insert(children, ui.box({
                width = 6,
                height = 6,
                radius = 3,
                fill = statusColor(sessions[i].state),
            }))
        end

        if count > 4 then
            table.insert(children, ui.label({
                text = "+" .. tostring(count - 4),
                fontSize = 11,
                color = "on_surface_variant",
            }))
        end

        if unreadCount > 0 then
            local badgeColor = waitingCount > 0 and "#d97706" or "#16a34a"
            local badgeFill = waitingCount > 0 and "#d977062e" or "#16a34a2e"
            local badgeIcon = waitingCount > 0 and "help-circle" or "bell-ringing"
            table.insert(children, ui.row({
                gap = 3,
                align = "center",
                paddingH = 6,
                paddingV = 2,
                radius = 999,
                fill = badgeFill,
                border = badgeColor,
                borderWidth = 1,
            }, {
                ui.glyph({
                    name = badgeIcon,
                    size = 12,
                    color = badgeColor,
                }),
                ui.label({
                    text = tostring(unreadCount),
                    fontSize = 11,
                    fontWeight = "bold",
                    color = badgeColor,
                }),
            }))
        end
    end

    barWidget.render(
        ui.row({ gap = 5, align = "center", paddingH = 4 }, children)
    )
    barWidget.setTooltip(formatTooltip(count, unseenCount, waitingCount))
end

function onClick()
    noctalia.togglePanel("local/pi-sessions:panel")
end

function update()
    render()
end

noctalia.state.watch("sessions", render)
render()
