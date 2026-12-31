-- Super-Broadcast for the CGT Lua API
-- Run through Developer Menu > Executor.

local running, ready, finished = false, false, false
local copyMode = false
local total, gems = 0, 0
local waited, retry = 0, 0 -- milliseconds

local function get(id)
    local c = UI.Get(id)
    return c and c.value
end

local function field(id)
    return (tostring(get(id) or ""):gsub("[\r\n]", " "))
end

local function limit()
    -- one Super-Broadcast every 3 minutes (60 minutes = 20 broadcasts)
    return math.max(1, math.ceil((tonumber(field("minutes")) or 60) / 3))
end

-- Discord custom emojis (<:name:id>), webhook only
local EMOJI = {
    player = "<:player:1569531369460207737>",
    world = "<:world:1584527583079309343>",
    sending = "<:sending:1587873005504307380>",
    text = "<:text:1584952432037724270>",
    outcome = "<:outcome:1587872911383994468>",
    gems = "<:gems:1584955605104197703>",
    wl = "<:wl:1586621436053823660>",
    dl = "<:dl:1586621384803754155>",
    bgl = "<:bgl:1586620760137666670>",
}

-- 1,000 gems = 1 WL, 100 WL = 1 DL, 100 DL = 1 BGL
-- icons is optional; without it the in-game UI shows plain WL/DL/BGL
local function outcome(icons)
    icons = icons or {wl = "WL", dl = "DL", bgl = "BGL"}
    local bgl = math.floor(gems / 10000000)
    local dl = math.floor((gems % 10000000) / 100000)
    local wl = string.format("%.3f", (gems % 100000) / 1000)
        :gsub("0+$", ""):gsub("%.$", ""):gsub("%.", ",")
    local parts = {}
    if bgl > 0 then parts[#parts + 1] = bgl .. " " .. icons.bgl end
    if dl > 0 then parts[#parts + 1] = dl .. " " .. icons.dl end
    if wl ~= "0" or #parts == 0 then parts[#parts + 1] = wl .. " " .. icons.wl end
    return table.concat(parts, " ")
end

local function refresh(status)
    local n = limit()
    if status then UI.Set("status", {text = status}) end
    UI.Set("progress", {value = math.min(total / n, 1), text = total .. "/" .. n})
    UI.Set("gems", {text = "Gems used: " .. gems .. " (" .. outcome() .. ")"})
end

local function say(text)
    SendPacket(2, "action|input\n|text|" .. text)
end

local function json(s)
    return (tostring(s):gsub('[%c"\\]', function(c)
        return string.format("\\u%04x", c:byte())
    end))
end

local function sendWebhook()
    local url = field("webhook"):match("^%s*(.-)%s*$")
    if url == "" then return end
    local name = GetLocal().name:gsub("`.", ""):gsub("@", "")
        :gsub(" of Legend", ""):gsub("%[BOOST%]", ""):gsub("%[ELITE%]", "")
    local function f(title, value, inline)
        return string.format('{"name":"%s","value":"%s","inline":%s}',
            title, json(value), tostring(inline))
    end
    local body = '{"embeds":[{"title":"Super Broadcast Webhook","color":16747520,"fields":['
        .. table.concat({
            f(EMOJI.player .. " Player Name", name, false),
            f(EMOJI.world .. " World Name", field("world"), true),
            f(EMOJI.sending .. " Broadcast Sending", total .. "/" .. limit(), true),
            f(EMOJI.text .. " Text Broadcast", (field("text"):gsub("`.", "")), false),
            f(EMOJI.outcome .. " Outcome", outcome(EMOJI), true),
            f(EMOJI.gems .. " Used GEMS", gems, true),
        }, ",") .. "]}]}"
    local ok, r = pcall(MakeRequest, url, "POST", {["Content-Type"] = "application/json"}, body)
    if not ok then
        Log("Webhook failed: " .. tostring(r))
    elseif r.error then
        Log("Webhook failed: " .. r.status .. " " .. r.errorMessage)
    end
end

local world = ""
pcall(function() world = GetWorld().name end)

UI.Window("sb", {title = "Super-Broadcast", width = 400, height = 440})
UI.Text("l1", {parent = "sb", text = "Broadcast text"})
UI.Input("text", {parent = "sb", value = "Your broadcast text"})
UI.Text("l2", {parent = "sb", text = "Run time in minutes (1 SB every 3 minutes)"})
UI.Input("minutes", {parent = "sb", value = "60"})
UI.Text("l3", {parent = "sb", text = "World name"})
UI.Input("world", {parent = "sb", value = world})
UI.Text("l4", {parent = "sb", text = "Discord webhook URL (optional)"})
UI.Input("webhook", {parent = "sb", value = ""})
UI.Separator("line", {parent = "sb"})
UI.Button("start", {parent = "sb", text = "Start"})
UI.SameLine("s1", {parent = "sb"})
UI.Button("stop", {parent = "sb", text = "Stop"})
UI.SameLine("s2", {parent = "sb"})
UI.Button("reset", {parent = "sb", text = "Reset"})
UI.SameLine("s3", {parent = "sb"})
UI.Button("copy", {parent = "sb", text = "Copy from sign"})
UI.Progress("progress", {parent = "sb", value = 0, text = "0/20"})
UI.Text("gems", {parent = "sb", text = "Gems used: 0"})
UI.Text("status", {parent = "sb", text = "Stopped"})

Script.On("OnUI", "sb_ui", function(id, event)
    if event == "close" and id == "sb" then
        KillMe()
    elseif event == "change" and id == "minutes" then
        refresh()
    elseif event ~= "click" then
        return
    elseif id == "start" then
        if field("text") == "" then
            refresh("Enter the broadcast text first")
            return
        end
        if finished or total >= limit() then total, gems, finished = 0, 0, false end
        running, ready = true, true
        waited, retry = 0, 0
        refresh("Running")
    elseif id == "stop" then
        running, ready = false, false
        refresh("Stopped")
    elseif id == "reset" then
        running, ready, finished = false, false, false
        total, gems = 0, 0
        refresh("Stopped")
    elseif id == "copy" then
        copyMode = true
        refresh("Wrench the sign with your text")
    end
end)

Script.On("OnVariant", "sb_variant", function(v)
    local msg = tostring(v[1] or "")
    if v[0] == "OnDialogRequest" and copyMode then
        local text = msg:match("display_text||(.-)|128|")
        if text and msg:find("Sign") then
            UI.Set("text", {value = text})
            copyMode = false
            refresh("Text copied from sign")
        end
    elseif v[0] == "OnConsoleMessage" then
        if msg:find("sent.", 1, true) then
            local used = msg:gsub(",", ""):match("(%d+) Gems")
            if used then
                gems = gems + tonumber(used)
                refresh()
            end
        end
        if running then
            local clean = msg:gsub("`.", ""):lower()
            if clean:find("annoy with broadcasts again", 1, true) then
                ready = true
                Log("Cooldown over, sending the next broadcast")
            end
        end
    end
    return false
end)

local function target()
    return (field("world"):match("^%s*(.-)%s*$"):upper())
end

local function inTargetWorld()
    local ok, name = pcall(function() return GetWorld().name end)
    if not ok or not name or name == "" then return false end
    return target() == "" or name:upper() == target()
end

while true do
    local here = running and inTargetWorld()
    if running then
        waited = waited + 100
        -- the cooldown message can be missed while offline
        if waited >= 210000 then ready = true end
        if here then
            retry = 0
        else
            retry = retry - 100
            if retry <= 0 and target() ~= "" then
                retry = 10000
                refresh("Not in " .. target() .. ", trying to rejoin")
                pcall(SendPacket, 3, "action|join_request\nname|" .. target() .. "\ninvitedWorld|0")
            end
        end
    end
    if here and ready then
        ready, waited = false, 0
        if total < limit() then
            say("/sb " .. field("text"))
            total = total + 1
            refresh("Running")
            Sleep(2000)
            say("(megaphone) : `9Super-Broadcast sent `0(" .. total .. "/" .. limit() .. ")")
            refresh("Waiting for the next broadcast")
            Sleep(500)
            local ok, err = pcall(sendWebhook)
            if not ok then Log("Webhook skipped: " .. tostring(err)) end
        end
        if total >= limit() then
            running, finished = false, true
            say("`2Done")
            refresh("Done")
        end
    end
    Sleep(100)
end
