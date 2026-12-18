-- tools/snap.lua: headless store frames. Runs the real main.lua update loop
-- under a stub, steers it into a few poses, records each frame's draw calls
-- as JSON that tools/snap_render.py rasterises with the real sprite tables
-- and the system font. For when the simulator cannot be captured.
--   lua tools/snap.lua <outdir> && python3 tools/snap_render.py <outdir>
local OUT = arg[1] or "snaps"
os.execute("mkdir -p '" .. OUT .. "'")
local held, taps, crank, ms = {}, {}, 0, 0
local ops = {}
local function q(v)
	if type(v) == "string" then return string.format("%q", v) end
	if type(v) == "table" then local t = {} for i, x in ipairs(v) do t[i] = tostring(x) end return "[" .. table.concat(t, ",") .. "]" end
	if v == nil then return "null" end
	return tostring(v)
end
local function rec(name)
	return function(...)
		local p = {}
		for i = 1, select("#", ...) do p[i] = q((select(i, ...))) end
		ops[#ops + 1] = '["' .. name .. '"' .. (#p > 0 and "," or "") .. table.concat(p, ",") .. "]"
	end
end
-- Asheville Sans 14 Bold widths, for centring text the way the device does
local FONT = os.getenv("HOME") .. "/Developer/PlaydateSDK/Resources/Fonts/Asheville/Asheville Sans 14 Bold/Asheville-Sans-14-Bold"
local widths, tracking = {}, 0
for line in io.lines(FONT .. ".fnt") do
	local tr = line:match("^tracking=(%-?%d+)")
	if tr then tracking = tonumber(tr) end
	local ch, w = line:match("^(%S+)\t+(%d+)$")
	if ch and #ch <= 4 then if ch == "space" then ch = " " end if not widths[ch] then widths[ch] = tonumber(w) end end
end
local function textW(s)
	local w = 0
	for ch in s:gmatch(utf8.charpattern) do w = w + (widths[ch] or 8) + tracking end
	return math.max(0, w - tracking)
end
local function image(name, idx, w, h, scale)
	return {
		getSize = function() return w, h end,
		scaledImage = function(self, s) return image(name, idx, math.floor(w * s), math.floor(h * s), s) end,
		draw = function(_, x, y, flip)
			ops[#ops + 1] = ('["img",%q,%d,%s,%s,%d,%s]'):format(name, idx, q(x), q(y), flip or 0, q(scale or 1))
		end,
	}
end
local gfx = setmetatable({
	kColorBlack = 0, kColorWhite = 1, kDrawModeFillWhite = "fillWhite", kDrawModeCopy = "copy", kDrawModeInverted = "inverted",
	kImageUnflipped = 0, kImageFlippedX = 1,
	image = { new = function(path)
		local name = path:match("images/(%w+)")
		local sp = Sprites[name] or { w = 400, h = 240 }
		return image(name, 0, sp.w, sp.h)
	end },
	imagetable = { new = function(path)
		local name = path:match("images/(%w+)")
		local sp = Sprites[name]
		return { getImage = function(_, i) return image(name, i, sp.w, sp.h) end }
	end },
	getTextSize = function(s) return textW(s), 18 end,
	clear = function(c) ops = { '["clear",' .. c .. "]" } end,
}, { __index = function(_, k) return rec(k) end })
local function soundObj() return setmetatable({}, { __index = function() return function() end end }) end
local stored = { best = 24650, bestSortie = 5, lever = "steady", music = true }
local menu = {}
playdate = {
	graphics = gfx,
	sound = { kWaveSquare = 1, kWaveTriangle = 2, kWaveNoise = 3, kWaveSine = 4, kWaveSawtooth = 5,
		synth = { new = soundObj }, getCurrentTime = function() return ms / 1000 end },
	display = { setRefreshRate = function() end, setInverted = function(v) inverted = v end },
	datastore = { read = function() return stored end, write = function() end },
	getSystemMenu = function()
		return { addOptionsMenuItem = function(_, t, _, _, cb) menu[t] = cb end,
			addCheckmarkMenuItem = function(_, t, _, cb) menu[t] = cb end }
	end,
	kButtonLeft = "left", kButtonRight = "right", kButtonA = "a", kButtonB = "b", kButtonUp = "up", kButtonDown = "down",
	buttonIsPressed = function(b) return held[b] == true end,
	buttonJustPressed = function(b) return taps[b] == true end,
	getCrankPosition = function() return crank end,
	isCrankDocked = function() return false end,
	getCurrentTimeMilliseconds = function() return ms end,
	getSecondsSinceEpoch = function() return 12345 end,
	kButtonA = "a", kButtonB = "b",
}
function import(name)
	if not name:find("CoreLibs") then dofile("source/" .. name .. ".lua") end
end
dofile("source/main.lua")
math.randomseed(1)

local function frame(step, keys)
	crank = (crank + (step or 0)) % 360
	ms = ms + 33
	held = keys or {}
	playdate.update()
	taps = {}
end
local function shoot(name)
	frame(0, held)
	local f = io.open(OUT .. "/" .. name .. ".json", "w")
	f:write("[" .. table.concat(ops, ",\n") .. "]")
	f:close()
	print("pose " .. name)
end
local P = { skill = 1, seed = 4 }
local function play(n, until_)
	for _ = 1, n do
		local inp = Pilot.input(st, P)
		taps = { a = inp.a, b = inp.b }
		frame(inp.crank, { left = inp.left, right = inp.right, a = inp.aHeld })
		if until_ and until_() then return true end
	end
end
local function find(kind)
	local got = false
	local tick = Rescue.tick
	Rescue.tick = function(R, i, dt) local e = tick(R, i, dt) for _, v in ipairs(e) do if v.kind == kind then got = true end end return e end
	return function() local g = got got = false return g end, function() Rescue.tick = tick end
end
for _ = 1, 20 do frame() end
shoot("01-title")
taps.a = true; frame()
for _ = 1, 20 do frame() end
shoot("02-card")
taps.a = true; frame()
st.lives = 9
play(90)
shoot("03-fly")
local opened, undo = find("open")
play(900, opened)
undo()
play(4)
shoot("04-bomb")
play(900, function() return st.cop.landed == "island" and st.cop.seats >= 1 end)
play(8)
shoot("05-board")
-- combat: sortie 4 with a gyro in front and flak in the air
st = Rescue.new("A", 9, 4)
st.phase = "play"
st.lives = 9
st.gyroT = 6
play(30 * 40, function() return #st.gyros > 0 and math.abs(st.gyros[1].x - st.cop.x) < 170 end)
shoot("06-combat")
-- the airship
st = Rescue.new("A", 5, 5)
st.phase = "play"
st.lives, st.zepT = 9, 0.5
st.zepT = nil
st.zep = { x = 700, y = 76, dir = -1, hp = 10, alive = true, dropT = 3, flash = 0 }
play(30 * 40, function() return st.zep and st.zep.alive and math.abs(st.zep.x - st.cop.x) < 150 end)
shoot("07-airship")
-- home: unloading at the lighthouse
st = Rescue.new("A", 3, 1)
st.phase = "play"
st.cop.seats = 6
st.cop.hp = 2
for _ = 1, 25 do frame() end
shoot("08-home")
-- tally
st.saved, st.lost = st.S.total, 0
st.cop.seats = 0
st.people = {}
for _ = 1, 100 do frame() end
shoot("09-tally")
st.over, st.overT, st.score = true, 2, 12840
frame()
shoot("10-over")
