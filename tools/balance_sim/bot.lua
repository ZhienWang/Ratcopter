-- Player bot and round runner for sim.py. See sim.py for usage.
-- Player bot: real gravity/flap, ~125ms reaction lag, noisy flap threshold,
-- anticipates its own fall. Chases food when no pipe is close.
local H = __H
local function lane_target(lane)
  local best, bd = nil, math.huge
  for _, p in ipairs(lane.pipes) do
    local d = p.simX - H.BX
    if d > -p.halfW and d < bd then bd, best = d, p end
  end
  local ty = H.LANE_H * 0.42
  if best then ty = H.aim(best) end
  -- go for food if it is ahead and comes before the next pipe
  local food, fd = nil, math.huge
  for _, d in ipairs(lane.cheese) do
    local dx = d.simX - H.BX
    if dx > -5 and dx < fd and (not best or d.simX < best.simX - best.halfW) then fd, food = dx, d end
  end
  if food and fd < 260 then ty = food.y end
  return ty
end
local hist = {}
local function bot_tick(lane)
  if not lane.alive then return end
  local lag = 5 -- ticks of reaction lag
  hist[#hist + 1] = { y = lane.bird.y, v = lane.velocityY, t = lane_target(lane) }
  if #hist <= lag then return end
  local s = table.remove(hist, 1)
  local look = 0.16
  local py = s.y + s.v * look + 0.5 * 1500 * look * look
  local noise = (math.random() - 0.5) * 24
  if py > s.t + 8 + noise and s.v > -150 then H.flap(lane) end
end

function run_rounds(n)
  local m = H.match
  local stats = { rounds = 0, time = 0, pPipes = 0, aPipes = 0, pEat = 0, aEat = 0,
    youOut = 0, aiOut = 0, both = 0, pSent = 0, aSent = 0, firstPipeT = 0, firstN = 0 }
  for r = 1, n do
    m.phase = "matchover"
    H.start()
    hist = {}
    local P, A = H.P, H.A
    local pd0, ad0 = 0, 0
    local seenFirst = false
    local t = 0
    local seenP, seenA, fP, fA = {}, {}, 0, 0
    while m.phase == "playing" and t < 600 do
      bot_tick(P)
      H.gameLoop()
      t = t + 0.025
      for _, p in ipairs(P.pipes) do if not seenP[p] then seenP[p] = true; fP = fP + 1 end end
      for _, p in ipairs(A.pipes) do if not seenA[p] then seenA[p] = true; fA = fA + 1 end end
      if not seenFirst and (#P.pipes + #A.pipes) > 0 then seenFirst = true; stats.firstPipeT = stats.firstPipeT + t; stats.firstN = stats.firstN + 1 end
    end
    stats.rounds = stats.rounds + 1
    stats.fP = (stats.fP or 0) + fP; stats.fA = (stats.fA or 0) + fA
    stats.time = stats.time + t
    stats.pPipes = stats.pPipes + P.score
    stats.aPipes = stats.aPipes + A.score
    stats.pEat = stats.pEat + (P.eaten or 0)
    stats.aEat = stats.aEat + (A.eaten or 0)
    if m.eliminated == "you" then stats.youOut = stats.youOut + 1
    elseif m.eliminated == "ai" then stats.aiOut = stats.aiOut + 1 else stats.both = stats.both + 1 end
  end
  local s = stats
  return string.format("rounds=%d avgRound=%.1fs  you passed %.1f pipes/round, AI %.1f | eaten you %.1f AI %.1f per round | out: you %d%% AI %d%% both %d%% | first pipe at %.1fs | pipes sent at you %.1f, at AI %.1f",
    s.rounds, s.time / s.rounds, s.pPipes / s.rounds, s.aPipes / s.rounds, s.pEat / s.rounds, s.aEat / s.rounds,
    math.floor(100 * s.youOut / s.rounds), math.floor(100 * s.aiOut / s.rounds), math.floor(100 * s.both / s.rounds),
    s.firstN > 0 and s.firstPipeT / s.firstN or -1, s.fP / s.rounds, s.fA / s.rounds)
end
