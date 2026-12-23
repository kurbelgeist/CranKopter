-- main.lua: CranKopter. The only module that touches playdate. Boots to the
-- title (attract demo after a few idle seconds); crank or A starts. System
-- menu: "lever" (how the crank drives the collective: steady, quick, reverse
-- = presets A/B/C) and "music". Best score and settings live in the datastore.

import "CoreLibs/graphics"
import "sorties"
import "rescue"
import "pilot"
import "sprites"

local pd <const> = playdate
local gfx <const> = pd.graphics
local snd <const> = playdate.sound
local W <const>, B <const> = gfx.kColorWhite, gfx.kColorBlack
-- every rect goes through a cull: a primitive wholly off screen is skipped
local gfxFillRect <const> = gfx.fillRect
local offX = 0      -- the current draw offset (screen shake), so the cull sees the real screen
local function fillRect(x, y, w, h)
	if x + offX + w > 1 and x + offX < 399 and y + h > 1 and y < 239 then gfxFillRect(x, y, w, h) end
end
-- the same cull for every other primitive, by its bounding box
local function seen(x0, y0, x1, y1)
	return x1 + offX >= 0 and x0 + offX <= 400 and y1 >= 0 and y0 <= 240
end
local gfxTri, gfxLine, gfxPoly = gfx.fillTriangle, gfx.drawLine, gfx.fillPolygon
local gfxFC, gfxDC, gfxDR = gfx.fillCircleAtPoint, gfx.drawCircleAtPoint, gfx.drawRect
local gfxFE = gfx.fillEllipseInRect
local function fillTriangle(a, b, c, d, e, f)
	if seen(math.min(a, c, e), math.min(b, d, f), math.max(a, c, e), math.max(b, d, f)) then gfxTri(a, b, c, d, e, f) end
end
local function drawLine(a, b, c, d)
	if seen(math.min(a, c), math.min(b, d), math.max(a, c), math.max(b, d)) then gfxLine(a, b, c, d) end
end
local function fillPolygon(...)
	local t = { ... }
	local x0, y0, x1, y1 = t[1], t[2], t[1], t[2]
	for i = 3, #t - 1, 2 do
		if t[i] < x0 then x0 = t[i] elseif t[i] > x1 then x1 = t[i] end
		if t[i + 1] < y0 then y0 = t[i + 1] elseif t[i + 1] > y1 then y1 = t[i + 1] end
	end
	if seen(x0, y0, x1, y1) then gfxPoly(...) end
end
local function fillCircleAtPoint(x, y, r) if seen(x - r, y - r, x + r, y + r) then gfxFC(x, y, r) end end
local function drawCircleAtPoint(x, y, r) if seen(x - r, y - r, x + r, y + r) then gfxDC(x, y, r) end end
local function drawRect(x, y, w, h) if seen(x, y, x + w, y + h) then gfxDR(x, y, w, h) end end
local function fillEllipseInRect(x, y, w, h) if seen(x, y, x + w, y + h) then gfxFE(x, y, w, h) end end
local function blit(img, x, y, flip)
	local w, h = img:getSize()
	if seen(x, y, x + w, y + h) then img:draw(x, y, flip) end
end
local SEA <const>, GROUND <const>, PAD_Y <const> = Rescue.SEA, Rescue.GROUND, Rescue.PAD_Y
local HUD_H <const>, RADAR_Y <const> = 20, 228

-- ------------------------------------------------------------------ save

local LEVER <const> = { steady = "A", quick = "B", reverse = "C" }
local function loadSave()
	local d = pd.datastore.read() or {}
	local function num(v) return type(v) == "number" and v >= 0 and v < 1e9 and math.floor(v) or 0 end
	return {
		best = num(d.best), bestSortie = num(d.bestSortie), saved = num(d.saved),
		lever = LEVER[d.lever] and d.lever or "steady",
		music = d.music ~= false,
	}
end
save = loadSave()
local function writeSave() pd.datastore.write(save) end

local function seed() return pd.getSecondsSinceEpoch and (pd.getSecondsSinceEpoch() % 100000 + 7) or 7 end
st = Rescue.new(LEVER[save.lever], seed())
mode = "title"                       -- "title" | "demo" | "play"
local titleT, newBest = 0, false
local demoPilot = { skill = 0.9, seed = 5 }
local lastCrank = pd.getCrankPosition()
local lastMs = pd.getCurrentTimeMilliseconds()
local pops, puffs, rings, splashes = {}, {}, {}, {}
local shake = 0
local shownScore, seatPop, flashT = 0, {}, 0
local screenInverted = false
banner = nil                         -- { s, t }: a big moment, across the screen
local camX, camLead = 0, 60
local warnings = {}                  -- edge arrows for incoming autogyros
local clock = 0

pd.display.setRefreshRate(30)

-- ------------------------------------------------------------------ art

local copterImg = gfx.imagetable.new("images/copter")
local personImg = gfx.imagetable.new("images/person")
local boatImg = gfx.imagetable.new("images/boat")
local gyroImg = gfx.imagetable.new("images/gyro")
local zepImg = gfx.imagetable.new("images/zep")
local mineImg = gfx.imagetable.new("images/mine")
local gunImg = gfx.imagetable.new("images/gun")
local stockImg = gfx.imagetable.new("images/stockade")
local palmImg = gfx.imagetable.new("images/palm")
local titleImg = gfx.image.new("images/title")

local DITHER <const> = {
	half = { 0xAA, 0x55, 0xAA, 0x55, 0xAA, 0x55, 0xAA, 0x55 },
	quarter = { 0x88, 0x22, 0x88, 0x22, 0x88, 0x22, 0x88, 0x22 },
	sparse = { 0x80, 0x00, 0x08, 0x00, 0x80, 0x00, 0x08, 0x00 },
	beam = { 0x80, 0x00, 0x00, 0x00, 0x08, 0x00, 0x00, 0x00 },
	sand = { 0xEE, 0xBB, 0xEE, 0xBB, 0xEE, 0xBB, 0xEE, 0xBB },
	rock = { 0x88, 0x00, 0x22, 0x00, 0x88, 0x00, 0x22, 0x00 },
}
-- see-through versions: the mask equals the pattern, so only the white dots
-- draw and whatever is under a beam, a shadow or a cloud stays visible
local function seeThrough(p) local t = {} for i = 1, 8 do t[i], t[i + 8] = p[i], p[i] end return t end
DITHER.beamT, DITHER.halfT, DITHER.sparseT, DITHER.quarterT =
	seeThrough(DITHER.beam), seeThrough(DITHER.half), seeThrough(DITHER.sparse), seeThrough(DITHER.quarter)

local function sx(x) return math.floor(x - camX) end

-- ------------------------------------------------------------------ sound

local function voice(wave, a, d, r, v)
	local s = snd.synth.new(wave)
	s:setADSR(a, d, 0, r)
	s:setVolume(v)
	return s
end
local gun = voice(snd.kWaveSquare, 0, 0.04, 0.02, 0.18)
local drop = voice(snd.kWaveSine, 0, 0.3, 0.05, 0.4)
local boomN = voice(snd.kWaveNoise, 0, 0.35, 0.2, 0.6)
local thud = voice(snd.kWaveTriangle, 0, 0.22, 0.1, 0.85)
local pop = voice(snd.kWaveTriangle, 0, 0.12, 0.08, 0.55)
local ding = voice(snd.kWaveTriangle, 0, 0.18, 0.12, 0.6)
local tick = voice(snd.kWaveSine, 0, 0.025, 0.015, 0.3)
local splashN = voice(snd.kWaveNoise, 0.02, 0.4, 0.3, 0.4)
local beep = voice(snd.kWaveSquare, 0, 0.06, 0.03, 0.16)
local thump = voice(snd.kWaveNoise, 0, 0.05, 0.03, 0.16)
local whine = voice(snd.kWaveSawtooth or snd.kWaveSquare, 0.02, 0.2, 0.08, 0.1)

