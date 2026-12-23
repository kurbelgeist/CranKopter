-- rescue.lua: the rules of CranKopter. Plain Lua, no playdate global.
--   local R = Rescue.new(preset, seed [, sortie])
--   local events = Rescue.tick(R, input, dt)
-- input = { crank = degrees this frame (forward positive), left, right, up,
--           down (held), a (just pressed), aHeld, b (just pressed) }
--
-- The world is a strip of night sea. World x grows away from home (the
-- lighthouse pad at the left); y is screen y (down is positive): the sea
-- surface at SEA, island sand at GROUND, the pad deck at PAD_Y. The copter's
-- (x, y) is the middle of its skids.
--
-- The crank is the collective lever. It sets the height the copter wants
-- (ty); the copter chases ty, so when the crank stops the copter hovers. Your
-- hand speed is your descent speed: touching down fast is a hard landing.

Rescue = {}
local R_ = Rescue

R_.SEA, R_.GROUND, R_.PAD_Y = 208, 196, 184
R_.PAD_X0, R_.PAD_X1, R_.DOOR_X = 56, 150, 40
R_.CEIL = 56                      -- the skids never rise above this (the HUD sits over it)
R_.XMIN = 74                      -- the lighthouse stands left of this
R_.SEATS, R_.HP = 8, 3
R_.STOCK = 18                     -- the stockade's half width
R_.STOCK_H = 28                   -- and its height
R_.SKID = 14                      -- half the skid span: what lands on a castaway
R_.HALF = 22                      -- the copter's half width for hits
R_.K = 6                          -- how hard the copter chases the lever
R_.VMAX = 170                     -- the fastest it climbs or sinks
R_.FEATHER, R_.HARD = 45, 80      -- touchdown speeds: feather below, hard above
R_.SKIM = R_.SEA - 8                -- the lever never takes the skids lower than this over water
R_.HIGH = 174                       -- the sand of a high (rocky) island

R_.PRESETS = {
	A = { gain = 1 / 3 },          -- a full turn raises the copter 120 px; forward climbs
	B = { gain = 1 / 2 },          -- quicker lever
	C = { gain = -1 / 3 },         -- forward sinks
}

R_.PTS = { saved = 100, feather = 50, boat = 150, gyro = 200, mine = 50, gun = 250, zeppelin = 1000, perfect = 1000 }
R_.EXTRA = { 10000, 25000, 50000, 100000, 200000 }

