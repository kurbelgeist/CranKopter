-- pilot.lua: a rescue pilot that flies like a person. Plain Lua. It drives the
-- attract demo and the test soaks. Pilot.input(R, P) -> input table, where P
-- is the pilot's own state ({ skill = 0..1, seed = n }).

Pilot = {}

local function rnd(P)
	-- (integers only: Playdate numbers are 32-bit, and "% 2^31" makes a float there)
	P.s = ((P.s or P.seed or 1) * 1103515245 + 12345) & 0x7fffffff
	return (P.s >> 7) / 16777216
end

local function clamp(v, a, b) return v < a and a or (v > b and b or v) end

-- the landing spot beside a stockade, clear of castaways
local function landingSpot(R, isl)
	local c = R.cop
	local best, bd
	for _, off in ipairs({ 48, 60, 72 }) do
		for _, side in ipairs({ -1, 1 }) do
			local x = isl.x + side * off
			if x > isl.x0 + 26 and x < isl.x1 - 26 and not (isl.gun and math.abs(x - isl.gun.x) < 24) then
				local clear = true
				for _, p in ipairs(R.people) do
					if p.isl == isl and math.abs(p.x - x) < 22 then clear = false end
				end
				local d = math.abs(x - c.x) + (clear and 0 or 400)
				if not bd or d < bd then best, bd = x, d end
			end
		end
	end
	return best or isl.x + 50
end

local function busy(R, isl)
	if isl.inside > 0 then return true end
	for _, p in ipairs(R.people) do if p.isl == isl and p.state == "mill" then return true end end
	return false
end

local function target(R)
	local c = R.cop
	local best, bd
	for _, isl in ipairs(R.S.islands) do
		if busy(R, isl) then
			local d = math.abs(isl.x - c.x)
			if not bd or d < bd then best, bd = isl, d end
		end
	end
	return best
end

function Pilot.input(R, P)
	local inp = { crank = 0 }
	P.t = (P.t or 0) + 1 / 30
	local skill = P.skill or 0.8
	if R.over then inp.a = R.overT > 2.5 return inp end
	if R.phase == "card" then inp.a = R.phaseT > 1.2 return inp end
	if R.phase == "tally" then inp.a = R.phaseT > 3.6 return inp end
	local c = R.cop
	if c.dead then return inp end
	local gain = Rescue.PRESETS[R.preset].gain

	local waiting = Rescue.waiting(R)
	local goHome = c.seats >= Rescue.SEATS or (c.seats > 0 and waiting == 0) or (c.hp <= 1 and (c.seats > 0 or waiting > 0))
	local cruise = 118
	local tx, wantY, landX, isl
	local mode = "cruise"
	if c.landed == "pad" then
		if c.seats > 0 or c.hp < Rescue.HP or waiting == 0 then mode = "wait" end
		if waiting > 0 and c.seats == 0 and c.hp >= Rescue.HP then mode = "go" end
	end
	if c.landed == "island" then
		local here = R.S.islands[c.landI]
		if c.seats < Rescue.SEATS and busy(R, here) and not goHome then mode = "wait" end
	end

	if mode ~= "wait" then
		if goHome then
			landX = (Rescue.PAD_X0 + Rescue.PAD_X1) / 2 + 6
			tx = landX
		else
			isl = target(R)
			if isl then
				if not isl.open then
					tx = isl.x
				else
					landX = landingSpot(R, isl)
					tx = landX
				end
			else
				tx = c.x
			end
		end
	end

	-- threats: mines in the way, flak about to burst near us
	local cy = c.y - 11
	for _, m in ipairs(R.S.mines) do
		if m.alive and math.abs(m.x - c.x) < 90 and math.abs(cruise - 11 - m.y) < 34 then
			cruise = m.y > 110 and m.y - 40 or m.y + 52
		end
	end
	P.dodge = math.max(0, (P.dodge or 0) - 1 / 30)
	for _, s in ipairs(R.shells) do
		local bx, by = s.x + s.vx * s.fuse, s.y + s.vy * s.fuse
		if math.abs(bx - c.x) < 34 and math.abs(by - cy) < 30 and (P.dodge or 0) <= 0 and rnd(P) < skill then
			P.dodgeY = by > cy and -46 or 46
			P.dodge = 0.7
		end
	end
	if (P.dodge or 0) > 0 and not landX then cruise = cruise + (P.dodgeY or 0) end
	cruise = clamp(cruise, Rescue.CEIL + 6, 160)

	-- a gyro on our side and in front: meet its height and fire
	for _, g in ipairs(R.gyros) do
		if g.alive and (g.x - c.x) * c.face > 0 and math.abs(g.x - c.x) < 240 then
			if math.abs(g.y - cy) < 12 then inp.aHeld = true inp.a = rnd(P) < 0.5 end
			if not landX or math.abs(c.x - (landX or 0)) > 60 then cruise = clamp(g.y + 11, Rescue.CEIL + 6, 160) end
		end
	end
	-- a mine in front at our height: shoot it
	for _, m in ipairs(R.S.mines) do
		if m.alive and (m.x - c.x) * c.face > 0 and math.abs(m.x - c.x) < 200 and math.abs(m.y - cy) < 7 then inp.aHeld = true end
	end
	if R.zep and R.zep.alive and math.abs(R.zep.y - cy) < 10 and (R.zep.x - c.x) * c.face > 0 then inp.aHeld = true end

	-- the stick
	if mode == "wait" then
		wantY = c.y
	else
		if not tx then tx = c.x end
		local dx = tx - c.x
		local want = clamp(dx * 1.6, -150, 150)
		if landX and math.abs(dx) < 50 then want = clamp(dx * 2.2, -60, 60) end
		if want > c.vx + 12 then inp.right = true elseif want < c.vx - 12 then inp.left = true end
		wantY = cruise
		if landX then
			local kind, gy = Rescue.ground(R, landX)
			if math.abs(dx) < 8 and math.abs(c.vx) < 25 then
				-- descend: quick, then gentle near the ground
				local sloppy = (1 - skill) * 14
				if c.y < gy - 34 then wantY = c.y + 22 else wantY = math.min(gy + 2, c.y + 6 + sloppy) end
			elseif math.abs(dx) < 70 then
				wantY = math.min(cruise, gy - 46)
			end
			if c.landed and mode ~= "wait" and math.abs(dx) > 8 then wantY = c.y - 40 end
		end
		if c.landed and mode ~= "wait" and not landX then wantY = c.y - 40 end
		if c.landed == "pad" and mode == "go" then wantY = c.y - 40 end
		-- bombing run: a closed stockade or a boat under our bomb's path
		if isl and not isl.open and not goHome then
			local fall = (isl.gy - Rescue.STOCK_H) - c.y
			if fall > 0 then
				local t = math.sqrt(2 * fall / 420)
				local hitX = c.x + c.vx * 0.9 * t
				if math.abs(hitX - isl.x) < 7 and #R.bombs == 0 then inp.b = true end
			end
		end
		for _, b in ipairs(R.boats) do
			if b.alive and #R.bombs == 0 and not landX then
				local t = math.sqrt(2 * math.max(1, Rescue.SEA - c.y) / 420)
				if math.abs(c.x + c.vx * 0.9 * t - b.x) < 10 then inp.b = true end
			end
		end
	end

	-- the lever: turn the crank toward the height we want, at a human rate
	local dTy = c.ty - wantY
	local deg = dTy / gain
	local maxDeg = 14 + 16 * skill
	inp.crank = clamp(deg, -maxDeg, maxDeg)
	return inp
end

return Pilot