local function seq(s, notes, gap, len, vel)
	local now = snd.getCurrentTime()
	for i, n in ipairs(notes) do s:playMIDINote(n, vel or 0.8, len or gap, now + (i - 1) * gap) end
end

-- everything is in D minor: D E F G A Bb C
local function handle(evs)
	for _, e in ipairs(evs) do
		local k = e.kind
		if k == "shoot" then
			gun:playMIDINote(81, 0.5, 0.03)
		elseif k == "bomb" then
			seq(drop, { 74, 69, 62 }, 0.09, 0.1, 0.5)
		elseif k == "boom" then
			boomN:playMIDINote(e.big and 38 or 45, 1, e.big and 0.35 or 0.2)
			seq(thud, e.big and { 50, 45, 38 } or { 50, 43 }, 0.07, 0.1)
			puffs[#puffs + 1] = { x = e.x, y = e.y, t = 0, big = e.big }
			shake = math.max(shake, e.big and 5 or 3)
		elseif k == "splash" then
			splashN:playMIDINote(50, e.big and 1 or 0.7, 0.3)
			splashes[#splashes + 1] = { x = e.x, t = 0, big = e.big }
			shake = math.max(shake, e.big and 4 or 1)
		elseif k == "plink" then
			splashes[#splashes + 1] = { x = e.x, t = 0.25, small = true }
		elseif k == "open" then
			seq(pop, { 62, 65, 69 }, 0.06, 0.08)
			shake = math.max(shake, 3)
		elseif k == "points" then
			pops[#pops + 1] = { x = e.x, y = e.y, t = 0, s = tostring(e.pts) }
		elseif k == "board" then
			seatPop[e.seats] = 0.25
			ding:playMIDINote(62 + ({ 0, 2, 3, 5, 7, 9, 10, 12 })[math.min(8, e.seats)], 0.5, 0.08)
		elseif k == "full" then
			seq(ding, { 74, 77, 81 }, 0.07, 0.1)
			banner = { s = "FULL!  HEAD FOR THE LIGHT", t = 1.6 }
		elseif k == "unload" then
			tick:playMIDINote(69 + (8 - e.seats), 0.4, 0.03)
		elseif k == "saved" then
			ding:playMIDINote(86, 0.4, 0.06)
		elseif k == "lost" then
			seq(pop, { 57, 53, 50 }, 0.1, 0.1, 0.6)
			if e.why == "crush" then banner = { s = "MIND THE SKIDS!", t = 1.2 }
			elseif e.why == "blast" then banner = { s = "DON'T BOMB THEM!", t = 1.2 } end
			rings[#rings + 1] = { x = e.x, y = e.y - 8, t = 0, lost = true }
		elseif k == "lostAboard" then
			seq(thud, { 50, 46, 41, 38 }, 0.14, 0.14)
		elseif k == "land" then
			if e.soft then
				seq(ding, { 69, 74 }, 0.06, 0.08, 0.5)
				rings[#rings + 1] = { x = e.x, y = e.y, t = 0, soft = true }
			else
				thump:playMIDINote(40, 0.8, 0.05)
			end
			puffs[#puffs + 1] = { x = e.x, y = e.y, t = 0, dust = true }
		elseif k == "hard" then
			seq(thud, { 45, 38 }, 0.06, 0.1)
			banner = { s = "HARD LANDING", t = 0.9 }
			shake = 6
		elseif k == "roof" then
			thump:playMIDINote(45, 0.8, 0.05)
			shake = math.max(shake, 2)
		elseif k == "bump" then
			thump:playMIDINote(48, 0.6, 0.04)
		elseif k == "liftoff" then
			whine:playMIDINote(62, 0.3, 0.2)
		elseif k == "hit" then
			seq(thud, { 47, 42 }, 0.05, 0.08)
			boomN:playMIDINote(50, 0.7, 0.12)
			shake = 6
		elseif k == "crash" or k == "ditch" then
			boomN:playMIDINote(36, 1, 0.5)
			seq(thud, { 50, 46, 43, 38 }, 0.12, 0.14)
			shake = 8
			banner = { s = k == "ditch" and "DITCHED IN THE SEA" or "GOING DOWN!", t = 1.6 }
		elseif k == "skim" then
			splashN:playMIDINote(62, 0.35, 0.15)
		elseif k == "flak" then
			thump:playMIDINote(38, 0.5, 0.04)
		elseif k == "burst" then
			boomN:playMIDINote(57, 0.35, 0.08)
			rings[#rings + 1] = { x = e.x, y = e.y, t = 0, flak = true }
		elseif k == "slug" then
			gun:playMIDINote(69, 0.25, 0.02)
		elseif k == "gyro" then
			seq(whine, { 74, 77, 74, 77 }, 0.08, 0.07)
			warnings[#warnings + 1] = { side = e.side, t = 1.4 }
		elseif k == "zeppelin" then
			seq(beep, { 62, 62, 65, 62 }, 0.2, 0.15)
			banner = { s = "AIRSHIP OVER THE ISLES", t = 1.8 }
		elseif k == "zepHit" then
			thump:playMIDINote(55, 0.6, 0.03)
		elseif k == "zepDown" then
			flashT = 0.1
			boomN:playMIDINote(33, 1, 0.6)
			seq(ding, { 62, 69, 74, 77, 81, 86 }, 0.07, 0.1)
			shake = 9
			banner = { s = "THE AIRSHIP IS DOWN!", t = 1.8 }
		elseif k == "zdrop" then
			seq(whine, { 81, 76, 72, 69 }, 0.07, 0.07)
		elseif k == "repair" then
			tick:playMIDINote(74 + e.hp * 3, 0.4, 0.04)
		elseif k == "noBomb" then
			tick:playMIDINote(50, 0.3, 0.03)
		elseif k == "out" then
			tick:playMIDINote(81, 0.25, 0.02)
		elseif k == "tallyBeat" then
			tick:playMIDINote(72 + e.n * 3, 0.5, 0.05)
		elseif k == "tally" then
			if e.perfect then flashT = 0.07 end
			seq(ding, e.perfect and { 62, 66, 69, 74, 78, 81 } or { 62, 65, 69, 74 }, 0.08, 0.12)
		elseif k == "extra" then
			flashT = 0.07
			seq(ding, { 81, 86, 93 }, 0.08, 0.1)
			banner = { s = "EXTRA COPTER", t = 1.4 }
		elseif k == "over" then
			seq(thud, { 62, 57, 53, 50, 45, 38 }, 0.16, 0.2)
		elseif k == "go" or k == "sortie" then
			seq(beep, { 62, 69 }, 0.12, 0.1)
		elseif k == "respawn" then
			seq(beep, { 69, 74 }, 0.1, 0.08)
		end
	end
end

-- the rotor: a soft chop whose rate follows the collective
local chopT = 0
local function rotor(dt)
	local c = st.cop
	if mode ~= "play" or st.over or st.phase ~= "play" or c.dead then return end
	local rate = c.landed and 7 or (11 + math.max(0, -c.vy) / 22 + math.abs(c.vx) / 60)
	chopT = chopT + dt * rate
	if chopT >= 1 then
		chopT = chopT - 1
		local pitch = c.landed and 36 or math.floor(41 + math.max(-5, math.min(4, -c.vy / 30)))
		thump:playMIDINote(pitch, c.landed and 0.18 or 0.28, 0.025)
	end
end

-- ------------------------------------------------------------------ input

local menu = pd.getSystemMenu()
menu:addOptionsMenuItem("lever", { "steady", "quick", "reverse" }, save.lever, function(name)
	save.lever = name; Rescue.setPreset(st, LEVER[name]); writeSave()
end)
menu:addCheckmarkMenuItem("music", save.music, function(on) save.music = on; writeSave() end)

-- a run in progress that beats the best is kept if the game is left mid-run
-- (Home, sleep, the system menu): game over is not the only way out
local function keepBest()
	if mode == "play" and st.score > save.best then
		save.best, save.bestSortie, newBest = st.score, st.sortie, true
		writeSave()
	end
end
function pd.gameWillPause() keepBest() end
function pd.gameWillTerminate() keepBest() end
function pd.deviceWillSleep() keepBest() end

-- cranking inside the system menu must not move the copter on resume
function pd.gameWillResume()
	lastCrank = pd.getCrankPosition()
	lastMs = pd.getCurrentTimeMilliseconds()
end
pd.deviceDidUnlock = pd.gameWillResume   -- unlocking does not go through resume

local function readInput()
	local pos = pd.getCrankPosition()
	local d = pos - lastCrank
	if d > 180 then d = d - 360 elseif d < -180 then d = d + 360 end
	lastCrank = pos
	local docked = pd.isCrankDocked()
	return {
		crank = docked and 0 or d, docked = docked,
		left = pd.buttonIsPressed(pd.kButtonLeft), right = pd.buttonIsPressed(pd.kButtonRight),
		up = pd.buttonIsPressed(pd.kButtonUp), down = pd.buttonIsPressed(pd.kButtonDown),
		upP = pd.buttonJustPressed(pd.kButtonUp), downP = pd.buttonJustPressed(pd.kButtonDown),
		a = pd.buttonJustPressed(pd.kButtonA), aHeld = pd.buttonIsPressed(pd.kButtonA),
		b = pd.buttonJustPressed(pd.kButtonB),
	}
end

-- ------------------------------------------------------------------ text

local function whiteText(s, x, y)
	gfx.setImageDrawMode(gfx.kDrawModeFillWhite)
	gfx.drawText(s, x, y)
	gfx.setImageDrawMode(gfx.kDrawModeCopy)
end

-- a plate: black card, a double rule, the first line a white header band.
-- t = seconds since it appeared: it drops in from above and settles.
local function easeOutBack(k)
	local c1 = 1.5
	k = k - 1
	return 1 + (c1 + 1) * k * k * k + c1 * k * k
end
local function plate(lines, y, w0, t)
	local h, w = #lines * 20 + 14, w0 or 120
	for _, s in ipairs(lines) do w = math.max(w, gfx.getTextSize(s) + 36) end
	if t and t < 0.3 then y = math.floor(y - (1 - easeOutBack(t / 0.3)) * (y + h + 4)) end
	local x = 200 - w // 2
	gfx.setColor(B)
	fillRect(x - 3, y - 3, w + 6, h + 6)
	gfx.setColor(W)
	drawRect(x - 3, y - 3, w + 6, h + 6)
	gfx.setLineWidth(2)
	drawRect(x, y, w, h)
	gfx.setLineWidth(1)
	local head = #lines > 1
	if head then
		fillRect(x + 2, y + 2, w - 4, 20)
		gfx.drawText(lines[1], 200 - gfx.getTextSize(lines[1]) // 2, y + 4)
	end
	for i, s in ipairs(lines) do
		if not (head and i == 1) then
			whiteText(s, 200 - gfx.getTextSize(s) // 2, y + 6 + (i - 1) * 20 + (head and 2 or 0))
		end
	end
end

-- a little crank: a hub and a handle that turns, for the prompts
local function crankIcon(x, y, a)
	gfx.setColor(W)
	drawCircleAtPoint(x, y, 6)
	fillCircleAtPoint(x, y, 2)
	local hx, hy = x + math.floor(math.cos(a) * 6 + 0.5), y + math.floor(math.sin(a) * 6 + 0.5)
	gfx.setLineWidth(2)
	drawLine(x, y, hx, hy)
	gfx.setLineWidth(1)
	fillRect(hx - 2, hy - 2, 5, 5)
end

-- ------------------------------------------------------------------ the world

local STARS = {}
for i = 1, 46 do STARS[i] = { (i * 173) % 800, 26 + (i * 67) % 120, i % 5 == 0 and 2 or 1 } end

local function drawSky()
	gfx.setColor(W)
	for i, s in ipairs(STARS) do
		local x = math.floor((s[1] - camX * 0.15) % 800)
		if x < 400 and not (i % 7 == 0 and math.floor(clock * 2 + i) % 5 == 0) then
			fillRect(x, s[2], s[3], s[3])
		end
	end
	-- a crescent moon, far away
	local mx = math.floor(318 - camX * 0.05)
	if mx > -30 and mx < 430 then
		fillCircleAtPoint(mx, 50, 14)
		gfx.setColor(B)
		fillCircleAtPoint(mx - 7, 46, 13)
		gfx.setColor(W)
	end
end

-- far isles on the horizon and slow clouds: parallax depth
local FAR = { { 60, 40, 7 }, { 210, 70, 10 }, { 330, 30, 6 }, { 470, 90, 12 }, { 640, 50, 8 }, { 760, 34, 5 } }
local CLOUDS = { { 40, 84, 70 }, { 300, 62, 96 }, { 520, 108, 60 }, { 700, 74, 84 } }
local function drawFar()
	gfx.setPattern(DITHER.quarter)
	for _, f in ipairs(FAR) do
		local x = math.floor((f[1] - camX * 0.3) % 840) - 60
		if x < 396 and x + f[2] > 4 then
			fillPolygon(x, SEA, x + 10, SEA - f[3], x + f[2] - 10, SEA - f[3] - 2, x + f[2], SEA)
		end
	end
	gfx.setPattern(DITHER.sparseT)
	for _, c in ipairs(CLOUDS) do
		local x = math.floor((c[1] - camX * 0.08 - clock * 3) % 860) - 80
		if x < 396 and x + c[3] > 4 then
			fillEllipseInRect(x, c[2], c[3], 12)
			if x + c[3] // 4 < 396 and x + c[3] * 3 // 4 > 4 then
				fillEllipseInRect(x + c[3] // 4, c[2] - 6, c[3] // 2, 12)
			end
		end
	end
	gfx.setColor(W)
end

-- the lighthouse beam sweeps the sky: a pale wedge when it faces us
local function drawBeam()
	local lx, ly = sx(30), 70
	if lx < -500 or lx > 420 then return end
	local a = (clock * 0.7) % (2 * math.pi)
	local c = math.cos(a)
	if c <= 0.15 then return end
	local len = 520 * c
	local spread = 0.09
	local x1, y1 = lx + math.cos(-0.08 + spread) * len, ly + math.sin(-0.08 + spread) * len * 0.35
	local x2, y2 = lx + math.cos(-0.08 - spread) * len, ly + math.sin(-0.08 - spread) * len * 0.35 - 18
	gfx.setPattern(DITHER.beamT)
	fillTriangle(lx, ly, x1, y1, x2, y2)
	gfx.setColor(W)
end

local function drawHome()
	local x0 = sx(0)
	if x0 > 400 or sx(Rescue.PAD_X1) < -10 then return end
	if x0 + 70 > 0 then
	-- the rock the lighthouse stands on
	gfx.setPattern(DITHER.rock)
	fillRect(x0, PAD_Y + 4, sx(Rescue.PAD_X0) - x0, RADAR_Y - PAD_Y - 4)
	gfx.setColor(W)
	fillRect(x0, PAD_Y, sx(Rescue.PAD_X0) - x0, 4)
	-- the tower: white with two black bands, the lamp room on top
	local bx, tx, top, base = x0 + 16, x0 + 21, 72, PAD_Y
	if bx + 46 > 0 then
	fillPolygon(bx, base, bx + 30, base, tx + 20, top, tx, top)
	gfx.setColor(B)
	for _, y in ipairs({ 100, 140 }) do
		local k = (y - top) / (base - top)
		local l = math.floor(tx + (bx - tx) * k)
		local r = math.floor(tx + 20 + (bx + 30 - tx - 20) * k)
		fillRect(l, y, r - l, 16)
	end
	-- the door the castaways walk into
	fillRect(sx(Rescue.DOOR_X) - 5, base - 16, 10, 16)
	gfx.setColor(W)
	fillRect(tx - 4, top - 4, 28, 4)                 -- gallery
	drawRect(tx + 1, top - 18, 18, 14)               -- the lamp room
	fillRect(tx + 5, top - 15, 10, 8)
	fillTriangle(tx - 1, top - 18, tx + 21, top - 18, tx + 10, top - 28)
	end
	end
	-- the pad: a deck on legs with lights at its ends
	local p0, p1 = sx(Rescue.PAD_X0), sx(Rescue.PAD_X1)
	if p1 < 0 then return end
	fillRect(p0, PAD_Y, p1 - p0, 4)
	gfx.setPattern(DITHER.half)
	fillRect(p0 + 8, PAD_Y + 4, 4, SEA - PAD_Y - 4)
	fillRect(p1 - 12, PAD_Y + 4, 4, SEA - PAD_Y - 4)
	fillRect(math.floor((p0 + p1) / 2) - 2, PAD_Y + 4, 4, SEA - PAD_Y - 4)
	gfx.setColor(W)
	if math.floor(clock * 3) % 2 == 0 then
		fillRect(p0, PAD_Y - 4, 3, 3)
		fillRect(p1 - 3, PAD_Y - 4, 3, 3)
	end
	-- an H painted on the deck's lip
	local hx = math.floor((p0 + p1) / 2)
	gfx.setColor(B)
	fillRect(hx - 5, PAD_Y + 1, 2, 2)
	fillRect(hx + 3, PAD_Y + 1, 2, 2)
	gfx.setColor(W)
end

-- how many castaways still wait on an island (inside the stockade or out on the sand)
local function waitingOn(isl)
	local n = isl.inside
	for _, p in ipairs(st.people) do if p.isl == isl and p.state ~= "home" then n = n + 1 end end
	return n
end

local function onScreen(x0, x1) return x1 > 2 and x0 < 398 end

local function drawIsland(isl, i)
	local x0, x1 = sx(isl.x0), sx(isl.x1)
	if x1 + 30 < 0 or x0 - 30 > 400 then return end
	local G = isl.gy
	-- the mass: sloping shores down into the sea under a bright sand line; a
	-- dim fill, so the castaways (white, black-rimmed) stand out on it. A high
	-- island is a rock with a cap of sand.
	if onScreen(x0 - 10, x1 + 10) then
		gfx.setPattern(isl.high and DITHER.rock or DITHER.quarter)
		fillPolygon(x0 - 10, SEA, x0 + 6, G, x1 - 6, G, x1 + 10, SEA)
		if isl.high then
			gfx.setPattern(DITHER.quarter)
			fillRect(x0 + 6, G, x1 - x0 - 12, 7)
			gfx.setColor(W)
			for k = 0, 3 do
				local cx = x0 + 18 + k * (x1 - x0 - 36) // 3
				if onScreen(cx - 6, cx) then drawLine(cx, G + 10, cx - 5, SEA - 3) end
			end
		end
		gfx.setColor(W)
		gfx.setLineWidth(2)
		if onScreen(x0 - 10, x0 + 6) then drawLine(x0 - 10, SEA, x0 + 6, G) end
		if onScreen(x0 + 6, x1 - 6) then drawLine(math.max(-4, x0 + 6), G, math.min(404, x1 - 6), G) end
		if onScreen(x1 - 6, x1 + 10) then drawLine(x1 - 6, G, x1 + 10, SEA) end
		gfx.setLineWidth(1)
		-- under the water: a dim shelf
		gfx.setPattern(DITHER.rock)
		fillRect(x0 - 10, SEA + 2, x1 - x0 + 20, RADAR_Y - SEA - 2)
		gfx.setColor(W)
	end
	-- the palms lean out over the shore, clear of the landing sand
	local pw, ph = Sprites.palm.w, Sprites.palm.h
	if onScreen(x0 - 18, x0 - 18 + pw) then blit(palmImg:getImage(1), x0 - 18, G - ph + 6) end
	if onScreen(x1 - pw + 18, x1 + 18) then blit(palmImg:getImage(2), x1 - pw + 18, G - ph + 6) end
	-- the stockade, and the people inside it: heads over the stakes, arms waving
	local sw, sh = Sprites.stockade.w, Sprites.stockade.h
	local cx = sx(isl.x)
	if onScreen(cx - sw // 2, cx + sw // 2) then
		if not isl.open and isl.inside > 0 then
			local n = math.min(isl.inside, 4)
			local slots = { -6, 6, -16, 16 }       -- clear of the flagpole in the middle
			for k = 1, n do
				local hx = cx + slots[k]
				local bob = math.floor(math.sin(clock * 6 + k * 1.3) * 1.5 + 0.5)
				local hy = G - 38 + bob - (k % 2) * 2
				gfx.setColor(B)
				fillCircleAtPoint(hx, hy, 6)
				fillRect(hx - 3, hy + 3, 7, 8)
				gfx.setColor(W)
				fillCircleAtPoint(hx, hy, 5)
				fillRect(hx - 1, hy + 4, 3, 6)                -- the neck and shoulders
				gfx.setLineWidth(3)
				local s = (math.floor(clock * 4 + k) % 2 == 0) and 1 or -1
				drawLine(hx + s * 3, hy + 7, hx + s * 8, hy - 4)  -- a waving arm
				gfx.setLineWidth(1)
			end
		end
		blit(stockImg:getImage(isl.open and 2 or 1), cx - sw // 2, G - sh + 1)
	end
	if isl.gun and isl.gun.alive and onScreen(sx(isl.gun.x) - 13, sx(isl.gun.x) + 13) then
		blit(gunImg:getImage(1), sx(isl.gun.x) - Sprites.gun.w // 2, G - Sprites.gun.h + 2)
	end
end

-- a tag over every island where people still wait: a bobbing pointer with
-- their number, so you can see who needs you from across the sea
local function edgeTag(n, right)
	-- a pointer pinned to the screen edge: an arrow and the count
	local label = tostring(n)
	local w = gfx.getTextSize(label) + 22
	local x = right and 400 - w - 10 or 10
	local y = 30 + math.floor(math.sin(clock * 4) * 2 + 0.5)
	gfx.setColor(W)
	fillRect(x, y, w, 18)
	if right then fillTriangle(x + w, y, x + w, y + 18, x + w + 9, y + 9)
	else fillTriangle(x, y, x, y + 18, x - 9, y + 9) end
	gfx.setColor(B)
	local gx = x + 4
	fillRect(gx + 1, y + 4, 3, 3)
	fillRect(gx, y + 8, 5, 6)
	gfx.drawText(label, gx + 9, y + 1)
	gfx.setColor(W)
end

local function drawTags()
	if st.phase ~= "play" and mode == "play" then return end
	local c = st.cop
	local best, bestD
	for i, isl in ipairs(st.S.islands) do
		local n = waitingOn(isl)
		local cx = sx(isl.x)
		if n > 0 and (cx <= 10 or cx >= 390) and c.seats < Rescue.SEATS then
			local d = math.abs(isl.x - c.x)
			if not bestD or d < bestD then best, bestD = isl, d end
		end
		local here = c.landed and c.landI == i
		if n > 0 and cx > 10 and cx < 390 and not here then
			local y = isl.gy - 78 + math.floor(math.sin(clock * 3 + isl.x) * 2 + 0.5)
			local label = tostring(n)
			local w = gfx.getTextSize(label) + 16
			gfx.setColor(W)
			fillRect(cx - w // 2, y, w, 18)
			fillTriangle(cx - 5, y + 17, cx + 5, y + 17, cx, y + 23)
			gfx.setColor(B)
			-- a person glyph and the count, black on the white tag
			fillRect(cx - w // 2 + 4, y + 4, 3, 3)
			fillRect(cx - w // 2 + 3, y + 8, 5, 6)
			gfx.drawText(label, cx - w // 2 + 11, y + 1)
			gfx.setColor(W)
		end
	end
	-- nobody in view: point at the nearest island where people wait
	local anyInView = false
	for _, isl in ipairs(st.S.islands) do
		local cx = sx(isl.x)
		if waitingOn(isl) > 0 and cx > 10 and cx < 390 then anyInView = true end
	end
	if best and not anyInView then edgeTag(waitingOn(best), best.x > c.x) end
end

local function drawSea()
	-- the surface: a bright broken line that rolls; and dim rows of swell below
	gfx.setColor(W)
	local off = math.floor(clock * 14 + camX) % 24
	for x = -off, 400, 24 do
		local y = SEA + math.floor(math.sin((x + camX) * 0.05 + clock * 2) * 1.5)
		fillRect(x, y, 14, 2)
	end
	for r = 1, 3 do
		local yy = SEA + r * 5
		local o = math.floor(clock * (8 - r * 2) + camX * (1 - r * 0.15)) % 32
		for x = -o + r * 7, 400, 32 do fillRect(x, yy, 8 - r * 2, 1) end
	end
end

-- ------------------------------------------------------------------ actors

local function drawPeople()
	local pw, ph = Sprites.person.w, Sprites.person.h
	for _, p in ipairs(st.people) do
		local x = sx(p.x)
		if x > -20 and x < 420 then
			local y = (p.state == "home" and PAD_Y or p.isl.gy) - ph + 1
			local fr = 1
			if p.state == "home" or (p.step and p.step > 0 and p.lastX ~= p.x) then
				fr = 2 + math.floor((p.step or 0) * 8) % 2
			end
			if p.wave == 1 and (p.lastX == p.x) then fr = 4 + math.floor(clock * 5 + p.x) % 2 end
			p.lastX = p.x
			blit(personImg:getImage(fr), x - pw // 2, y, (p.face or 1) < 0 and gfx.kImageFlippedX or gfx.kImageUnflipped)
		end
	end
end

local function drawBoats()
	local bw, bh = Sprites.boat.w, Sprites.boat.h
	for _, b in ipairs(st.boats) do
		if b.alive then
			local x = sx(b.x)
			if x > -40 and x < 440 then
				local bob = math.floor(math.sin(clock * 3 + b.k) * 1.5)
				blit(boatImg:getImage(1), x - bw // 2, SEA - bh + 6 + bob, b.dir < 0 and gfx.kImageFlippedX or gfx.kImageUnflipped)
				-- a wake behind it
				gfx.setColor(W)
				for k = 1, 3 do fillRect(x - b.dir * (bw // 2 + k * 7), SEA + 1, 4, 1) end
			end
		end
	end
end

local function drawMines()
	local mw = Sprites.mine.w
	for _, m in ipairs(st.S.mines) do
		if m.alive then
			local x = sx(m.x)
			if x > -20 and x < 420 then
				-- the tether to a buoy
				gfx.setColor(W)
				for y = math.floor(m.y) + 8, SEA - 4, 5 do fillRect(x + math.floor(math.sin(y * 0.1 + clock) * 2), y, 1, 3) end
				fillRect(x - 3, SEA - 3, 7, 3)
				blit(mineImg:getImage(1), x - mw // 2, math.floor(m.y) - mw // 2)
			end
		end
	end
end

local function drawZep()
	local z = st.zep
	if not z then return end
	local zw, zh = Sprites.zep.w, Sprites.zep.h
	local x, y = sx(z.x), math.floor(z.y)
	if x < -zw or x > 400 + zw then
		return
	end
	local flip = z.dir > 0 and gfx.kImageFlippedX or gfx.kImageUnflipped
	blit(zepImg:getImage(1), x - zw // 2, y - zh // 2, flip)
	if z.flash and z.flash > 0 then
		gfx.setPattern(DITHER.halfT)
		fillEllipseInRect(x - zw // 2 + 8, y - zh // 2 + 6, zw - 26, zh - 18)
		gfx.setColor(W)
	end
	if not z.alive then
		-- burning: flicker flames off its back
		for k = 0, 4 do
			local fx = x + (k - 2) * 12 + math.random(-3, 3)
			fillTriangle(fx - 4, y - 10, fx + 4, y - 10, fx, y - 22 - math.random(0, 8))
		end
	end
end

local function drawGyros()
	local gw, gh = Sprites.gyro.w, Sprites.gyro.h
	for _, g in ipairs(st.gyros) do
		local x, y = sx(g.x), math.floor(g.y)
		if x > -30 and x < 430 then
			blit(gyroImg:getImage(1 + math.floor(clock * 20) % 2), x - gw // 2, y - gh // 2, g.vx < 0 and gfx.kImageFlippedX or gfx.kImageUnflipped)
			-- the free-spinning rotor above it
			gfx.setColor(W)
			local w = math.floor(14 + math.abs(math.sin(clock * 25)) * 8)
			fillRect(x - w, y - gh // 2, w * 2, 2)
		end
	end
end

-- the skids' shadow on whatever is below: it grows as the ground comes up,
-- and when the copter sinks too fast to land it breaks into blinking dashes
local sinkWarned = false
local function drawShadow()
	local c = st.cop
	if c.dead or c.landed or st.phase ~= "play" then sinkWarned = false return end
	local kind, gy = Rescue.ground(st, c.x)
	local h = gy - c.y
	if h > 140 or h < 0 then sinkWarned = false return end
	local x = sx(c.x)
	local w = math.floor(34 - h * 0.18)
	local danger = c.vy > Rescue.HARD and h < 80 and kind ~= "sea"
	local soft = c.vy <= Rescue.FEATHER and h < 50 and kind ~= "sea"
	gfx.setColor(W)
	if danger then
		if math.floor(clock * 12) % 2 == 0 then
			for k = -w, w - 4, 8 do fillRect(x + k, math.floor(gy) - 2, 4, 2) end
		end
		if not sinkWarned then sinkWarned = true beep:playMIDINote(93, 0.5, 0.05) end
	else
		sinkWarned = false
		gfx.setPattern(DITHER.halfT)
		fillRect(x - w, math.floor(gy) - 2, w * 2, 2)
		gfx.setColor(W)
		if soft then
			-- the feather band: two little brackets either side
			fillRect(x - w - 4, math.floor(gy) - 5, 2, 5)
			fillRect(x + w + 2, math.floor(gy) - 5, 2, 5)
		end
	end
end

local function drawSearchlight()
	local c = st.cop
	if c.dead or c.landed or st.phase ~= "play" then return end
	local kind, gy = Rescue.ground(st, c.x + c.face * 26)
	local lx, ly = sx(c.x + c.face * 18), math.floor(c.y) - 6
	local h = gy - ly
	if h < 18 then return end
	local mid = lx + c.face * math.floor(h * 0.35)
	local spread = math.floor(10 + h * 0.18)
	gfx.setPattern(DITHER.sparseT)
	fillTriangle(lx, ly, mid - spread, gy, mid + spread, gy)
	gfx.setColor(W)
	-- the pool of light where it lands
	fillRect(mid - spread + 4, gy - 1, spread * 2 - 8, 1)
end

local function drawCopter()
	local c = st.cop
	if mode == "play" and st.phase == "play" and c.grace > 0 and not c.dead and math.floor(c.grace * 10) % 2 == 0 then return end
	local cw, ch = Sprites.copter.w, Sprites.copter.h
	local fr
	if c.turnT > 0 then fr = 6
	else
		local t = c.tilt * c.face
		fr = 3 + math.max(-2, math.min(2, math.floor(t * 2.6 + 0.5)))
	end
	local x, y = sx(c.x), math.floor(c.y)
	local flip = c.face < 0 and gfx.kImageFlippedX or gfx.kImageUnflipped
	-- the sprite's skids sit 2 px above its bottom; the mast at its x 32 (facing right)
	local ox = fr == 6 and cw // 2 or (c.face > 0 and 34 or cw - 34)
	if c.dead then
		-- tumbling: alternate the frames and shake
		fr = (math.floor(c.spin) % 2 == 0) and 1 or 5
		x = x + math.random(-1, 1)
	end
	if c.hitT > 0 and math.floor(c.hitT * 20) % 2 == 0 then
		gfx.setImageDrawMode(gfx.kDrawModeInverted)
	end
	blit(copterImg:getImage(fr), x - ox, y - ch + 2, flip)
	gfx.setImageDrawMode(gfx.kDrawModeCopy)
	-- the main rotor: a blade blur that flickers its length
	gfx.setColor(W)
	local mastX = x + (fr == 6 and 0 or (c.face > 0 and (32 - 34) or (34 - 32)))
	local top = y - ch + 4
	if not c.dead then
		local spin = c.landed and 0.6 or 1
		local w = math.floor(10 + math.abs(math.sin(clock * 30 * spin)) * 18)
		fillRect(mastX - w, top - 1, w * 2, 2)
		if math.floor(clock * 30) % 2 == 0 then fillRect(mastX - 26, top - 1, 52, 1) end
	else
		local a = c.spin * 2
		drawLine(mastX - math.floor(math.cos(a) * 20), top - math.floor(math.sin(a) * 5), mastX + math.floor(math.cos(a) * 20), top + math.floor(math.sin(a) * 5))
	end
	-- smoke when the copter is down to its last hit
	if c.hp == 1 and not c.landed and not c.dead and math.floor(clock * 10) % 3 == 0 then
		puffs[#puffs + 1] = { x = c.x - c.face * 20, y = c.y - 16, t = 0.2, smoke = true }
	end
	-- skimming the waves: the downwash throws spray out both sides
	if not c.dead and not c.landed and c.y > SEA - 16 then
		local kind = Rescue.ground(st, c.x)
		if kind == "sea" then
			for k = 1, 4 do
				local d = 18 + ((clock * 60 + k * 9) % 22)
				local h = math.floor(3 + (k % 3) * 2)
				fillRect(x - math.floor(d), SEA - h, 2, h)
				fillRect(x + math.floor(d), SEA - h, 2, h)
			end
		end
	end
end

local function drawShots()
	gfx.setColor(W)
	for _, b in ipairs(st.bullets) do fillRect(sx(b.x) - 4, math.floor(b.y) - 1, 8, 2) end
	for _, b in ipairs(st.bombs) do
		local x, y = sx(b.x), math.floor(b.y)
		fillCircleAtPoint(x, y, 3)
		fillRect(x - 1, y - 7, 2, 4)
	end
	for _, s in ipairs(st.shells) do
		local x, y = sx(s.x), math.floor(s.y)
		fillRect(x - 2, y - 2, 4, 4)
		-- a short trail back along its flight
		drawLine(x, y, x - math.floor(s.vx * 0.05), y - math.floor(s.vy * 0.05))
	end
	for _, b in ipairs(st.bursts) do
		local r = math.floor(6 + 40 * math.min(b.t, 0.25))
		local x, y = sx(b.x), math.floor(b.y)
		if b.t < 0.12 then fillCircleAtPoint(x, y, r) else
			gfx.setLineWidth(2)
			drawCircleAtPoint(x, y, r)
			gfx.setLineWidth(1)
		end
	end
	for _, s in ipairs(st.slugs) do fillRect(sx(s.x) - 1, math.floor(s.y) - 1, 3, 3) end
	for _, b in ipairs(st.zbombs) do
		local x, y = sx(b.x), math.floor(b.y)
		fillEllipseInRect(x - 3, y - 5, 7, 10)
	end
end

local function drawFx(dt)
	gfx.setColor(W)
	for i = #puffs, 1, -1 do
		local p = puffs[i]
		p.t = p.t + dt
		local x, y = sx(p.x), math.floor(p.y)
		if x < -50 or x > 450 then
			-- off screen
		elseif p.dust then
			gfx.setPattern(DITHER.halfT)
			fillRect(x - 16 - math.floor(p.t * 50), y - 4, 32 + math.floor(p.t * 100), 4)
			gfx.setColor(W)
		elseif p.smoke then
			gfx.setPattern(DITHER.quarterT)
			fillCircleAtPoint(x, math.floor(y - p.t * 20), math.floor(3 + p.t * 10))
			gfx.setColor(W)
		else
			local r = math.floor((p.big and 18 or 10) * math.min(1, p.t * 6))
			if p.t < 0.15 then fillCircleAtPoint(x, y, r)
			else
				for k = 0, 7 do
					local a = k * 0.785 + p.x
					local d = r + p.t * 60
					local fx = math.floor(x + math.cos(a) * d)
					if fx > -20 and fx < 420 then fillRect(fx, math.floor(y + math.sin(a) * d * 0.7 - p.t * 20), 3, 3) end
				end
			end
		end
		if p.t > 0.6 then table.remove(puffs, i) end
	end
	for i = #splashes, 1, -1 do
		local s = splashes[i]
		s.t = s.t + dt
		local x = sx(s.x)
		local h = math.floor((s.big and 40 or (s.small and 8 or 26)) * math.sin(math.min(1, s.t / 0.5) * math.pi))
		if h > 0 then
			for k = -2, 2 do
				fillRect(x + k * 5 - 1, SEA - h + math.abs(k) * 5, 3, math.max(1, h - math.abs(k) * 5))
			end
		end
		if s.t > 0.5 then table.remove(splashes, i) end
	end
	for i = #rings, 1, -1 do
		local r = rings[i]
		r.t = r.t + dt
		local x, y = sx(r.x), math.floor(r.y)
		if r.soft then
			-- a soft landing: two widening skid marks of light
			local d = math.floor(14 + r.t * 70)
			fillRect(x - d - 6, y - 2, 6, 2)
			fillRect(x + d, y - 2, 6, 2)
		elseif r.lost then
			drawCircleAtPoint(x, math.floor(y - r.t * 30), math.floor(3 + r.t * 8))
		end
		if r.t > 0.5 then table.remove(rings, i) end
	end
	for i = #pops, 1, -1 do
		local p = pops[i]
		p.t = p.t + dt
		local w = gfx.getTextSize(p.s)
		local x = math.max(2, math.min(398 - w, sx(p.x) - w // 2))
		local y = math.floor(p.y) - math.floor(p.t * 30)
		if y > HUD_H + 2 and y < RADAR_Y - 16 then
			gfx.setColor(B)
			fillRect(x - 2, y - 1, w + 4, 18)
			whiteText(p.s, x, y)
			gfx.setColor(W)
		end
		if p.t > 0.8 then table.remove(pops, i) end
	end
end

-- incoming autogyros: an arrow at the edge they come from
local function drawWarnings(dt)
	gfx.setColor(W)
	for i = #warnings, 1, -1 do
		local w = warnings[i]
		w.t = w.t - dt
		if math.floor(w.t * 8) % 2 == 0 then
			local y = math.floor(st.cop.y) - 14
			if w.side > 0 then
				fillTriangle(398, y, 386, y - 8, 386, y + 8)
				fillRect(378, y - 2, 8, 4)
			else
				fillTriangle(2, y, 14, y - 8, 14, y + 8)
				fillRect(14, y - 2, 8, 4)
			end
		end
		if w.t <= 0 then table.remove(warnings, i) end
	end
end

-- ------------------------------------------------------------------ HUD

local function personIcon(x, y, solid)
	if solid then
		fillRect(x - 1, y, 3, 3)
		fillRect(x - 2, y + 4, 5, 4)
		fillRect(x - 2, y + 8, 2, 4)
		fillRect(x + 1, y + 8, 2, 4)
	else
		drawRect(x - 2, y + 2, 5, 10)    -- an empty seat
	end
end

local function drawHud()
	gfx.setColor(B)
	fillRect(0, 0, 400, HUD_H)
	gfx.setColor(W)
	fillRect(0, HUD_H - 1, 400, 1)
	whiteText(tostring(math.floor(shownScore)), 6, 1)
	-- spare copters: a tiny bubble each
	for i = 1, math.min(st.lives - 1, 4) do
		local x = 80 + (i - 1) * 22
		fillCircleAtPoint(x, 10, 5)
		fillRect(x - 11, 9, 7, 2)
		fillRect(x - 6, 3, 12, 1)
		fillRect(x - 5, 16, 11, 1)
	end
	-- the cabin: eight seats
	local c = st.cop
	local full = c.seats >= Rescue.SEATS
	for i = 1, Rescue.SEATS do
		local x = 160 + (i - 1) * 9
		local lift = (seatPop[i] or 0) > 0 and 2 or 0
		if not (full and math.floor(clock * 4) % 2 == 0) then personIcon(x, 3 - lift, i <= c.seats) end
	end
	-- the airframe: three plates, flashing when on the last
	-- a little cross, then the plates
	fillRect(244, 9, 7, 3)
	fillRect(246, 7, 3, 7)
	for i = 1, Rescue.HP do
		local x = 256 + (i - 1) * 9
		if i <= c.hp then
			if not (c.hp == 1 and math.floor(clock * 4) % 2 == 0) then fillRect(x, 6, 7, 9) end
		else
			drawRect(x, 6, 7, 9)
		end
	end
	-- saved, of the sortie
	local s = st.saved .. "/" .. st.S.total
	whiteText(s, 394 - gfx.getTextSize(s), 1)
	-- a tiny lighthouse: these are the ones home
	local lx = 394 - gfx.getTextSize(s) - 12
	fillTriangle(lx - 1, 3, lx + 5, 3, lx + 2, 0)
	fillRect(lx, 4, 5, 2)
	fillRect(lx - 1, 7, 7, 3)
	fillRect(lx - 2, 12, 9, 4)
end

-- the radar strip: the whole sortie at a glance
local function drawRadar()
	local S = st.S
	gfx.setColor(B)
	fillRect(0, RADAR_Y, 400, 240 - RADAR_Y)
	gfx.setColor(W)
	fillRect(0, RADAR_Y, 400, 1)
	local k = 392 / S.width
	local function rx(x) return 4 + math.floor(x * k) end
	-- the view
	drawRect(rx(camX), RADAR_Y + 2, math.floor(400 * k), 9)
	-- home
	fillRect(rx(20), RADAR_Y + 3, 2, 7)
	fillRect(rx(Rescue.PAD_X0), RADAR_Y + 8, math.max(2, rx(Rescue.PAD_X1) - rx(Rescue.PAD_X0)), 2)
	for _, isl in ipairs(S.islands) do
		fillRect(rx(isl.x0), RADAR_Y + 8, math.max(2, rx(isl.x1) - rx(isl.x0)), 2)
		local n = isl.inside
		for _, p in ipairs(st.people) do if p.isl == isl and p.state ~= "home" then n = n + 1 end end
		if n > 0 then
			local px = rx(isl.x)
			fillRect(px - 1, RADAR_Y + 2, 2, 2)      -- a tiny person
			fillRect(px - 2, RADAR_Y + 4, 4, 3)
		end
	end
	for _, b in ipairs(st.boats) do if b.alive then fillRect(rx(b.x) - 1, RADAR_Y + 10, 3, 1) end end
	for _, g in ipairs(st.gyros) do fillRect(rx(g.x), RADAR_Y + 3 + math.floor((g.y - 50) / 30), 1, 1) end
	if st.zep and st.zep.alive then fillRect(rx(st.zep.x) - 2, RADAR_Y + 3, 5, 2) end
	local cx = rx(st.cop.x)
	local cy = RADAR_Y + 2 + math.floor(math.max(0, math.min(1, (st.cop.y - 50) / 160)) * 6)
	fillRect(cx - 3, cy, 7, 2)
	fillRect(cx, cy - 1, 1, 1)
end

-- ------------------------------------------------------------------ plates

local function drawCard()
	local head = "SORTIE " .. st.sortie .. ": " .. string.upper(st.S.name)
	local nIsl = #st.S.islands
	local t = st.phaseT
	if st.sortie == 1 then
		plate({ head, "crank = your lever: climb, sink",
			"d-pad flies    A gun    B bomb",
			"bomb a stockade open, then land",
			"softly beside it (never on anyone)",
			"and fly them home to the light" }, 30, nil, t)
		if t >= 0.3 then crankIcon(200 - gfx.getTextSize("crank = your lever: climb, sink") // 2 - 12, 68, clock * 4) end
	else
		local news = ({
			[2] = "new: autogyros and kite mines",
			[3] = "new: shore guns and rocky islands",
			[4] = "two gunboats, four islands",
			[5] = "new: an airship drops bombs",
			[6] = "three gunboats now",
			[7] = "five islands, faster gyros",
			[8] = "the storm crown: six islands",
		})[st.sortie] or "the hard isles again, faster"
		plate({ head, st.S.total .. " castaways on " .. nIsl .. " islands", news }, 64, nil, t)
	end
	if t > (st.sortie == 1 and 2.0 or 1.2) and math.floor(clock * 2) % 2 == 0 then
		gfx.setColor(B)
		fillRect(128, 196, 144, 22)
		crankIcon(142, 207, clock * 4)
		whiteText("crank or A", 156, 198)
	end
end

local function drawTally()
	local T = st.tally
	if not T then return end
	local lines = { "SORTIE " .. st.sortie .. " DONE" }
	if T.beat >= 1 then lines[#lines + 1] = "saved  " .. T.saved .. " of " .. T.total end
	if T.beat >= 2 then lines[#lines + 1] = T.lost > 0 and ("lost  " .. T.lost) or "nobody lost:  +1000" end
	if T.beat >= 3 then lines[#lines + 1] = "soft landings  " .. T.feathers end
	if T.beat >= 4 then lines[#lines + 1] = "shot down  " .. T.kills end
	if T.beat >= 5 then lines[#lines + 1] = "score  " .. st.score end
	plate(lines, 40, 250, st.phaseT)
	if T.beat >= 2 and T.perfect then
		-- the stamp slams down a beat after its line, tilted by nothing but its weight
		local k = math.min(1, math.max(0, (st.phaseT - 1.1) / 0.18))
		local grow = math.floor((1 - k) * 14)
		gfx.setColor(B)
		fillRect(276 - grow, 160 - grow, 112 + grow * 2, 34 + grow * 2)
		gfx.setColor(W)
		gfx.setLineWidth(3)
		drawRect(278 - grow, 162 - grow, 108 + grow * 2, 30 + grow * 2)
		gfx.setLineWidth(1)
		whiteText("ALL HOME", 332 - gfx.getTextSize("ALL HOME") // 2, 168)
	end
	if st.phaseT > 3.2 and math.floor(clock * 2) % 2 == 0 then
		gfx.setColor(B)
		fillRect(128, 206, 144, 22)
		crankIcon(142, 217, clock * 4)
		whiteText("crank or A", 156, 208)
	end
end

-- ------------------------------------------------------------------ music

-- D minor, a shanty at 96 BPM: a rolling bass under a sea-tune lead; the title
-- gets a sparse version, and a full cabin turns the tune for home.
local STEP <const> = 60 / 96 / 4
local bass = voice(snd.kWaveTriangle, 0, 0.2, 0.05, 0.5)
local lead = voice(snd.kWaveSquare, 0, 0.1, 0.06, 0.08)
local hat = voice(snd.kWaveNoise, 0, 0.02, 0.01, 0.07)
local SONGS <const> = {
	play = {
		bass = { 38, 0, 45, 0, 50, 0, 45, 0, 41, 0, 48, 0, 53, 0, 48, 0, 36, 0, 43, 0, 48, 0, 43, 0, 45, 0, 49, 0, 52, 0, 49, 0 },
		lead = { 74, 0, 0, 74, 77, 0, 76, 74, 72, 0, 0, 0, 69, 0, 0, 0, 72, 0, 0, 72, 76, 0, 74, 72, 69, 0, 73, 0, 76, 0, 0, 0 },
		hat = true,
	},
	home = {
		bass = { 38, 45, 50, 45, 38, 45, 50, 45, 41, 48, 53, 48, 41, 48, 53, 48, 43, 50, 55, 50, 46, 53, 58, 53, 45, 52, 57, 52, 45, 49, 52, 57 },
		lead = { 81, 0, 79, 0, 77, 0, 76, 0, 77, 0, 0, 74, 72, 0, 74, 0, 79, 0, 77, 0, 76, 0, 74, 0, 73, 0, 76, 0, 81, 0, 0, 0 },
		hat = true,
	},
	title = {
		bass = { 38, 0, 0, 0, 45, 0, 0, 0, 41, 0, 0, 0, 48, 0, 0, 0, 43, 0, 0, 0, 46, 0, 0, 0, 45, 0, 0, 0, 49, 0, 0, 0 },
		lead = { 74, 0, 0, 0, 0, 0, 77, 0, 76, 0, 0, 0, 72, 0, 0, 0, 74, 0, 0, 0, 70, 0, 0, 0, 69, 0, 0, 0, 0, 0, 0, 0 },
	},
}
local nextStep, stepN = 0, 0
function currentSong()
	if mode ~= "play" then return "title" end
	if st.over or st.phase ~= "play" then return nil end
	if st.cop.seats >= Rescue.SEATS or (st.cop.seats > 0 and Rescue.waiting(st) == 0) then return "home" end
	return "play"
end
local function music()
	local now = snd.getCurrentTime()
	if nextStep < now then nextStep, stepN = now + 0.05, 0 end
	local name = currentSong()
	if not save.music or not name then return end
	local song = SONGS[name]
	while nextStep < now + 0.12 do
		local i = stepN % 32 + 1
		if song.bass[i] > 0 then bass:playMIDINote(song.bass[i], 0.7, STEP * 1.7, nextStep) end
		if song.lead[i] > 0 then lead:playMIDINote(song.lead[i], 0.5, STEP * 1.5, nextStep) end
		if song.hat and i % 4 == 3 then hat:playMIDINote(90, 0.3, 0.02, nextStep) end
		nextStep, stepN = nextStep + STEP, stepN + 1
	end
end

-- ------------------------------------------------------------------ title

local titleCrank = 0
local function resetFx()
	pops, puffs, rings, splashes, warnings, banner = {}, {}, {}, {}, {}, nil
	seatPop, flashT = {}, 0
	if screenInverted then screenInverted = false pd.display.setInverted(false) end
end

local function startGame()
	st = Rescue.new(LEVER[save.lever], seed())
	mode, newBest = "play", false
	resetFx()
	camX = 0
end

local function drawTitle()
	if titleImg then blit(titleImg, 0, 0) else gfx.clear(B) whiteText("CranKopter", 20, 20) end
	local y = 206
	if save.best > 0 then
		local best = "best " .. save.best .. "   sortie " .. math.max(1, save.bestSortie)
		gfx.setColor(B)
		fillRect(10, 184, gfx.getTextSize(best) + 12, 20)
		whiteText(best, 16, 185)
	end
	gfx.setColor(B)
	fillRect(10, y - 2, 192, 22)
	crankIcon(24, y + 9, titleT * 4)
	if math.floor(titleT * 2) % 2 == 0 then whiteText("crank or A to fly", 38, y) end
	-- a few stars twinkle over the art
	gfx.setColor(W)
	for i, p in ipairs({ { 214, 18 }, { 252, 34 }, { 196, 46 }, { 382, 96 }, { 236, 70 } }) do
		local k = math.floor(titleT * 3 + i * 1.7) % 6
		if k == 0 then
			fillRect(p[1] - 3, p[2], 7, 1)
			fillRect(p[1], p[2] - 3, 1, 7)
		elseif k < 3 then
			fillRect(p[1], p[2], 2, 2)
		end
	end
end

local function drawWorld(dt)
	drawSky()
	drawFar()
	drawBeam()
	drawHome()
	for i, isl in ipairs(st.S.islands) do drawIsland(isl, i) end
	drawSearchlight()
	drawPeople()
	drawBoats()
	drawSea()
	drawShadow()
	drawTags()
	drawMines()
	drawZep()
	drawGyros()
	drawCopter()
	drawShots()
	drawFx(dt)
end

function pd.update()
	local now = pd.getCurrentTimeMilliseconds()
	local dt = math.min(0.05, (now - lastMs) / 1000)
	lastMs = now
	clock = clock + dt
	music()
	local inp = readInput()
	if mode == "title" then
		titleT = titleT + dt
		titleCrank = math.max(0, titleCrank + math.abs(inp.crank) - 40 * dt)
		if inp.a or titleCrank > 90 then titleCrank = 0 startGame() return end
		if titleT > 8 then
			mode, titleT = "demo", 0
			st = Rescue.new(LEVER[save.lever], seed())
			st.phase = "play"
			demoPilot = { skill = 0.9, seed = seed() }
			resetFx()
		end
		drawTitle()
		return
	elseif mode == "demo" then
		titleT = titleT + dt
		titleCrank = math.max(0, titleCrank + math.abs(inp.crank) - 40 * dt)
		-- the plate says "crank or A to fly": that is what they do
		if inp.a or titleCrank > 90 then titleCrank = 0 startGame() return end
		if inp.b or titleT > 60 or st.over then
			titleCrank = 0
			mode, titleT = "title", 0
			st = Rescue.new(LEVER[save.lever], seed())
			resetFx()
			return
		end
		inp = Pilot.input(st, demoPilot)
	end
	local evs = Rescue.tick(st, inp, dt)
	for _, e in ipairs(evs) do
		if e.kind == "restart" then newBest = false end
		if e.kind == "restart" or e.kind == "sortie" then resetFx() end
		if e.kind == "over" and mode == "play" and e.score > save.best then
			save.best, save.bestSortie, newBest = e.score, e.sortie, true
		end
		if e.kind == "saved" and mode == "play" then save.saved = save.saved + 1 end
		if (e.kind == "over" or e.kind == "tally") and mode == "play" then writeSave() end
	end
	if mode == "demo" then
		-- the demo plays under the title music, with only its booms
		local quiet = {}
		for _, e in ipairs(evs) do
			if e.kind == "boom" or e.kind == "splash" or e.kind == "points" or e.kind == "open" or e.kind == "burst" or e.kind == "land" then
				quiet[#quiet + 1] = e
			end
		end
		evs = quiet
	end
	handle(evs)
	rotor(dt)
	-- the score rolls up instead of jumping
	if shownScore > st.score then shownScore = st.score end
	shownScore = shownScore + math.max(1, (st.score - shownScore) * math.min(1, dt * 8))
	if shownScore > st.score then shownScore = st.score end
	for k, v in pairs(seatPop) do seatPop[k] = v - dt if seatPop[k] <= 0 then seatPop[k] = nil end end
	-- the rarest moments flash the whole screen
	if flashT > 0 then flashT = flashT - dt end
	local inv = flashT > 0
	if inv ~= screenInverted then screenInverted = inv pd.display.setInverted(inv) end

	-- the camera leads the copter the way it faces
	local c = st.cop
	local wantLead = camLead
	if not c.landed and math.abs(c.vx) > 40 then wantLead = c.vx * 0.45 end
	camLead = camLead + (wantLead - camLead) * math.min(1, dt * 1.5)
	local want = c.x - 200 + camLead
	want = math.max(0, math.min(st.S.width - 400, want))
	if math.abs(want - camX) > 300 then camX = want else camX = camX + (want - camX) * math.min(1, dt * 6) end

	local shx = shake > 0 and math.random(-shake, shake) or 0
	shake = math.max(0, shake - 1)
	gfx.clear(B)
	offX = shx
	gfx.setDrawOffset(shx, 0)
	drawWorld(dt)
	drawWarnings(dt)
	offX = 0
	gfx.setDrawOffset(0, 0)
	drawRadar()
	drawHud()
	if banner and mode == "play" then
		banner.t = banner.t - dt
		banner.age = (banner.age or 0) + dt
		if banner.t <= 0 then banner = nil
		elseif not st.over and st.phase == "play" then plate({ banner.s }, 28, nil, banner.age) end
	end
	if mode == "demo" then
		if math.floor(titleT * 2) % 2 == 0 then plate({ "crank or A to fly" }, 24) end
	elseif st.over then
		plate({ newBest and "NEW BEST" or "LOST AT SEA", "score " .. st.score .. "   sortie " .. st.sortie,
			st.overT > 1.5 and "   crank or A" or ("best " .. save.best) }, 70, nil, st.overT)
		if st.overT > 1.5 then crankIcon(170, 121, clock * 4) end
	elseif st.phase == "card" then
		drawCard()
	elseif st.phase == "tally" then
		drawTally()
	end
end
