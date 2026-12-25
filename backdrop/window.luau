-- Backdrop: picks this hour's two pictures and hands them to backdrop.css.
--
-- images/index.txt (written by sync.py) lists the pictures, one file name per line, already in
-- a shuffled order. The number of whole periods since 1970 indexes that list, so every window,
-- and a window opened later, shows the same pictures at the same time. The second picture is
-- half the list away, so it is not simply the next period's first.

local PERIOD = 3600 -- seconds a picture stays

local names = {} -- file names in images/, in rotation order
local shown = nil -- period the `now` sheet reflects

local function apply()
    local count = #names
    if count == 0 then
        return
    end
    local period = os.time() // PERIOD
    if period == shown then
        return
    end
    shown = period
    local first = names[period % count + 1]
    local second = names[(period + count // 2) % count + 1]
    tern.css("now", string.format("html { --bd-a: url(images/%s); --bd-b: url(images/%s); }", first, second))
end

local function tick()
    apply()
    -- Half a second past the turn of the period, so it has turned when this runs.
    tern.timer((PERIOD - os.time() % PERIOD) * 1000 + 500, tick)
end

tern.timer(0, function(cx)
    -- Off the UI thread: a synchronous read could stall a frame.
    cx.docs:read(tern.plugin.dir .. "/images/index.txt"):next(function(text, failure)
        if failure then
            error("backdrop: no pictures yet; run sync.py (" .. tostring(failure) .. ")")
        end
        for name in string.gmatch(text, "[^\r\n]+") do
            table.insert(names, name)
        end
        tick()
    end)
end)

-- A timer does not run while the computer sleeps; the first focus change after waking catches up.
tern.on("focus", apply)
