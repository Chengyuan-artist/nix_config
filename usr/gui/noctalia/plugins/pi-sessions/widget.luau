--!nonstrict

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

local function render()
    local sessions = loadSessions()
    local count = #sessions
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
    end

    barWidget.render(
        ui.row({ gap = 5, align = "center", paddingH = 4 }, children)
    )
    barWidget.setTooltip(count == 0 and "Pi Sessions (none)" or ("Pi Sessions (" .. tostring(count) .. " active)"))
end

function onClick()
    noctalia.togglePanel("local/pi-sessions:panel")
end

function update()
    render()
end

noctalia.state.watch("sessions", render)
render()
