-- Powerline widgets for Tern's widget bar: Spotify, Kubernetes context, CPU, date, clock, host.
--
-- Everything runs on the host (the session daemon): collect.py samples off the UI thread, and
-- each widget renders from the latest sample. Hover cards carry the details and the buttons
-- (Spotify transport, switching kube context); their clicks arrive as `widget_action` here.
-- Place the widgets with palette › Edit widgets… (`powerline/music`, `powerline/kube`, …).

local status = {} -- the latest sample of each collector mode, and its last failure
local cpu_history = {} -- 0–1 samples, oldest first, for the CPU widget's graph style
local HISTORY = 60 -- 5 minutes at the 5 s metrics interval

-- The host has no clock to ask, so age is counted in the watchdog's 5 s beats.
local beat = 0
local seen = { metrics = 0, music = 0 } -- the beat of each mode's last sample
local LIMIT = { metrics = 4, music = 8 } -- beats without a sample before its widgets say so
local shown = {} -- which modes the bar currently shows as stale

-- Card rows hold at most 200 characters; a longer one is left out whole.
local function text(value)
    local s = string.gsub(tostring(value), "%c", " ")
    local length = utf8.len(s)
    if length and length > 200 then
        s = string.sub(s, 1, utf8.offset(s, 200) - 1) .. "…"
    elseif not length then
        s = string.sub(s, 1, 200)
    end
    return s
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

-- A failed run keeps the last sample on show; `stale` takes over once too many are missed.
local function publish(mode, value, failure)
    status[mode .. "_error"] = failure
    if value then
        status[mode] = value
        seen[mode] = beat
        if mode == "metrics" and value.cpu then
            table.insert(cpu_history, value.cpu / 100)
            if #cpu_history > HISTORY then
                table.remove(cpu_history, 1)
            end
        end
    end
    tern.chrome.refresh()
end

local function collect(mode, interval)
    local poll
    poll = function()
        local argv = collector(mode)
        if mode == "metrics" and status.metrics and status.metrics.cpu_ticks then
            -- CPU is the load since the previous sample: the whole interval, not a short burst.
            table.insert(argv, table.concat(status.metrics.cpu_ticks, ","))
        end
        run(argv, function(value, failure)
            tern.timer(interval, poll) -- first: a failing publish must not end the loop
            publish(mode, value, failure)
        end)
    end
    poll()
end

local function stale(mode)
    return beat - seen[mode] > LIMIT[mode]
end

-- Samples that stop arriving, whatever the cause, must not leave a confident old number up.
local function watch()
    tern.timer(5000, watch)
    beat += 1
    local changed = false
    for mode in LIMIT do
        local now = stale(mode)
        if now ~= (shown[mode] or false) then
            shown[mode], changed = now, true
        end
    end
    if changed then
        tern.chrome.refresh()
    end
end

local function stale_view(mode, label)
    local last = status[mode]
    return {
        text = label,
        tone = "error",
        card = {
            { label = "Status", text = "No fresh sample: the collector stopped answering", tone = "error" },
            { label = "Error", text = text(status[mode .. "_error"] or "none reported"), tone = "muted" },
            { label = "Last sample", text = if last and last.sampled_at then text(last.sampled_at) else "none", tone = "muted" },
        },
    }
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
        if stale("music") then
            return stale_view("music", "♪ stale")
        end
        local music = status.music
        if music and music.state == "unavailable" then
            return {
                text = "♪ unavailable",
                tone = "error",
                card = { { label = "Spotify", text = text(music.error), tone = "error" } },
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
        if stale("metrics") then
            return stale_view("metrics", "⎈ stale")
        end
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
        if stale("metrics") then
            return stale_view("metrics", "CPU stale")
        end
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
                { label = "Last 5 s", text = string.format("%.1f%%", m.cpu) },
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
        if stale("metrics") then
            return stale_view("metrics", "---- -- --")
        end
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
        if stale("metrics") then
            return stale_view("metrics", "--:--")
        end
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
                if value and status.metrics then
                    status.metrics.kube, status.metrics.kube_contexts, status.metrics.kube_error = value.kube, value.kube_contexts, value.kube_error
                end
                status.metrics_error = failure
                tern.chrome.refresh()
            end)
        end
        return true
    end
    return false
end)

collect("metrics", 5000)
collect("music", 10000)
watch()
