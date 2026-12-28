--
-- Menu bar status for pi coding agent sessions.
--
-- Driven by ~/.pi/agent/extensions/notify.ts through the `hs` CLI:
--   hs -q -c 'piStatus(_cli.args)' -- <pid> <state> <label> [detail]
--
-- States: "working", "waiting", "ready", "gone" (removes the session).
-- Requires hs.ipc (loaded in init.lua).
--

local terminalApp = "com.mitchellh.ghostty"
local settingsKey = "pi.sessions"

local icons = { waiting = "❓", ready = "✅", working = "⏳" }
-- Highest priority first: the menu bar title shows the most urgent state.
local priority = { "waiting", "ready", "working" }

-- Survive config reloads (init.lua reloads on every .lua change).
local sessions = hs.settings.get(settingsKey) or {}
local menu = nil

local function save()
	hs.settings.set(settingsKey, sessions)
end

local function focusTerminal()
	hs.application.launchOrFocusByBundleID(terminalApp)
end

local function countByState()
	local counts = { waiting = 0, ready = 0, working = 0 }
	for _, s in pairs(sessions) do
		if counts[s.state] then
			counts[s.state] = counts[s.state] + 1
		end
	end
	return counts
end

local function title()
	local counts = countByState()
	for _, state in ipairs(priority) do
		local n = counts[state]
		if n > 0 then
			return "π " .. icons[state] .. (n > 1 and (" " .. n) or "")
		end
	end
	return nil
end

local function menuItems()
	local items = {}
	local pids = {}
	for pid in pairs(sessions) do
		table.insert(pids, pid)
	end
	table.sort(pids, function(a, b)
		return (sessions[a].since or 0) > (sessions[b].since or 0)
	end)

	for _, pid in ipairs(pids) do
		local s = sessions[pid]
		local text = (icons[s.state] or "•") .. "  " .. s.label
		if s.detail and s.detail ~= "" then
			text = text .. " — " .. s.detail
		end
		text = text .. "  (" .. os.date("%H:%M", s.since) .. ")"
		table.insert(items, {
			title = text,
			fn = function()
				focusTerminal()
				if sessions[pid] and sessions[pid].state == "ready" then
					sessions[pid] = nil
					save()
					piRefresh()
				end
			end,
		})
	end

	table.insert(items, { title = "-" })
	table.insert(items, {
		title = "Clear finished",
		fn = function()
			for pid, s in pairs(sessions) do
				if s.state == "ready" then
					sessions[pid] = nil
				end
			end
			save()
			piRefresh()
		end,
	})
	return items
end

function piRefresh()
	local t = title()
	if not t then
		if menu then
			menu:delete()
			menu = nil
		end
		return
	end
	if not menu then
		menu = hs.menubar.new()
		menu:setMenu(menuItems)
	end
	menu:setTitle(t)
	menu:setTooltip("pi sessions")
end

-- Called from the CLI. Accepts either a table (_cli.args) or positional args.
function piStatus(pid, state, label, detail)
	if type(pid) == "table" then
		local args = {}
		for _, a in ipairs(pid) do
			if a ~= "--" then
				table.insert(args, a)
			end
		end
		pid, state, label, detail = table.unpack(args)
	end
	if not pid or not state then
		return "usage: piStatus(pid, state, label, detail)"
	end

	pid = tostring(pid)
	if state == "gone" then
		sessions[pid] = nil
	else
		sessions[pid] = {
			state = state,
			label = label or "pi",
			detail = detail,
			since = os.time(),
		}
	end
	save()
	piRefresh()
	return "ok"
end

-- Drop sessions whose pi process died without saying goodbye.
local function pruneDead()
	local changed = false
	for pid in pairs(sessions) do
		local n = tonumber(pid)
		if not n or not os.execute("kill -0 " .. n .. " 2>/dev/null") then
			sessions[pid] = nil
			changed = true
		end
	end
	if changed then
		save()
		piRefresh()
	end
end

piPruneTimer = hs.timer.doEvery(60, pruneDead)
pruneDead()
piRefresh()
