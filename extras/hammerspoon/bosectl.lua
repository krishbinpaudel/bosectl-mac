-- Hammerspoon helper: run bosectl only while Bose headphones are connected to
-- this Mac, so its menu bar icon is there only when there's something to control.
--
-- Install: bosectl's gear menu > Show Only While Connected (Hammerspoon).
-- bosectl ships this file and sets it up. By hand instead:
--   cp extras/hammerspoon/bosectl.lua ~/.hammerspoon/
--   echo 'require("bosectl").start()' >> ~/.hammerspoon/init.lua
-- then Reload Config from the Hammerspoon menu.
--
-- No settings and no polling. bosectl lists the Bose headphones paired with
-- this Mac in ~/Library/Application Support/bosectl/headphones.json. When
-- macOS adds or removes an audio device, this checks whether any of them is
-- now an audio device here (Bluetooth device UIDs contain the address, so
-- renaming the headphones doesn't matter).

local M = {}

local BUNDLE_ID = "io.github.krishbinpaudel.bosectl"
local LIST = os.getenv("HOME") .. "/Library/Application Support/bosectl/headphones.json"
local QUIT_DELAY = 5 -- seconds; rides out brief Bluetooth dropouts

local log = hs.logger.new("bosectl", "info")
local quitTimer = nil

local function hexDigits(text)
	return (text or ""):gsub("[^%x]", ""):upper()
end

-- Addresses of our headphones, or nil when bosectl hasn't written the list
-- yet (it has never run). Read on each change: it's tiny and changes rarely.
local function knownAddresses()
	local list = hs.json.read(LIST)
	if not list or type(list.headphones) ~= "table" then
		return nil
	end
	local addresses = {}
	for _, entry in ipairs(list.headphones) do
		local digits = hexDigits(entry.address)
		if #digits == 12 then
			table.insert(addresses, digits)
		end
	end
	return addresses
end

local function connected(addresses)
	for _, device in ipairs(hs.audiodevice.allDevices()) do
		local uid = hexDigits(device:uid())
		for _, address in ipairs(addresses) do
			if uid:find(address, 1, true) then
				return true
			end
		end
	end
	return false
end

local function running()
	return hs.application.get(BUNDLE_ID)
end

local function update()
	local addresses = knownAddresses()
	if not addresses then
		-- Don't know which headphones are ours yet: leave bosectl alone.
		return
	end
	if connected(addresses) then
		if quitTimer then
			quitTimer:stop()
			quitTimer = nil
		end
		if not running() then
			log.i("headphones connected, starting bosectl")
			-- -g: start in the background without taking focus.
			hs.task.new("/usr/bin/open", nil, { "-g", "-b", BUNDLE_ID }):start()
		end
	elseif running() and not quitTimer then
		quitTimer = hs.timer.doAfter(QUIT_DELAY, function()
			quitTimer = nil
			local app = running()
			local now = knownAddresses()
			if app and now and not connected(now) then
				log.i("headphones disconnected, quitting bosectl")
				app:kill() -- a normal Quit, not a force quit
			end
		end)
	end
end

function M.start()
	hs.audiodevice.watcher.setCallback(function(event)
		if event == "dev#" then -- the list of audio devices changed
			update()
		end
	end)
	hs.audiodevice.watcher.start()
	update()
end

return M
