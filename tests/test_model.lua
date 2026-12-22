-- test_model.lua: the rules of CranKopter, plain Lua, no stub.
--   lua tests/test_model.lua
dofile("source/sorties.lua")
dofile("source/rescue.lua")
dofile("source/pilot.lua")
local passes, fails = 0, 0
local function ok(c, m)
	if c then passes = passes + 1 else fails = fails + 1; print("FAIL: " .. m) end
end
local DT = 1 / 30
local function run(R, n, inp)
	local got = {}
	for _ = 1, n do
		local i = type(inp) == "function" and inp() or inp or {}
		for _, e in ipairs(Rescue.tick(R, i, DT)) do got[e.kind] = (got[e.kind] or 0) + 1 end
	end
	return got
end
local function fresh(sortie)
	local R = Rescue.new("A", 3, sortie or 1)
	run(R, 20, { a = true })
	R.boats, R.gyroT, R.zepT = {}, nil, nil
	for _, m in ipairs(R.S.mines) do m.alive = false end
	for _, i in ipairs(R.S.islands) do if i.gun then i.gun.alive = false end end
	return R
end
local function place(R, x, y)
	local c = R.cop
	c.x, c.y, c.ty, c.vx, c.vy, c.landed, c.landI = x, y, y, 0, 0, nil, nil
end

-- ---------------------------------------------------------------- dials
do
	local prev = Rescue.dials(1)
	local okUp, capped = true, true
	for n = 2, 60 do
		local d = Rescue.dials(n)
		if d.flakSpeed < prev.flakSpeed or d.flakCool > prev.flakCool or d.flakRange < prev.flakRange
			or d.gyroSpeed < prev.gyroSpeed or d.boatSpeed < prev.boatSpeed or d.boatBack > prev.boatBack
			or d.gyroShrink > prev.gyroShrink or d.zepAt > prev.zepAt or d.zepHp < prev.zepHp or d.loopFaster < prev.loopFaster then
			okUp = false
		end
		prev = d
	end
	local d = Rescue.dials(1000)
	capped = d.flakSpeed <= 235 and d.flakCool >= 1.5 and d.gyroSpeed <= 190 and d.loopFaster <= 1.5
	ok(okUp, "no pressure dial relaxes from one sortie to the next")
	ok(capped, "every dial is capped")
	ok(Rescue.dials(9).loopFaster > 1 and Rescue.dials(8).loopFaster == 1, "past the last sortie the isles come round faster")
end

-- ---------------------------------------------------------------- the card
do
	local R = Rescue.new("A", 1)
	ok(R.phase == "card" and R.cop.landed == "pad", "a sortie starts on its card, on the pad")
	run(R, 5, { crank = 30 })
	ok(R.phase == "card", "the crank that started the game does not close the card at once")
	run(R, 20, { crank = 10 })
	ok(R.phase == "card", "a crank that never rested does not close it")
	run(R, 60, {})
	run(R, 20, { crank = 10 })
	ok(R.phase == "play", "after a rest, a turn of the crank closes the card")
end

-- ---------------------------------------------------------------- the lever
do
	local R = fresh()
	local c = R.cop
	run(R, 10, { crank = 12 })
	ok(not c.landed and c.y < Rescue.PAD_Y, "forward crank lifts off")
	run(R, 30, { crank = 0 })
	local y = c.y
	run(R, 60, {})
	ok(math.abs(c.y - y) < 0.5, "the crank at rest: the copter hovers")
	local ty = c.ty
	run(R, 1, { crank = 30 })
	ok(math.abs((ty - c.ty) - 10) < 1e-6, "30 degrees forward = 10 px of lever (steady)")
	Rescue.setPreset(R, "C")
	ty = c.ty
	run(R, 1, { crank = 30 })
	ok(math.abs((c.ty - ty) - 10) < 1e-6, "reverse: forward sinks")
	Rescue.setPreset(R, "A")
	place(R, 300, 150)
	run(R, 30, { crank = -360 })
	ok(c.vy <= Rescue.VMAX + 1e-6, "the copter never sinks faster than VMAX")
	place(R, 300, 100)
	run(R, 60, { crank = 360 })
	ok(c.y >= Rescue.CEIL, "never above the ceiling")
	R = fresh()
	c = R.cop
	-- the d-pad works the lever only while the crank is docked or still
	place(R, 300, 120)
	run(R, 10, { docked = true, up = true })
	ok(c.ty < 120 - 15 and c.ty > 120 - 25, "docked: up raises the lever, gently (55 px/s)")
	-- landed: cranking back does nothing, forward lifts
	local isl = R.S.islands[1]
	place(R, isl.x + 60, Rescue.GROUND - 2)
	R.cop.ty = Rescue.GROUND + 2
	run(R, 10, {})
	ok(c.landed == "island", "settles onto an island")
	run(R, 10, { crank = -40 })
	ok(c.landed == "island" and c.ty == c.y, "landed: cranking back does nothing")
	run(R, 3, { crank = 20 })
	ok(not c.landed, "landed: a little forward lifts off")
	R = fresh()
	c = R.cop
	place(R, 300, 150)
	local got = run(R, 30, { crank = -360 })
	ok(not c.dead and c.y > Rescue.SKIM - 2 and c.y <= Rescue.SKIM, "cranking hard back over the sea: the copter skims the waves, never drowns")
