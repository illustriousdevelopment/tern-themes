-- Powerline widgets for Tern's widget bar: Spotify, Kubernetes context, CPU, date, clock, host.
--
-- Everything runs on the host (the session daemon): collect.py samples off the UI thread, and
-- each widget renders from the latest sample. Hover cards carry the details and the buttons
-- (Spotify transport, switching kube context); their clicks arrive as `widget_action` here.
-- Place the widgets with palette › Edit widgets… (`powerline/music`, `powerline/kube`, …).

local status = tern.kv.get("status") or {}
local cpu_history = {} -- 0–1 samples, oldest first, for the CPU widget's graph style
local HISTORY = 60 -- 5 minutes at the 5 s metrics interval

local function text(value)
    return string.gsub(tostring(value), "[%c]", " ")
end

local function run(argv, done)
    tern.process.run(argv, { timeout_ms = 6000 }, function(result)
        if result.status == 0 then
            local ok, data = pcall(tern.json.decode, result.stdout)
            if ok then
                done(data, nil)
            else
                done(nil, "Invalid collector JSON")
            end
        else
            done(nil, if result.timed_out then "Collector timed out" else text(result.stderr))
        end
    end)
end

local function collector(...)
    return { "python3", tern.plugin.dir .. "/collect.py", ... }
end

local function publish(mode, value, failure)
    if mode == "metrics" then
        status.metrics, status.metrics_error = value, failure
        if value and value.cpu then
            table.insert(cpu_history, value.cpu / 100)
            if #cpu_history > HISTORY then
                table.remove(cpu_history, 1)
            end
        end
    else
        status.music, status.music_error = value, failure
    end
    -- The stored copy only warms the widgets after a restart; a full disk must not stop the display.
    pcall(tern.kv.set, "status", status)
    tern.chrome.refresh()
end

local function collect(mode, interval)
    local poll
    poll = function()
        run(collector(mode), function(value, failure)
            tern.timer(interval, poll) -- first: a failing publish must not end the loop
            publish(mode, value, failure)
        end)
    end
    poll()
end

-- ── Widgets ──────────────────────────────────────────────────────────────

local function sampled_row()
    local m = status.metrics
    return { label = "Sampled", text = if m then text(m.sampled_at) else "not yet", tone = "muted" }
end

tern.chrome.widget("music", {
    name = "Spotify",
    description = "Now playing, with play/pause and skip in its card",
    render = function()
        local music = status.music
        if status.music_error or (music and music.state == "unavailable") then
            return {
                text = "♪ unavailable",
                tone = "error",
                card = { { label = "Spotify", text = text(status.music_error or music.error), tone = "error" } },
            }
        end
        if not music or (music.state ~= "playing" and music.state ~= "paused") then
            return nil -- Spotify stopped or closed: the widget steps aside
        end
        local playing = music.state == "playing"
        return {
            text = (if playing then "♪ " else "Ⅱ ") .. text(music.artist) .. " — " .. text(music.title),
            tone = if playing then "accent" else nil,
            card = {
                { label = "Track", text = text(music.title) },
                { label = "Artist", text = text(music.artist) },
                { label = "Album", text = text(music.album or "—"), tone = "muted" },
                {
                    id = "transport",
                    label = "Spotify",
                    text = if playing then "Playing" else "Paused",
                    tone = if playing then "ok" else "muted",
                    actions = {
                        { id = "previous", label = "⏮" },
                        { id = "playpause", label = if playing then "⏸" else "▶" },
                        { id = "next", label = "⏭" },
                    },
                },
            },
        }
    end,
})

tern.chrome.widget("kube", {
    name = "Kubernetes context",
    description = "kubectl's current context; switch contexts from its card",
    render = function()
        local m = status.metrics
        if not m then
            return nil
        end
        if not m.kube then
            return {
                text = "⎈ " .. text(m.kube_error or "context unavailable"),
                tone = "error",
                card = { { label = "kubectl", text = text(m.kube_error or "unavailable"), tone = "error" } },
            }
        end
        local card = {}
        for i, name in m.kube_contexts or { m.kube } do
            if #card >= 31 then
                break
            end
            local current = name == m.kube
            table.insert(card, {
                id = "ctx-" .. i,
                label = if current then "Current" else nil,
                text = text(name),
                tone = if current then "accent" else nil,
                actions = if current then nil else { { id = "use", label = "Use" } },
            })
        end
        table.insert(card, { text = "Switching edits your kubeconfig for every shell", tone = "muted" })
        return { text = "⎈ " .. text(m.kube), card = card }
    end,
})

tern.chrome.widget("cpu", {
    name = "CPU",
    description = "All cores, sampled every 5 s",
    styles = { "text", "graph" },
    render = function()
        local m = status.metrics
        if not m then
            return nil
        end
        if not m.cpu then
            return { text = "CPU unavailable", tone = "error", card = { { label = "CPU", text = text(m.cpu_error), tone = "error" } } }
        end
        local sum, peak = 0, 0
        for _, v in cpu_history do
            sum += v
            peak = math.max(peak, v)
        end
        local n = math.max(#cpu_history, 1)
        return {
            text = string.format("CPU %5.1f%%", m.cpu),
            tone = if m.cpu >= 80 then "warn" else nil, -- colour only when it means something
            value = m.cpu / 100,
            series = cpu_history,
            card = {
                { label = "Now", text = string.format("%.1f%%", m.cpu) },
                { label = "Average", text = string.format("%.1f%% over %d min", 100 * sum / n, math.ceil(n * 5 / 60)) },
                { label = "Peak", text = string.format("%.1f%%", 100 * peak) },
                sampled_row(),
            },
        }
    end,
})

tern.chrome.widget("date", {
    name = "Date",
    render = function()
        local m = status.metrics
        if not m then
            return nil
        end
        return { text = text(m.date), card = { { text = text(m.weekday or m.date) } } }
    end,
})

tern.chrome.widget("clock", {
    name = "Clock",
    render = function()
        local m = status.metrics
        if not m then
            return nil
        end
        return {
            text = text(m.clock),
            card = { { label = "Time", text = text(m.clock) }, { label = "Zone", text = text(m.zone or ""), tone = "muted" } },
        }
    end,
})

tern.chrome.widget("host", {
    name = "Host",
    description = "This machine's name",
    render = function()
        local m = status.metrics
        if not m then
            return nil
        end
        return { text = text(m.host), card = { { label = "Host", text = text(m.host) }, sampled_row() } }
    end,
})

-- ── Card buttons ─────────────────────────────────────────────────────────

tern.on("widget_action", function(ev)
    if ev.widget == "music" and ev.row == "transport" then
        run(collector("spotify", ev.act), function(value, failure)
            publish("music", value, failure)
        end)
        return true
    end
    if ev.widget == "kube" and ev.act == "use" then
        local contexts = status.metrics and status.metrics.kube_contexts or {}
        local name = contexts[tonumber(string.match(ev.row, "^ctx%-(%d+)$") or "")]
        if name then
            run(collector("use-context", name), function(value, failure)
                publish("metrics", value, failure)
            end)
        end
        return true
    end
    return false
end)

collect("metrics", 5000)
collect("music", 10000)
