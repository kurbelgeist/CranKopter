-- test_game.lua: the real main.lua and the real pd.update under a stub, so
-- every path is reached the way a player reaches it (title -> card -> play).
-- The stub only offers calls the SDK has. Run from CranKopter/CranKopter/:
--   lua tests/test_game.lua
local passes, fails = 0, 0
local function ok(c, m)
	if c then passes = passes + 1 else fails = fails + 1; print("FAIL: " .. m) end
end

local held, taps, crank, ms, played, menuCb, docked = {}, {}, 0, 0, 0, {}, false
local offscreen, texts = 0, {}
local offX, offY = 0, 0
local SDK = { fillRect = 1, drawRect = 1, fillCircleAtPoint = 1, drawCircleAtPoint = 1, fillTriangle = 1,
	drawLine = 1, drawText = 1, setColor = 1, setPattern = 1, setLineWidth = 1, setImageDrawMode = 1,
	setDrawOffset = 1, clear = 1, fillPolygon = 1, fillEllipseInRect = 1, drawEllipseInRect = 1 }
local function rec(name)
	assert(SDK[name], "not an SDK graphics call: " .. name)
	return function(...)
		local a = { ... }
		for _, v in ipairs(a) do if type(v) == "number" and v ~= v then error("NaN draw arg in " .. name) end end
		-- any primitive wholly off the 400x240 screen makes the firmware log
		-- "inverted rect" every frame: flag its bounding box
		local x0, y0, x1, y1
		if name == "fillRect" or name == "drawRect" or name == "fillEllipseInRect" or name == "drawEllipseInRect" then
			x0, y0, x1, y1 = a[1], a[2], a[1] + a[3], a[2] + a[4]
		elseif name == "fillCircleAtPoint" or name == "drawCircleAtPoint" then
			x0, y0, x1, y1 = a[1] - a[3], a[2] - a[3], a[1] + a[3], a[2] + a[3]
		elseif name == "fillTriangle" or name == "drawLine" or name == "fillPolygon" then
			x0, y0, x1, y1 = 1e9, 1e9, -1e9, -1e9
			for i = 1, #a - 1, 2 do
				x0, x1 = math.min(x0, a[i]), math.max(x1, a[i])
				y0, y1 = math.min(y0, a[i + 1]), math.max(y1, a[i + 1])
			end
		end
		if (name == "fillRect" or name == "drawRect") and (a[3] < 0 or a[4] < 0) then
			print("negative rect", name, a[1], a[2], a[3], a[4], debug.traceback("", 2):match("main.lua:%d+"))
			offscreen = offscreen + 1
		end
		if x0 then
			local dx, dy = offX or 0, offY or 0
			if x1 + dx < 0 or x0 + dx > 400 or y1 + dy < 0 or y0 + dy > 240 then
				offscreen = offscreen + 1
				if offscreen < 6 then print("offscreen", name, x0, y0, x1, y1, debug.traceback("", 2):match("main.lua:%d+")) end
			end
		end
		if name == "setDrawOffset" then offX, offY = a[1], a[2] end
		if name == "drawText" then texts[#texts + 1] = a[1] end
	end
end
local drawn = 0
local img = { draw = function(_, x, y)
		if x ~= x or y ~= y then error("NaN draw") end
		drawn = drawn + 1
		local dx = offX or 0
		if x + dx > 400 or x + dx < -110 or y > 240 or y < -50 then
			offscreen = offscreen + 1
			if offscreen < 6 then print("offscreen image", x, y, debug.traceback("", 2):match("main.lua:%d+")) end
		end
	end,
	getSize = function() return 20, 20 end }
local TABLES = { copter = 6, person = 5, boat = 1, gyro = 2, zep = 2, mine = 1, gun = 1, stockade = 2, palm = 2 }
local gfx = setmetatable({ kColorBlack = 0, kColorWhite = 1, kDrawModeFillWhite = 2, kDrawModeCopy = 3, kDrawModeInverted = 4,
	kImageFlippedX = 1, kImageUnflipped = 0,
	getTextSize = function(s) return #s * 8, 16 end,
	image = { new = function(path)
		assert(io.open("source/" .. path .. ".png"), "missing image " .. path)
		return img
	end },
	imagetable = { new = function(path)
		local name = path:match("images/(%w+)")
		local sp = Sprites[name]
		assert(io.open(("source/%s-table-%d-%d.png"):format(path, sp.w, sp.h)), "missing image table " .. path)
		return { getImage = function(_, i)
			assert(math.type(i) == "integer" and i >= 1 and i <= TABLES[name], name .. " frame " .. tostring(i))
			return img
		end }
	end } },
	{ __index = function(_, k) return rec(k) end })
local tonal = 0
local function synth(wave)
	return { setADSR = function() end, setVolume = function() end,
		playMIDINote = function(_, n) played = played + 1 if wave ~= 3 then tonal = tonal + 1 lastTonal = n end end }
end
playdate = {
	graphics = gfx,
	sound = { kWaveSquare = 1, kWaveTriangle = 2, kWaveNoise = 3, kWaveSine = 4, kWaveSawtooth = 5,
		synth = { new = synth }, getCurrentTime = function() return ms / 1000 end },
	display = { setRefreshRate = function() end, setInverted = function(v) inverted = v end },
	getSystemMenu = function()
		return { addOptionsMenuItem = function(_, title, _, _, cb) menuCb[title] = cb end,
			addCheckmarkMenuItem = function(_, title, _, cb) menuCb[title] = cb end }
	end,
	kButtonUp = "up", kButtonDown = "down", kButtonLeft = "left", kButtonRight = "right", kButtonA = "a", kButtonB = "b",
	buttonIsPressed = function(b) return held[b] == true end,
	buttonJustPressed = function(b) return taps[b] == true end,
	getCrankPosition = function() return crank end,
	isCrankDocked = function() return docked end,
	getCurrentTimeMilliseconds = function() return ms end,
	getSecondsSinceEpoch = function() return 4242 end,
}
function import(name)
	if not name:find("CoreLibs") then dofile("source/" .. name .. ".lua") end
end
local stored
playdate.datastore = { read = function() return stored end, write = function(t)
	stored = {}
	for k, v in pairs(t) do stored[k] = v end
end }
dofile("source/main.lua")
ok(mode == "title", "boots to the title")
ok(type(playdate.gameWillResume) == "function", "resyncs the crank on resume")

local function frames(n, step)
	for _ = 1, n do
		crank = (crank + (step or 0)) % 360
		ms = ms + 33
		playdate.update()
		taps = {}
	end
end
local function collect(n, step, each)
	local got = {}
	local tick = Rescue.tick
	Rescue.tick = function(R, inp, dt)
		local e = tick(R, inp, dt)
		for _, v in ipairs(e) do got[v.kind] = (got[v.kind] or 0) + 1 end
		return e
	end
	for _ = 1, n do
		if each then each() end
		frames(1, step)
	end
	Rescue.tick = tick
	return got
end

-- ---------------------------------------------------------------- title
frames(30)
ok(mode == "title", "the title waits")
played = 0
frames(30)
ok(played > 0, "the title has music")
frames(3, 5)
ok(mode == "title", "a nudge of the crank does not start")
frames(8, 15)
ok(mode == "play" and st.phase == "card", "a turn of the crank starts: sortie 1's card")
texts = {}
frames(1)
local cardText = table.concat(texts, " | ")
ok(cardText:find("crank") and cardText:find("lever"), "sortie 1's card teaches the crank")
frames(60)
ok(st.phase == "card", "the card waits")
frames(10, 12)
ok(st.phase == "play", "a turn of the crank goes")

-- ---------------------------------------------------------------- the crank is the lever
local c = st.cop
frames(20)
ok(c.landed == "pad" or c.y < Rescue.PAD_Y, "on the pad (or already lifting from the card's crank)")
frames(20, 12)
ok(not st.cop.landed and st.cop.y < Rescue.PAD_Y - 20, "cranking forward lifts the copter off the pad")
local y0 = st.cop.y
frames(30)
ok(math.abs(st.cop.y - y0) < 25 and math.abs(st.cop.vy) < 5, "the crank at rest: the copter hovers")
y0 = st.cop.y
frames(10, -12)
frames(15)
ok(st.cop.y > y0 + 20, "cranking back sinks it")
-- resume after cranking inside the system menu: no jump
crank = (crank + 170) % 360
playdate.gameWillResume()
local ty = st.cop.ty
frames(1)
ok(st.cop.ty == ty, "cranking in the system menu does not move the lever")
-- docked: the d-pad works the lever
docked = true
y0 = st.cop.y
held = { up = true }
frames(20)
held = {}
docked = false
ok(st.cop.y < y0 - 15, "with the crank docked, up climbs")
-- flying right moves the copter and the camera
local x0 = st.cop.x
held = { right = true }
frames(30)
held = {}
ok(st.cop.x > x0 + 40 and st.cop.face == 1, "right flies right")
-- fire
local got = collect(3, 0, function() taps.a = true end)
ok((got.shoot or 0) >= 1, "A fires the gun")
got = collect(3, 0, function() taps.b = true end)
ok((got.bomb or 0) == 1, "B drops a bomb")

-- the system menu preset
st.cop.y, st.cop.ty, st.cop.vy = 120, 120, 0
menuCb.lever("quick")
ok(st.preset == "B" and stored and stored.lever == "quick", "the lever menu switches the preset and saves it")
ty = st.cop.ty
frames(1, 10)
if math.abs((ty - st.cop.ty) - 5) >= 0.01 then print("  ", ty, st.cop.ty, st.cop.landed, st.cop.y, st.phase) end
ok(math.abs((ty - st.cop.ty) - 5) < 0.01, "quick: 10 degrees lift the lever 5 px")
menuCb.lever("reverse")
ty = st.cop.ty
frames(1, 10)
ok(st.cop.ty > ty, "reverse: forward sinks")
menuCb.lever("steady")
menuCb.music(false)
st.gyroT, st.boats = nil, {}
frames(45)          -- the test bomb lands first
tonal = 0
frames(30)
if tonal > 0 then print("  tonal", tonal, lastTonal, st.cop.y, st.cop.vy, st.cop.landed) end
ok(tonal == 0, "music off: only the rotor chop plays")
menuCb.music(true)

-- ---------------------------------------------------------------- a full sortie through main
do
	local P = { skill = 1, seed = 3 }
	st.lives = 99
	got = collect(30 * 150, 0, function()
		local inp = Pilot.input(st, P)
		taps = { a = inp.a, b = inp.b }
		held = { left = inp.left, right = inp.right, a = inp.aHeld }
		crank = (crank + (inp.crank or 0)) % 360
	end)
	held = {}
	if not got.tally then print("  pilot ended at", st.phase, st.sortie, st.cop.x, st.cop.y, st.saved, st.lost, st.over) end
	ok((got.tally or 0) >= 1, "the pilot finishes sortie 1 through the real pd.update")
	ok((got.saved or 0) >= 8, "and brings castaways home (" .. (got.saved or 0) .. ")")
	ok(st.sortie >= 2, "the next sortie follows")
	ok((got.land or 0) >= 3, "landing on the lever")
end

-- ---------------------------------------------------------------- randomised soak
math.randomseed(7)
local keys = { "left", "right", "up", "down", "a" }
offscreen = 0
local errs = 0
for i = 1, 8000 do
	held = {}
	for _, k in ipairs(keys) do if math.random() < 0.3 then held[k] = true end end
	if math.random() < 0.08 then taps.a = true end
	if math.random() < 0.05 then taps.b = true end
	docked = math.random() < 0.05
	local okc, err = pcall(frames, 1, math.random(-30, 30))
	if not okc then errs = errs + 1; if errs < 3 then print(err) end end
	if st.over and st.overT > 2 and i % 200 == 0 then taps.a = true end
end
held, docked = {}, false
ok(errs == 0, "8000 frames of random input: no errors")
ok(offscreen == 0, "nothing drawn far off screen (" .. offscreen .. ")")

-- ---------------------------------------------------------------- game over saves the best
do
	stored = nil
	if st.over then taps.a = true frames(1) end
	st.phase = "play"
	st.lives = 1
	st.cop.grace, st.cop.hitT, st.cop.hp = 0, 0, 1
	st.score = 77777
	local got2 = collect(1, 0, function() Rescue.tick(st, {}, 0) end)
	-- the last plate: fly into a kite mine
	st.cop.landed = nil
	st.cop.x, st.cop.y, st.cop.ty = 300, 131, 131
	st.S.mines = { { x = 300, y0 = 120, y = 120, ph = 0, alive = true } }
	got2 = collect(120)
	ok(st.over and got2.over == 1, "the last copter ends the game")
	ok(stored and stored.best == 77777, "a new best is saved")
	texts = {}
	frames(1)
	ok(table.concat(texts, "|"):find("NEW BEST"), "and announced")
	frames(30)
	frames(20, 14)
	ok(not st.over and st.sortie == 1, "a turn of the crank plays again")
end

-- ---------------------------------------------------------------- the attract demo
do
	dofile("source/main.lua")
	ok(mode == "title" and save.best == 77777, "a reboot reads the best back")
	frames(30 * 9)
	ok(mode == "demo", "idle on the title: the attract demo plays")
	local cx = st.cop.x
	frames(30 * 10)
	ok(st.cop.x ~= cx, "the demo copter flies")
	taps.a = true
	frames(1)
	ok(mode == "play", "A in the demo starts a game, as its plate says")
	st.score = 88888
	playdate.gameWillTerminate()
	ok(stored.best == 88888, "quitting mid-run keeps the best")
end

print(("%d passed, %d failed"):format(passes, fails))
os.exit(fails == 0 and 0 or 1)
