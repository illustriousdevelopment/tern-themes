-- Agent state for the agent pane on screen.
--
-- Tern's DOM carries no per-pane agent state (only Carly-run agents get `.working`), so this
-- swaps one sheet, `agent-state`, to match the focused pane's agent: agent-working.css while it
-- works, agent-waiting.css while it waits for you, nothing otherwise. agent.css holds the rest.
-- The manifest's `styles` carry everything else in this plugin.

local sheets = {} -- agent state → CSS, read once per window
local shown = false -- state the sheet reflects; false until the first apply

local function apply(cx)
    local focused = cx.session:focused()
    local state = nil
    for _, agent in cx.agents:list() do
        if agent.pane == focused then
            state = agent.state
            break
        end
    end
    if state == shown then
        return
    end
    shown = state
    tern.css("agent-state", sheets[state] or "")
end

local function load(cx, state, file)
    -- Off the UI thread: a synchronous read could stall a frame.
    cx.docs:read(tern.plugin.dir .. "/" .. file):next(function(text, failure, later)
        if failure then
            error(failure)
        end
        sheets[state] = text
        shown = false
        apply(later or cx)
    end)
end

tern.timer(0, function(cx)
    load(cx, "working", "agent-working.css")
    load(cx, "waiting_input", "agent-waiting.css")
end)
tern.on("agent_state", function(_, cx)
    apply(cx)
end)
tern.on("focus", function(_, cx)
    apply(cx)
end)

-- Stable tab colours.
--
-- Sidebar icon colours used to follow a tab's position, so they shifted whenever a tab moved or
-- closed. Instead each tab gets Tern's own tab colour from its title's prefix ("API: …",
-- "DOCS: …"), so every tab of a kind keeps the same colour. Tabs without a prefix stay uncoloured.
-- A colour you set yourself (tab menu) is left alone: only tabs with no colour, or the colour this
-- plugin gave them, are touched.

local PALETTE = { "blue", "green", "orange", "red", "purple", "teal", "yellow", "pink" }
local given = {} -- tab id → colour this plugin set

local function prefix_of(tab)
    local label = tab.name or tab.title or ""
    -- Skip a leading icon glyph and spaces, then take an uppercase word before ":".
    return string.match(label, "^[^%w]*([%u%d][%u%d_-]*):")
end

local function colour_for(prefix)
    local hash = 5381
    for i = 1, #prefix do
        hash = (hash * 33 + string.byte(prefix, i)) % 2147483647
    end
    return PALETTE[hash % #PALETTE + 1]
end

local function colour_tabs(cx)
    for _, tab in cx.session:tabs() do
        local prefix = prefix_of(tab)
        local want = if prefix then colour_for(prefix) else nil
        local ours = tab.color == nil or tab.color == given[tab.id] or (want ~= nil and tab.color == want)
        if ours and tab.color ~= want then
            cx.layout:color_tab(tab.id, want)
        end
        if ours then
            given[tab.id] = want
        end
    end
end

tern.timer(0, colour_tabs)
for _, event in { "tab_created", "title", "focus" } do
    tern.on(event, function(_, cx)
        colour_tabs(cx)
    end)
end

-- Icon centring. Tern draws a tab's icon glyph in a box that sits it high; emoji also sit left,
-- nerd-font icons don't. slateline.css centres emoji (the common case); this sheet gives tabs
-- whose title starts with a nerd-font icon (Private Use Area code points) their own offset. CSS
-- can't tell the two apart, but each tab row's `title` starts with its icon, so a selector can.

local glyph_sheet = nil

local function is_private_use(cp)
    return (cp >= 0xE000 and cp <= 0xF8FF) or cp >= 0xF0000
end

local function centre_icons(cx)
    local seen, rules = {}, {}
    for _, tab in cx.session:tabs() do
        local label = tab.name or tab.title or ""
        local ok, cp = pcall(utf8.codepoint, label, 1)
        if ok and cp and is_private_use(cp) then
            local glyph = utf8.char(cp)
            if not seen[glyph] then
                seen[glyph] = true
                table.insert(rules, `html.tn-themed[data-theme='dark'] #sidebar .nav-row[title^="{glyph}"] .tn-dk-g`)
            end
        end
    end
    local sheet = if #rules > 0 then table.concat(rules, ",\n") .. " {\n    padding: 2px 0 0 0.4px;\n}\n" else ""
    if sheet ~= glyph_sheet then
        glyph_sheet = sheet
        tern.css("tile-glyphs", sheet)
    end
end

tern.timer(0, centre_icons)
for _, event in { "tab_created", "title", "focus" } do
    tern.on(event, function(_, cx)
        centre_icons(cx)
    end)
end