end

-- ---------------------------------------------------------------- touchdowns
do
	local R = fresh()
	local isl = R.S.islands[1]
	place(R, isl.x + 60, Rescue.GROUND - 60)
	R.cop.ty = Rescue.GROUND
	local got = run(R, 90, {})
	ok(got.land == 1 and R.feathers == 1 and R.score == Rescue.PTS.feather, "a soft hand: a feather landing, +50")
	run(R, 3, { crank = 20 })
	run(R, 30, { crank = -4 })
	ok(R.cop.landed and R.score == Rescue.PTS.feather, "a hop on the spot earns nothing")
	R = fresh()
	place(R, isl.x + 60, Rescue.GROUND - 60)
	R.cop.ty = Rescue.SEA + 30
	local hp = R.cop.hp
	got = run(R, 20, {})
	ok((got.hard or 0) >= 1 and R.cop.hp == hp - 1 and not R.cop.landed, "a fast hand: a hard landing costs a plate and bounces")
	R = fresh()
	place(R, isl.x, Rescue.GROUND - 70)
	R.cop.ty = Rescue.GROUND
	got = run(R, 40, {})
	ok((got.roof or 0) >= 1 and not R.cop.landed, "the stockade roof is no landing spot")
	R = fresh()
	place(R, isl.x0 - 2, Rescue.GROUND - 30)
	R.cop.ty = Rescue.SEA + 20
	got = run(R, 30, {})
	ok((got.roof or 0) >= 1 and not R.cop.landed and not R.cop.dead, "the shore slope is no landing spot either: a bump")
	R = fresh()
	local m = { x = 300, y0 = 120, y = 120, ph = 0, alive = true }
	R.S.mines = { m }
	place(R, 300, 131)
	R.cop.hp, R.cop.seats = 1, 3
	got = run(R, 3, {})
	ok(got.crash == 1 and R.lost == 3 and R.cop.dead, "the last plate gone: the copter goes down with its passengers")
	run(R, 90, {})
	ok(R.lives == 2 and not R.cop.dead and R.cop.landed == "pad", "the next copter waits on the pad")
end