-- Every pressure dial climbs with the sortie number and is capped (tested).
function R_.dials(n)
	local k = n - 1
	return {
		flakSpeed = math.min(235, 120 + 11 * k),
		flakCool = math.max(1.6, 4.3 - 0.24 * k),
		flakRange = math.min(280, 200 + 8 * k),
		gyroSpeed = math.min(190, 105 + 9 * k),
		boatSpeed = math.min(60, 22 + 4 * k),
		boatBack = math.max(7, 20 - 1.4 * k),
		gyroShrink = math.max(0.5, 0.9 - 0.04 * k),   -- how far the gyro interval shrinks over a long sortie
		zepAt = math.max(14, 32 - 2 * k),
		zepHp = math.min(14, 8 + k // 2),
		loopFaster = math.min(1.5, 1 + 0.08 * math.max(0, n - #Sorties)),
	}
end

-- ------------------------------------------------------------ rng

local function rng(R)
	-- (integers only: Playdate numbers are 32-bit, and "% 2^31" makes a float there)
	R.seed = (R.seed * 1103515245 + 12345) & 0x7fffffff
	return (R.seed >> 7) / 16777216
end
local function rr(R, a, b) return a + (b - a) * rng(R) end

local function clamp(v, a, b) return v < a and a or (v > b and b or v) end
local function sign(v) return v < 0 and -1 or 1 end

-- ------------------------------------------------------------ the sortie

local function loadSortie(R, n)
	-- past the last sortie the hardest four come round again
	local k = n <= #Sorties and n or (#Sorties - 4) + (n - #Sorties - 1) % 4 + 1
	local def = Sorties[k]
	local S = { name = def.name, width = def.width, total = def.total, islands = {}, mines = {}, runs = def.runs,
		boats = def.boats, gyro = def.gyro, zeppelin = def.zeppelin }
	for i, d in ipairs(def.islands) do
		S.islands[i] = { x = d.x, w = d.w, x0 = d.x - d.w / 2, x1 = d.x + d.w / 2, inside = d.n, n = d.n,
			gy = d.high and R_.HIGH or R_.GROUND, high = d.high,
			hp = 3, open = false, releaseT = 0, gun = d.gun and { x = d.x + d.w / 2 - 16, cool = 2, alive = true } or nil }
	end
	for i, m in ipairs(def.mines) do S.mines[i] = { x = m.x, y0 = m.y, y = m.y, ph = i * 1.7, alive = true } end
	return S
end

function R_.islandAt(S, x)
	for i, isl in ipairs(S.islands) do
		if x >= isl.x0 and x <= isl.x1 then return isl, i end
	end
end

-- what is under the copter's skids: "pad", "island", "roof", "shore" (the
-- slope down to the water), or "sea", and its y. It matches what is drawn.
function R_.ground(R, x)
	if x >= R_.PAD_X0 + 2 and x <= R_.PAD_X1 - 2 then return "pad", R_.PAD_Y end
	for i, isl in ipairs(R.S.islands) do
		if x >= isl.x0 + 6 and x <= isl.x1 - 6 then
			if math.abs(x - isl.x) < R_.STOCK + R_.SKID - 4 then return "roof", isl.gy - (isl.open and 10 or R_.STOCK_H), i end
			return "island", isl.gy, i
		end
		if x > isl.x0 - 10 and x < isl.x0 + 6 then
			return "shore", R_.SEA - (R_.SEA - isl.gy) * (x - (isl.x0 - 10)) / 16, i
		end
		if x > isl.x1 - 6 and x < isl.x1 + 10 then
			return "shore", R_.SEA - (R_.SEA - isl.gy) * ((isl.x1 + 10) - x) / 16, i
		end
	end
	return "sea", R_.SEA
end

function R_.new(preset, seed, sortie)
	local R = {
		preset = R_.PRESETS[preset] and preset or "A",
		seed = math.floor(seed or 7) % 2147483647 + 1,
		score = 0, lives = 3, extraI = 1, sortie = sortie or 1,
		phase = "card", phaseT = 0, time = 0, over = false, overT = 0,
		feathers = 0, kills = 0,
	}
	R_.startSortie(R, R.sortie)
	return R
end

function R_.setPreset(R, p) if R_.PRESETS[p] then R.preset = p end end

local function newCopter()
	local x = (R_.PAD_X0 + R_.PAD_X1) / 2 + 6
	return { x = x, y = R_.PAD_Y, ty = R_.PAD_Y, vx = 0, vy = 0, face = 1, turnT = 0, landed = "pad", landI = nil,
		hp = R_.HP, seats = 0, fireT = 0, bombT = 0, grace = 0, dead = nil, boardT = 0, unloadT = 0,
		repairT = 0, lowWarn = false, tilt = 0, spin = 0, bumpT = 0, hitT = 0 }
end

function R_.startSortie(R, n)
	R.sortie = n
	R.S = loadSortie(R, n)
	R.D = R_.dials(n)
	R.cop = newCopter()
	R.people, R.bullets, R.bombs, R.shells, R.bursts, R.slugs, R.zbombs = {}, {}, {}, {}, {}, {}, {}
	R.boats, R.gyros, R.zep = {}, {}, nil
	R.saved, R.lost, R.t = 0, 0, 0
	R.gyroT = R.S.gyro > 0 and R.S.gyro * 0.6 or nil
	R.zepT = R.S.zeppelin > 0 and R.D.zepAt or nil
	R.feathers, R.kills = 0, 0
	for k = 1, R.S.boats do
		local run = R.S.runs[(k - 1) % #R.S.runs + 1]
		-- the first boats sit in the farther sea runs, so the first crossing is calm
		run = R.S.runs[#R.S.runs - (k - 1) % #R.S.runs]
		R.boats[k] = { x = (run[1] + run[2]) / 2, run = run, dir = k % 2 == 0 and 1 or -1, cool = 2 + k, alive = true, back = 0, k = k }
	end
	R.phase, R.phaseT, R.tally = "card", 0, nil
	R.armed, R.restT, R.cardCrank, R.endCrank = false, 0, 0, 0
end

local function emit(evs, kind, t)
	t = t or {}
	t.kind = kind
	evs[#evs + 1] = t
end

local function addScore(R, evs, pts, x, y)
	R.score = R.score + pts
	emit(evs, "points", { pts = pts, x = x, y = y })
	while R_.EXTRA[R.extraI] and R.score >= R_.EXTRA[R.extraI] do
		R.extraI = R.extraI + 1
		R.lives = R.lives + 1
		emit(evs, "extra")
	end
end

-- people still to be resolved (inside, out, aboard, walking home)
function R_.remaining(R)
	return R.S.total - R.saved - R.lost
end

function R_.waiting(R)
	local n = 0
	for _, isl in ipairs(R.S.islands) do n = n + isl.inside end
	for _, p in ipairs(R.people) do if p.state ~= "home" then n = n + 1 end end
	return n
end

-- ------------------------------------------------------------ damage

local function loseAboard(R, evs)
	if R.cop.seats > 0 then
		R.lost = R.lost + R.cop.seats
		emit(evs, "lostAboard", { n = R.cop.seats })
		R.cop.seats = 0
	end
end

local function destroy(R, evs, why)
	local c = R.cop
	if c.dead then return end
	c.dead = 2.4
	c.hp = 0
	c.landed, c.landI = nil, nil
	c.vy = math.max(c.vy, 20)
	loseAboard(R, evs)
	emit(evs, why == "ditch" and "ditch" or "crash", { x = c.x, y = c.y })
end

local function hurt(R, evs, why)
	local c = R.cop
	if c.dead or c.grace > 0 or c.hitT > 0 then return end
	c.hp = c.hp - 1
	c.hitT = 0.6
	emit(evs, "hit", { x = c.x, y = c.y - 12, why = why, hp = c.hp })
	if c.hp <= 0 then destroy(R, evs, why) end
end

-- ------------------------------------------------------------ explosions

local function explode(R, evs, x, y, r, who)
	-- who: "bomb" (ours) or "zep" (theirs)
	local kind, gy = R_.ground(R, x)
	if y >= R_.SEA - 2 and kind == "sea" then
		emit(evs, "splash", { x = x, y = R_.SEA })
	else
		emit(evs, "boom", { x = x, y = y, big = false })
	end
	for _, isl in ipairs(R.S.islands) do
		if not isl.open and math.abs(x - isl.x) < R_.STOCK + r * 0.6 and y >= isl.gy - R_.STOCK_H - 6 and y <= isl.gy + 4 then
			isl.open = true
			isl.releaseT = 0.25
			emit(evs, "open", { x = isl.x, y = isl.gy - R_.STOCK_H })
		end
		if isl.gun and isl.gun.alive and math.abs(x - isl.gun.x) < r and y >= isl.gy - 16 and y <= isl.gy + 4 then
			isl.gun.alive = false
			R.kills = R.kills + 1
			emit(evs, "boom", { x = isl.gun.x, y = isl.gy - 6, big = true })
			if who == "bomb" then addScore(R, evs, R_.PTS.gun, isl.gun.x, isl.gy - 30) end
		end
	end
	for _, p in ipairs(R.people) do
		if who == "bomb" and p.state ~= "home" and p.state ~= "lost" and math.abs(p.x - x) < r * 0.7 and math.abs(p.isl.gy - y) < r then
			p.state = "lost"
			R.lost = R.lost + 1
			emit(evs, "lost", { x = p.x, y = p.isl.gy, why = "blast" })
		end
	end
	for _, b in ipairs(R.boats) do
		if b.alive and math.abs(b.x - x) < r + 10 and y >= R_.SEA - 20 then
			b.alive = false
			b.back = R.D.boatBack
			R.kills = R.kills + 1
			emit(evs, "boom", { x = b.x, y = R_.SEA - 6, big = true })
			if who == "bomb" then addScore(R, evs, R_.PTS.boat, b.x, R_.SEA - 30) end
		end
	end
	-- our own bomb never hurts the copter; theirs does
	if who == "zep" then
		local c = R.cop
		if not c.dead and math.abs(c.x - x) < r + R_.HALF - 6 and math.abs(c.y - 10 - y) < r + 10 then hurt(R, evs, "bomb") end
	end
	R.people = (function()
		local keep = {}
		for _, p in ipairs(R.people) do if p.state ~= "lost" then keep[#keep + 1] = p end end
		return keep
	end)()
end

-- ------------------------------------------------------------ the copter

local function land(R, evs, kind, gy, idx)
	local c = R.cop
	local v = c.vy
	if kind == "roof" or kind == "shore" then
		c.y = gy - 1
		c.vy = -math.max(60, v * 0.5)
		c.ty = gy - 26
		emit(evs, "roof", { x = c.x, y = gy })
		return
	end
	if v > R_.HARD then
		c.y = gy - 1
		c.vy = -v * 0.35
		c.ty = gy - 22
		emit(evs, "hard", { x = c.x, y = gy, v = v })
		hurt(R, evs, "hard")
		return
	end
	c.y, c.vy, c.ty = gy, 0, gy
	c.vx = 0
	c.landed, c.landI = kind, idx
	c.boardT, c.unloadT = 0.35, 0.35
	-- skids on a castaway: a feather landing lets him step aside; anything
	-- faster comes down on him
	for _, p in ipairs(R.people) do
		if p.state ~= "home" and p.state ~= "lost" and math.abs(p.x - c.x) < R_.SKID then
			if v <= R_.FEATHER then
				p.x = c.x + (p.x < c.x and -1 or 1) * (R_.SKID + 3)
			else
				p.state = "lost"
				R.lost = R.lost + 1
				emit(evs, "lost", { x = p.x, y = gy, why = "crush" })
			end
		end
	end
	if v <= R_.FEATHER then
		if c.flown then R.feathers = R.feathers + 1 end
		emit(evs, "land", { x = c.x, y = gy, soft = true })
		-- (only after a real flight: hopping on the pad is no living)
		if c.flown and R.feathers <= R.S.total then addScore(R, evs, R_.PTS.feather, c.x, gy - 34) end
	else
		emit(evs, "land", { x = c.x, y = gy, soft = false })
	end
	c.flown = nil
end

local function steerCopter(R, inp, dt, evs)
	local c = R.cop
	local P = R_.PRESETS[R.preset]
	-- the lever: the crank moves the wanted height; the d-pad does too while docked
	local lever = -(inp.crank or 0) * P.gain
	if inp.docked then
		if inp.up then lever = lever - 55 * dt end
		if inp.down then lever = lever + 55 * dt end
	end
	local kind, gy, idx = R_.ground(R, c.x)
	if not c.landed and gy - c.y > 40 then c.flown = true end
	if c.landed then
		c.ty = clamp(c.ty + lever, R_.CEIL, c.y)
		if c.ty < c.y - 10 then
			c.landed, c.landI = nil, nil
			emit(evs, "liftoff", { x = c.x, y = c.y })
		end
	else
		-- over open water the lever stops at skimming height: the sea never drowns you
		-- over land the lever stops 12 px under the sand: a careless quarter turn
		-- still makes an ordinary landing (about 72 px/s), a soft hand a feather
		c.ty = clamp(c.ty + lever, R_.CEIL, kind == "sea" and R_.SKIM or gy + 12)
	end

	-- facing and the d-pad
	local want = inp.left and -1 or (inp.right and 1 or 0)
	if inp.left and inp.right then want = 0 end
	if want ~= 0 and want ~= c.face and c.turnT <= 0 then
		c.face = want
		c.turnT = 0.2
		emit(evs, "turn")
	end
	c.turnT = math.max(0, c.turnT - dt)

	if c.landed then
		c.vx, c.vy = 0, 0
		c.tilt = c.tilt + (0 - c.tilt) * math.min(1, dt * 8)
		return
	end
	local acc, maxV = 300 * R.D.loopFaster, 175
	if want ~= 0 then
		c.vx = c.vx + want * acc * dt
	else
		local d = 170 * dt
		if math.abs(c.vx) <= d then c.vx = 0 else c.vx = c.vx - sign(c.vx) * d end
	end
	c.vx = clamp(c.vx, -maxV, maxV)
	c.tilt = c.tilt + (c.vx / maxV - c.tilt) * math.min(1, dt * 6)

	-- chase the lever, with a little inertia
	local wantVy = clamp((c.ty - c.y) * R_.K, -R_.VMAX, R_.VMAX)
	local dv = wantVy - c.vy
	local maxDv = 900 * dt
	c.vy = c.vy + clamp(dv, -maxDv, maxDv)

	local nx = clamp(c.x + c.vx * dt, R_.XMIN, R.S.width - 30)
	if nx ~= c.x + c.vx * dt then c.vx = 0 end
	-- the stockade is a wall to a low copter
	for _, isl in ipairs(R.S.islands) do
		local top = isl.gy - (isl.open and 10 or R_.STOCK_H)
		local reach = R_.STOCK + R_.SKID - 4
		if c.y > top + 2 and math.abs(nx - isl.x) < reach and math.abs(c.x - isl.x) >= reach then
			nx = c.x
			c.vx = -c.vx * 0.3
			if c.bumpT <= 0 then emit(evs, "bump", { x = c.x, y = c.y }) c.bumpT = 0.4 end
		end
	end
	c.bumpT = math.max(0, c.bumpT - dt)
	c.x = nx

	local ny = c.y + c.vy * dt
	kind, gy, idx = R_.ground(R, c.x)
	if ny < R_.CEIL then ny, c.vy = R_.CEIL, math.max(0, c.vy) end
	if kind == "sea" then
		-- skimming the waves: spray, never a ditching
		if ny >= R_.SKIM then
			ny = R_.SKIM
			c.vy = math.min(c.vy, 0)
			if not c.lowWarn then c.lowWarn = true emit(evs, "skim", { x = c.x }) end
		elseif ny < R_.SKIM - 16 then
			c.lowWarn = false
		end
		c.y = ny
		return
	end
	-- a lever resting at the ground sets the skids down (the chase never quite arrives)
	if c.ty >= gy - 1 and ny >= gy - 2 and c.vy >= 0 then ny = gy end
	if ny >= gy then
		c.y = ny
		land(R, evs, kind, gy, idx)
		return
	end
	c.y = ny
end

local function fire(R, inp, dt, evs)
	local c = R.cop
	c.fireT = math.max(0, c.fireT - dt)
	c.bombT = math.max(0, c.bombT - dt)
	-- with the crank out, the left thumb fires too: up = gun, down = bomb
	local gunP = inp.a or (not inp.docked and inp.upP)
	local gunH = inp.aHeld or (not inp.docked and inp.up)
	local bombP = inp.b or (not inp.docked and inp.downP)
	if (gunP or gunH) and c.fireT <= 0 and c.turnT <= 0 and #R.bullets < 4 then
		local y = c.y - 11 + (c.landed and 0 or math.floor(c.tilt * c.face * 3))
		R.bullets[#R.bullets + 1] = { x = c.x + c.face * 24, y = y, vx = c.face * 330 + c.vx * 0.6, life = 0.75 }
		c.fireT = gunP and 0.14 or 0.22
		emit(evs, "shoot")
	end
	if bombP and c.bombT <= 0 and not c.landed and #R.bombs < 2 then
		R.bombs[#R.bombs + 1] = { x = c.x, y = c.y + 2, vx = c.vx * 0.9, vy = math.max(0, c.vy * 0.5) }
		c.bombT = 0.35
		emit(evs, "bomb")
	elseif bombP and c.landed then
		emit(evs, "noBomb")
	end
end

-- ------------------------------------------------------------ castaways

local function updatePeople(R, dt, evs)
	local c = R.cop
	for _, isl in ipairs(R.S.islands) do
		if isl.open and isl.inside > 0 then
			isl.releaseT = isl.releaseT - dt
			if isl.releaseT <= 0 then
				isl.inside = isl.inside - 1
				isl.releaseT = 0.25
				local side = (#R.people % 2 == 0) and -1 or 1
				-- out of the door on the side the copter stands, if it stands here
				if c.landed == "island" and R.S.islands[c.landI] == isl then side = sign(c.x - isl.x) end
				R.people[#R.people + 1] = { x = isl.x + side * (R_.STOCK + 4), isl = isl, state = "mill", dir = side,
					t = rr(R, 0.5, 1.5), wave = 0, step = 0 }
				emit(evs, "out", { x = isl.x, y = isl.gy })
			end
		end
	end
	local keep = {}
	for _, p in ipairs(R.people) do
		local isl = p.isl
		local lo, hi = (isl and isl.x0 or 0) + 8, (isl and isl.x1 or 0) - 8
		local mv = 0
		if p.state == "home" then
			mv = -46
			if p.x + mv * dt <= R_.DOOR_X + 6 then
				R.saved = R.saved + 1
				p.state = "saved"
				emit(evs, "saved", { x = R_.DOOR_X, y = R_.PAD_Y, n = R.saved })
				addScore(R, evs, R_.PTS.saved + 20 * math.min(10, R.sortie - 1), R_.DOOR_X + 10, R_.PAD_Y - 50)
			end
		else
			local here = c.landed == "island" and R.S.islands[c.landI] == isl and not c.dead
			local over = not c.landed and not c.dead and math.abs(c.x - p.x) < 30 and c.y > isl.gy - 70
				and c.y < isl.gy - 12 and R_.islandAt(R.S, c.x) == isl
			p.wave = (not c.dead and math.abs(c.x - p.x) < 140) and 1 or 0
			if here and c.seats < R_.SEATS then
				local d = c.x - p.x
				if math.abs(d) < 5 then
					-- at the door: climb in, one at a time
					if c.boardT <= 0 then
						c.seats = c.seats + 1
						c.boardT = 0.3
						p.state = "aboard"
						emit(evs, "board", { x = c.x, y = c.y, seats = c.seats })
						if c.seats == R_.SEATS then emit(evs, "full") end
					end
				else
					mv = sign(d) * 44
				end
			elseif over then
				-- scatter from under a low copter
				mv = sign(p.x - c.x) * 40
				if p.x <= lo + 1 or p.x >= hi - 1 then mv = 0 end
			else
				p.t = p.t - dt
				if p.t <= 0 then
					p.t = rr(R, 0.8, 2.4)
					p.dir = rng(R) < 0.5 and -1 or 1
					if rng(R) < 0.35 then p.dir = 0 end
				end
				mv = p.dir * 16
			end
		end
		if p.state ~= "saved" and p.state ~= "aboard" then
			local nx = p.x + mv * dt
			if p.state ~= "home" then
				nx = clamp(nx, lo, hi)
				if nx == lo or nx == hi then p.dir = -p.dir end
			end
			if mv ~= 0 then p.step = p.step + dt end
			p.x = nx
			p.face = mv < 0 and -1 or (mv > 0 and 1 or (p.face or 1))
			keep[#keep + 1] = p
		end
	end
	R.people = keep
	c.boardT = math.max(0, c.boardT - dt)

	-- unloading at the pad, and repairs
	if c.landed == "pad" and not c.dead then
		c.unloadT = c.unloadT - dt
		if c.seats > 0 and c.unloadT <= 0 then
			c.seats = c.seats - 1
			c.unloadT = 0.32
			R.people[#R.people + 1] = { x = c.x - 10, state = "home", face = -1, step = 0, wave = 0 }
			emit(evs, "unload", { x = c.x, y = c.y, seats = c.seats })
		end
		if c.hp < R_.HP then
			c.repairT = c.repairT + dt
			if c.repairT >= 1.2 then
				c.repairT = 0
				c.hp = c.hp + 1
				emit(evs, "repair", { hp = c.hp })
			end
		end
	else
		c.repairT = 0
	end
end

-- ------------------------------------------------------------ shots

local function hitCopter(c, x, y, r)
	return not c.dead and math.abs(x - c.x) < R_.HALF + r and math.abs(y - (c.y - 11)) < 11 + r
end

local function updateShots(R, dt, evs)
	local c = R.cop
	-- our bullets
	local keep = {}
	for _, b in ipairs(R.bullets) do
		b.x = b.x + b.vx * dt
		b.life = b.life - dt
		local gone = b.life <= 0 or b.x < 0 or b.x > R.S.width
		local kind, gy = R_.ground(R, b.x)
		if not gone and b.y >= gy then gone = true emit(evs, "ping", { x = b.x, y = b.y }) end
		if not gone then
			for _, g in ipairs(R.gyros) do
				if g.alive and math.abs(b.x - g.x) < 18 and math.abs(b.y - g.y) < 10 then
					g.alive = false
					gone = true
					R.kills = R.kills + 1
					emit(evs, "boom", { x = g.x, y = g.y, big = true })
					addScore(R, evs, R_.PTS.gyro, g.x, g.y - 20)
					break
				end
			end
		end
		if not gone then
			for _, m in ipairs(R.S.mines) do
				if m.alive and math.abs(b.x - m.x) < 9 and math.abs(b.y - m.y) < 9 then
					m.alive = false
					gone = true
					emit(evs, "boom", { x = m.x, y = m.y, big = false })
					addScore(R, evs, R_.PTS.mine, m.x, m.y - 20)
					break
				end
			end
		end
		if not gone and R.zep and R.zep.alive and math.abs(b.x - R.zep.x) < 40 and math.abs(b.y - R.zep.y) < 13 then
			gone = true
			R.zep.hp = R.zep.hp - 1
			R.zep.flash = 0.12
			emit(evs, "zepHit", { x = b.x, y = b.y, hp = R.zep.hp })
			if R.zep.hp <= 0 then
				R.zep.alive = false
				R.zep.fall = 0
				R.kills = R.kills + 1
				emit(evs, "zepDown", { x = R.zep.x, y = R.zep.y })
				addScore(R, evs, R_.PTS.zeppelin, R.zep.x, R.zep.y - 26)
			end
		end
		if not gone then keep[#keep + 1] = b end
	end
	R.bullets = keep

	-- our bombs
	keep = {}
	for _, b in ipairs(R.bombs) do
		b.vy = b.vy + 420 * dt
		b.x = b.x + b.vx * dt
		b.y = b.y + b.vy * dt
		local kind, gy = R_.ground(R, b.x)
		local hit = false
		if b.y >= gy then hit = true b.y = gy end
		if not hit then
			for _, g in ipairs(R.gyros) do
				if g.alive and math.abs(b.x - g.x) < 16 and math.abs(b.y - g.y) < 10 then
					g.alive = false
					R.kills = R.kills + 1
					hit = true
					emit(evs, "boom", { x = g.x, y = g.y, big = true })
					addScore(R, evs, R_.PTS.gyro, g.x, g.y - 20)
				end
			end
		end
		if hit then explode(R, evs, b.x, b.y, 22, "bomb") else keep[#keep + 1] = b end
	end
	R.bombs = keep

	-- flak shells: fly to the aimed point, then burst
	keep = {}
	for _, s in ipairs(R.shells) do
		s.x = s.x + s.vx * dt
		s.y = s.y + s.vy * dt
		s.fuse = s.fuse - dt
		if hitCopter(c, s.x, s.y, 3) or s.fuse <= 0 then
			R.bursts[#R.bursts + 1] = { x = s.x, y = s.y, t = 0 }
			emit(evs, "burst", { x = s.x, y = s.y })
		else
			keep[#keep + 1] = s
		end
	end
	R.shells = keep
	keep = {}
	for _, b in ipairs(R.bursts) do
		b.t = b.t + dt
		local r = 6 + 40 * math.min(b.t, 0.25)
		if b.t < 0.3 and hitCopter(c, b.x, b.y, r * 0.55) then hurt(R, evs, "flak") end
		if b.t < 0.4 then keep[#keep + 1] = b end
	end
	R.bursts = keep

	-- gyro slugs: straight, hit the copter or castaways on the sand
	keep = {}
	for _, s in ipairs(R.slugs) do
		s.x = s.x + s.vx * dt
		s.y = s.y + s.vy * dt
		s.life = s.life - dt
		local gone = s.life <= 0
		if not gone and hitCopter(c, s.x, s.y, 2) then gone = true hurt(R, evs, "gyro") end
		if not gone then
			local kind, gy = R_.ground(R, s.x)
			if s.y >= gy then
				gone = true
				if kind == "sea" then emit(evs, "plink", { x = s.x, y = R_.SEA }) end
			end
		end
		if not gone then keep[#keep + 1] = s end
	end
	R.slugs = keep
	local alive = {}
	for _, p in ipairs(R.people) do if p.state ~= "lost" then alive[#alive + 1] = p end end
	R.people = alive

	-- zeppelin bombs
	keep = {}
	for _, b in ipairs(R.zbombs) do
		b.vy = b.vy + 300 * dt
		b.y = b.y + b.vy * dt
		local kind, gy = R_.ground(R, b.x)
		if hitCopter(c, b.x, b.y, 4) then
			explode(R, evs, b.x, b.y, 18, "zep")
		elseif b.y >= gy then
			explode(R, evs, b.x, gy, 18, "zep")
		else
			keep[#keep + 1] = b
		end
	end
	R.zbombs = keep
end

-- ------------------------------------------------------------ the enemy

local function aimFlak(R, sx, sy, evs)
	local c = R.cop
	local sp = R.D.flakSpeed * R.D.loopFaster
	local tx, ty = c.x, c.y - 11
	local t = math.sqrt((tx - sx) ^ 2 + (ty - sy) ^ 2) / sp
	-- lead the target once (a little short of perfect)
	tx, ty = c.x + c.vx * t * 0.8, c.y - 11 + c.vy * t * 0.5
	ty = math.min(ty, sy - 30)
	local d = math.sqrt((tx - sx) ^ 2 + (ty - sy) ^ 2)
	t = d / sp
	R.shells[#R.shells + 1] = { x = sx, y = sy, vx = (tx - sx) / t, vy = (ty - sy) / t, fuse = t }
	emit(evs, "flak", { x = sx, y = sy })
end

local function copterTarget(R)
	local c = R.cop
	-- home waters are safe: nobody fires at the pad
	return not c.dead and c.x > 230 and R.phase == "play"
end

local function updateEnemy(R, dt, evs)
	local c, D = R.cop, R.D
	-- gunboats patrol their sea run and lob flak at a copter in range
	for _, b in ipairs(R.boats) do
		if b.alive then
			b.x = b.x + b.dir * D.boatSpeed * dt
			if b.x < b.run[1] + 24 then b.x, b.dir = b.run[1] + 24, 1 end
			if b.x > b.run[2] - 24 then b.x, b.dir = b.run[2] - 24, -1 end
			b.cool = b.cool - dt
			if b.cool <= 0 and copterTarget(R) and math.abs(c.x - b.x) < math.min(D.flakRange, 200) then
				b.cool = D.flakCool * rr(R, 0.85, 1.2)
				aimFlak(R, b.x, R_.SEA - 14, evs)
			end
		else
			b.back = b.back - dt
			if b.back <= 0 then
				-- a fresh boat steams in at the far end of its run, away from the copter
				b.alive, b.hits = true, 0
				b.x = math.abs(c.x - b.run[1]) > math.abs(c.x - b.run[2]) and b.run[1] + 24 or b.run[2] - 24
				b.cool = 2.5
				emit(evs, "boatBack", { x = b.x })
			end
		end
	end
	-- shore guns
	for _, isl in ipairs(R.S.islands) do
		local g = isl.gun
		if g and g.alive then
			g.cool = g.cool - dt
			if g.cool <= 0 and copterTarget(R) and math.abs(c.x - g.x) < math.min(D.flakRange, 200) then
				g.cool = D.flakCool * 1.15 * rr(R, 0.85, 1.2)
				aimFlak(R, g.x, isl.gy - 14, evs)
			end
		end
	end
	-- autogyros: a pass at the copter's height from either side
	if R.gyroT then
		R.gyroT = R.gyroT - dt
		if R.gyroT <= 0 and not c.dead then
			local shrink = math.max(D.gyroShrink, 1 - R.t / 240)
			R.gyroT = R.S.gyro * shrink * rr(R, 0.8, 1.2) / D.loopFaster
			if c.x > 260 then
				local side = rng(R) < 0.5 and -1 or 1
				local gx = c.x + side * 330
				if gx > R.S.width + 20 then side = -side gx = c.x + side * 330 end
				R.gyros[#R.gyros + 1] = { x = gx, y = clamp(c.y - 14 + rr(R, -30, 20), 70, 150), vx = -side * D.gyroSpeed * D.loopFaster,
					alive = true, shots = 3, shotT = 0, passed = false, t = 0 }
				emit(evs, "gyro", { side = side })
			end
		end
	end
	local keep = {}
	for _, g in ipairs(R.gyros) do
		if g.alive then
			g.t = g.t + dt
			g.x = g.x + g.vx * dt
			local toward = (c.x - g.x) * g.vx > 0
			if toward and not c.dead then
				local wantY = clamp(c.y - 14, 64, 150)
				g.y = g.y + clamp(wantY - g.y, -34 * dt, 34 * dt)
			end
			g.shotT = g.shotT - dt
			if toward and not c.dead and not c.landed and g.shots > 0 and g.shotT <= 0 and math.abs(c.x - g.x) < 190 and math.abs(c.y - 11 - g.y) < 50 then
				g.shots = g.shots - 1
				g.shotT = 0.16
				local dx, dy = c.x - g.x, c.y - 11 - g.y
				local d = math.sqrt(dx * dx + dy * dy)
				R.slugs[#R.slugs + 1] = { x = g.x + sign(g.vx) * 16, y = g.y + 2, vx = dx / d * 240, vy = dy / d * 240, life = 1.4 }
				emit(evs, "slug", { x = g.x, y = g.y })
			end
			if hitCopter(c, g.x, g.y, 10) then
				g.alive = false
				emit(evs, "boom", { x = g.x, y = g.y, big = true })
				hurt(R, evs, "ram")
			end
			if math.abs(g.x - c.x) < 520 and g.x > -60 and g.x < R.S.width + 400 then keep[#keep + 1] = g end
		end
	end
	R.gyros = keep
	-- kite mines bob on their tethers
	for _, m in ipairs(R.S.mines) do
		if m.alive then
			m.y = m.y0 + math.sin(R.t * 1.4 + m.ph) * 7
			if hitCopter(c, m.x, m.y, 6) then
				m.alive = false
				emit(evs, "boom", { x = m.x, y = m.y, big = true })
				hurt(R, evs, "mine")
			end
		end
	end
	-- the zeppelin
	if R.zepT then
		R.zepT = R.zepT - dt
		if R.zepT <= 0 then
			R.zepT = nil
			R.zep = { x = R.S.width + 60, y = 76, dir = -1, hp = D.zepHp, alive = true, dropT = 3, flash = 0 }
			emit(evs, "zeppelin")
		end
	end
	local z = R.zep
	if z then
		if z.alive then
			z.x = z.x + z.dir * 20 * D.loopFaster * dt
			if z.x < 300 then z.dir = 1 end
			if z.x > R.S.width - 60 and z.dir > 0 then z.dir = -1 end
			z.flash = math.max(0, z.flash - dt)
			z.dropT = z.dropT - dt
			local below = false
			if not c.dead and math.abs(c.x - z.x) < 26 and c.y > z.y then below = true end
			if below and z.dropT <= 0 then
				z.dropT = 1.6
				R.zbombs[#R.zbombs + 1] = { x = z.x, y = z.y + 14, vy = 20 }
				emit(evs, "zdrop", { x = z.x, y = z.y })
			end
			if not c.dead and math.abs(c.x - z.x) < 50 + R_.HALF - 10 and math.abs(c.y - 11 - z.y) < 26 then hurt(R, evs, "zeppelin") end
		else
			z.fall = z.fall + dt
			z.y = z.y + (40 + z.fall * 80) * dt
			if z.y > R_.SEA then
				emit(evs, "splash", { x = z.x, y = R_.SEA, big = true })
				R.zep = nil
			end
		end
	end
end

-- ------------------------------------------------------------ crash, tally

local function updateDead(R, dt, evs)
	local c = R.cop
	c.dead = c.dead - dt
	c.spin = c.spin + dt * 10
	local kind, gy = R_.ground(R, c.x)
	if c.y < gy then
		c.vy = c.vy + 260 * dt
		c.y = math.min(gy, c.y + c.vy * dt)
		c.x = c.x + c.vx * 0.5 * dt
		if c.y >= gy then emit(evs, kind == "sea" and "splash" or "boom", { x = c.x, y = gy, big = true }) end
	end
	if c.dead <= 0 then
		R.lives = R.lives - 1
		if R.lives <= 0 then
			R.over, R.overT = true, 0
			emit(evs, "over", { score = R.score, sortie = R.sortie })
		else
			local keepSeats = 0
			R.cop = newCopter()
			R.cop.seats = keepSeats
			R.cop.grace = 2
			R.gyros, R.slugs, R.shells, R.bursts = {}, {}, {}, {}
			emit(evs, "respawn")
		end
	end
end

local function sortieDone(R)
	if R_.remaining(R) > 0 then return false end
	for _, p in ipairs(R.people) do if p.state == "home" then return false end end
	return true
end

local function startTally(R, evs)
	R.phase, R.phaseT = "tally", 0
	R.armed, R.restT, R.endCrank = false, 0, 0
	local perfect = R.lost == 0
	R.tally = { beat = 0, saved = R.saved, lost = R.lost, total = R.S.total, feathers = R.feathers, kills = R.kills,
		perfect = perfect }
	if perfect then addScore(R, evs, R_.PTS.perfect, 200, 120) end
	emit(evs, "tally", { perfect = perfect })
end

-- ------------------------------------------------------------ tick

function R_.tick(R, inp, dt)
	local evs = {}
	inp = inp or {}
	dt = math.min(dt or 0, 0.05)
	R.time = R.time + dt
	if R.over then
		R.overT = R.overT + dt
		R.endCrank = (R.endCrank or 0) + (R.overT > 1.5 and math.abs(inp.crank or 0) or 0)
		if R.overT > 1.5 and (inp.a or R.endCrank > 90) then
			local preset = R.preset
			local fresh = R_.new(preset, R.seed)
			for k in pairs(R) do R[k] = nil end
			for k, v in pairs(fresh) do R[k] = v end
			emit(evs, "restart")
		end
		return evs
	end
	R.phaseT = R.phaseT + dt
	-- a crank still turning from the title or the tally must rest before it
	-- counts toward closing a card: nobody cranks past the instructions
	local still = math.abs(inp.crank or 0) < 0.5
	R.restT = still and (R.restT or 0) + dt or 0
	if R.restT >= 0.3 and R.phaseT > 0.2 then R.armed = true end
	if R.phase == "card" then
		R.cardCrank = (R.cardCrank or 0) + (R.armed and math.abs(inp.crank or 0) or 0)
		local minT = R.sortie == 1 and 2.0 or 1.2
		if (inp.a and R.phaseT > 0.6) or (R.phaseT > minT and R.cardCrank > 60) then
			R.cardCrank, R.armed = 0, false
			R.phase, R.phaseT = "play", 0
			emit(evs, "go", { sortie = R.sortie })
		end
		return evs
	end
	if R.phase == "tally" then
		local T = R.tally
		local beat = math.min(5, math.floor(R.phaseT / 0.55))
		while T.beat < beat do
			T.beat = T.beat + 1
			emit(evs, "tallyBeat", { n = T.beat })
		end
		R.endCrank = (R.endCrank or 0) + (R.phaseT > 3.2 and R.armed and math.abs(inp.crank or 0) or 0)
		if R.phaseT > 3.2 and (inp.a or R.endCrank > 90) then
			R.endCrank, R.armed = 0, false
			R_.startSortie(R, R.sortie + 1)
			emit(evs, "sortie", { sortie = R.sortie })
		end
		return evs
	end

	-- play
	R.t = R.t + dt
	local c = R.cop
	c.grace = math.max(0, c.grace - dt)
	c.hitT = math.max(0, c.hitT - dt)
	if c.dead then
		updateDead(R, dt, evs)
	else
		steerCopter(R, inp, dt, evs)
		if not R.cop.dead then fire(R, inp, dt, evs) end
	end
	updatePeople(R, dt, evs)
	updateShots(R, dt, evs)
	updateEnemy(R, dt, evs)
	if not R.over and not R.cop.dead and sortieDone(R) then startTally(R, evs) end
	return evs
end

return Rescue