-- ---------------------------------------------------------------- the rescue
do
	local R = fresh()
	local isl = R.S.islands[1]
	-- a bomb from straight above opens the stockade
	place(R, isl.x, 120)
	local got = run(R, 1, { b = true })
	ok(got.bomb == 1 and #R.bombs == 1, "B drops a bomb")
	got = run(R, 40, {})
	ok(got.open == 1 and isl.open, "a bomb on the stockade breaks it open")
	ok(R.lost == 0, "the castaways inside survive the blast that frees them")
	run(R, 30 * 3, {})
	ok(isl.inside == 0 and #R.people == isl.n, "they come out one by one")
	-- land beside the stockade, softly, away from them
	local spot = isl.x + 60
	for _, p in ipairs(R.people) do p.x = isl.x - 40 end
	place(R, spot, Rescue.GROUND - 30)
	R.cop.ty = Rescue.GROUND + 4
	got = run(R, 30 * 6, {})
	ok(got.land == 1, "lands beside the stockade")
	ok(R.cop.seats == isl.n and (got.board or 0) == isl.n, "every castaway on the island climbs in")
	-- fly home and unload
	place(R, 100, Rescue.PAD_Y - 30)
	R.cop.ty = Rescue.PAD_Y + 3
	R.cop.hp = 1
	got = run(R, 30 * 6, {})
	ok(R.cop.seats == 0 and R.saved == isl.n and got.saved == isl.n, "at the pad they walk into the lighthouse: saved")
	ok(R.cop.hp == Rescue.HP and (got.repair or 0) == 2, "the pad mends the airframe")
	ok(R.score >= isl.n * Rescue.PTS.saved, "a point for each saved")
end

do
	-- crush: landing on a castaway
	local R = fresh()
	local isl = R.S.islands[1]
	isl.open, isl.inside = true, 0
	R.people = { { x = isl.x + 60, isl = isl, state = "mill", dir = 0, t = 99, wave = 0, step = 0 } }
	place(R, isl.x + 60, Rescue.GROUND - 2)
	R.cop.vy, R.cop.ty = 60, Rescue.GROUND + 8
	local got = run(R, 20, {})
	ok(got.lost == 1 and R.lost == 1, "coming down fast on a castaway loses him")
	R = fresh()
	isl = R.S.islands[1]
	isl.open, isl.inside = true, 0
	R.people = { { x = isl.x + 60, isl = isl, state = "mill", dir = 0, t = 99, wave = 0, step = 0 } }
	place(R, isl.x + 60, Rescue.GROUND - 3)
	R.cop.vy, R.cop.ty = 20, Rescue.GROUND
	got = run(R, 20, {})
	ok((got.lost or 0) == 0 and R.cop.landed, "a feather landing: he steps aside")
	R = fresh()
	place(R, isl.x + 60, 120)
	R.cop.ty = 120
	run(R, 30, { crank = -360 })
	ok(R.cop.ty <= Rescue.GROUND + 12, "over land the lever stops 12 px under the sand")
	R = fresh()
	isl = R.S.islands[1]
	isl.open, isl.inside = true, 0
	R.people = { { x = isl.x + 60, isl = isl, state = "mill", dir = 0, t = 99, wave = 0, step = 0 } }
	R.zbombs = R.zbombs or {}
	-- they scatter from under a slow descent
	R = fresh()
	isl = R.S.islands[1]
	isl.open, isl.inside = true, 0
	R.people = { { x = isl.x + 60, isl = isl, state = "mill", dir = 0, t = 99, wave = 0, step = 0 } }
	place(R, isl.x + 60, Rescue.GROUND - 60)
	R.cop.ty = Rescue.GROUND - 20
	run(R, 30, {})
	R.cop.ty = Rescue.GROUND + 3
	got = run(R, 60, {})
	ok(R.lost == 0 and got.land == 1, "a gentle descent gives them time to scatter")
	-- full cabin
	R = fresh()
	isl = R.S.islands[2]
	isl.open, isl.inside = true, 0
	R.people = {}
	for k = 1, 10 do R.people[k] = { x = isl.x - 50 + k * 3, isl = isl, state = "mill", dir = 0, t = 99, wave = 0, step = 0 } end
	place(R, isl.x + 60, Rescue.GROUND - 1)
	R.cop.ty = Rescue.GROUND + 1
	got = run(R, 30 * 8, {})
	ok(R.cop.seats == Rescue.SEATS and got.full == 1 and #R.people == 2, "eight seats: the rest wait for the next trip")
	-- a bomb on castaways kills them
	R = fresh()
	isl = R.S.islands[1]
	isl.open, isl.inside = true, 0
	R.people = { { x = isl.x + 60, isl = isl, state = "mill", dir = 0, t = 99, wave = 0, step = 0 } }
	place(R, isl.x + 60, 110)
	run(R, 1, { b = true })
	got = run(R, 40, {})
	ok(R.lost == 1, "a bomb dropped on a castaway kills him")
	-- no bombs while landed
	place(R, isl.x + 60, Rescue.GROUND)
	R.cop.landed, R.cop.landI = "island", 1
	got = run(R, 1, { b = true })
	ok(not got.bomb and got.noBomb == 1, "no bombs from the ground")
end

-- ---------------------------------------------------------------- the enemy
do
	local R = Rescue.new("A", 3, 3)
	run(R, 20, { a = true })
	-- home waters are safe
	local got = run(R, 30 * 10, {})
	ok(not got.flak and not got.gyro, "nobody fires at the copter on its pad")
	-- out in the isles the boats find you
	place(R, R.boats[1].x, 120)
	got = run(R, 30 * 8, function() R.cop.grace = 9 return {} end)
	ok((got.flak or 0) >= 1 and (got.burst or 0) >= 1, "gunboats lob flak at a copter in range")
	-- a gyro pass, shot down by the gun
	R = Rescue.new("A", 3, 2)
	run(R, 20, { a = true })
	R.boats = {}
	place(R, 700, 120)
	R.gyroT = 0.01
	got = run(R, 2, {})
	ok(got.gyro == 1 and #R.gyros == 1, "an autogyro comes in")
	local g = R.gyros[1]
	R.cop.face = g.x > R.cop.x and 1 or -1
	g.y = R.cop.y - 11
	got = run(R, 60, function() R.cop.grace = 9 g.y = R.cop.y - 11 return { a = true } end)
	ok((got.boom or 0) >= 1 and not g.alive and R.kills >= 1, "the gun brings it down")
	-- mines hurt on touch, die to the gun
	R = Rescue.new("A", 3, 2)
	run(R, 20, { a = true })
	R.boats, R.gyroT = {}, nil
	local m = R.S.mines[1]
	place(R, m.x, m.y + 11)
	local hp = R.cop.hp
	got = run(R, 2, {})
	ok(R.cop.hp == hp - 1 and not m.alive, "flying into a kite mine costs a plate")
	-- a hit then a short shield
	got = run(R, 1, {})
	-- the airship
	R = Rescue.new("A", 3, 5)
	run(R, 20, { a = true })
	R.boats, R.gyroT = {}, nil
	R.zepT = 0.01
	got = run(R, 2, {})
	ok(got.zeppelin == 1 and R.zep and R.zep.alive, "the airship comes over in sortie 5")
	R.zep.x = 900
	place(R, 800, R.zep.y + 11)
	R.cop.face = 1
	local hits = 0
	got = run(R, 30 * 12, function() R.cop.grace = 9 R.cop.x = 800 R.cop.y = R.zep and R.zep.y + 11 or R.cop.y R.cop.ty = R.cop.y return { a = true } end)
	ok(got.zepDown == 1 and (got.zepHit or 0) >= Rescue.dials(5).zepHp - 1, "enough gunfire brings the airship down")
end

-- ---------------------------------------------------------------- sortie end
do
	local R = fresh()
	R.saved = R.S.total - 1
	for _, isl in ipairs(R.S.islands) do isl.inside, isl.open = 0, true end
	R.cop.seats = 1
	local got = run(R, 30 * 3, {})
	ok(got.tally == 1 and R.phase == "tally", "the last castaway home ends the sortie")
	ok(R.tally.perfect and R.score >= Rescue.PTS.perfect, "nobody lost: the bonus")
	got = run(R, 30 * 4, {})
	ok(R.tally.beat == 5, "the tally plays its five beats")
	got = run(R, 1, { a = true })
	ok(R.sortie == 2 and R.phase == "card" and got.sortie == 1, "then the next sortie's card")
end

-- ---------------------------------------------------------------- extra lives
do
	local R = fresh()
	local lives = R.lives
	place(R, 300, 120)
	R.score = 9990
	R.S.mines[1] = nil
	local evs = {}
	R.people = { { x = 60, state = "home", face = -1, step = 0, wave = 0 } }
	R.saved = 0
	local got = run(R, 30 * 2, {})
	ok(R.lives == lives + 1 and got.extra == 1, "an extra copter at 10,000")
end

-- ---------------------------------------------------------------- the pilot soak
do
	local function soak(skill, seed, minutes)
		local R = Rescue.new("A", seed)
		local P = { skill = skill, seed = seed }
		local quiet, frames, best = 0, 0, 1
		local stuck = false
		while frames < 30 * 60 * minutes and not R.over do
			local evs = Rescue.tick(R, Pilot.input(R, P), DT)
			local moved = false
			for _, e in ipairs(evs) do
				if e.kind == "saved" or e.kind == "lost" or e.kind == "tally" or e.kind == "crash" or e.kind == "ditch" or e.kind == "board" or e.kind == "go" then moved = true end
			end
			quiet = moved and 0 or quiet + 1
			if quiet > 30 * 90 then stuck = true break end
			frames = frames + 1
			best = math.max(best, R.sortie)
		end
		return R, stuck, best, frames
	end
	local deaths, maxBest, stuckAny = 0, 0, false
	for _, skill in ipairs({ 1, 0.8, 0.5 }) do
		for seed = 1, 3 do
			local R, stuck, best, frames = soak(skill, seed, 40)
			if stuck then
				stuckAny = true
				print(("  STUCK skill %.1f seed %d at sortie %d phase %s x %.0f y %.0f seats %d saved %d lost %d of %d"):format(
					skill, seed, R.sortie, R.phase, R.cop.x, R.cop.y, R.cop.seats, R.saved, R.lost, R.S.total))
			end
			if R.over then deaths = deaths + 1 end
			maxBest = math.max(maxBest, best)
		end
	end
	ok(not stuckAny, "no pilot ever goes 90 s without progress")
	ok(deaths == 9, "the isles eventually down every pilot (" .. deaths .. "/9)")
	ok(maxBest >= 3, "a good pilot gets past sortie 2 (best " .. maxBest .. ")")
end

-- crank out: the d-pad's up and down fire, and no longer work the lever
do
	local R = fresh()
	place(R, 300, 120)
	R.cop.ty = 120
	local got = run(R, 1, { docked = false, crank = 0, downP = true, down = true })
	ok(#R.bombs == 1, "crank out: d-pad down drops a bomb")
	run(R, 10, { docked = false, crank = 0, up = true, upP = false })
	ok(#R.bullets >= 1 and math.abs(R.cop.ty - 120) < 1, "crank out: d-pad up fires, the lever stays put")
end
print(("%d passed, %d failed"):format(passes, fails))
os.exit(fails == 0 and 0 or 1)
