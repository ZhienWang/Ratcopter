-- ============================================================
-- Ratcopter: Sewer Race
-- Two side-by-side lanes (you on the left, an AI companion on the
-- right with horizontally-flipped artwork). Neither lane spawns pipes on
-- its own: every pipe on your screen was earned by the AI collecting a
-- coin, and every pipe on the AI's screen was earned by you.
-- A match is best of 3 on elimination alone: a round goes to whoever is
-- still flying when the other crashes (a double crash counts for nobody and
-- is replayed), and the first to 2 rounds takes it. Points are not part of
-- the result; they are tallied and shown at the end just for fun.
-- Matches are stages on a world tour -- eight
-- cities picked from a map, each harder than the last -- and winning one
-- unlocks the next (see STAGE).
-- ============================================================

-- Everything below runs inside main(), deferred by one frame via
-- timer.performWithDelay(1, main) at the bottom of this file. On HTML5,
-- display.actualContentWidth/Height (and screenOriginX/Y) can still reflect
-- a transient pre-layout value on the very first frame the Lua chunk
-- executes, before the browser/canvas has settled on its final size; a
-- Solar2D forum PSA on zoomEven + HTML5 resize specifically flags this.
-- Building the whole layout one frame later reads the settled values
-- instead, so the game actually fills the real window instead of being
-- shrink-wrapped to whatever size was reported a frame too early.
local function main()

math.randomseed(os.time())

-- ---------- Stages: a world tour ----------
-- Eight cities on a route east around the world, played in order. Each stage
-- is one full match against the AI; winning it unlocks the next city on the
-- map. A stage sets the look -- background and ground strip from
-- tools/make_stages.py, which pipe skins turn up, and which skin the ground
-- obstacles wear (`kit`, the old sewer/surface theme key) -- and the
-- difficulty, as multipliers over the gameSetting.csv values:
--
--   gap     the pipe opening (GAP_HALF_H after the round's own ramp)
--   ramp    how fast the round's difficulty clock runs, so later stages
--           reach two-pipe columns, tightening and the newer pipes sooner
--   hazard  the chance of clamps, breathers, drifters, shaped tips and
--           ground obstacles (each capped at 1)
--   speed   scroll speed
--   aiLoss  the AI's per-5-pipes chance to crash, as {min, max}: the lower
--           it is, the longer the AI survives and the harder it is to outscore
--
-- Rome and Cairo sit closest to the game as it was tuned before stages
-- existed (every multiplier near 1, the AI's old 15-30% handicap).
--
-- Pipes are drawn as two jaws rather than one image with a hole in it, so
-- the opening between them can be moved while the pipe is in flight -- which
-- is what a clamp pipe does. `pipes` lists art stems; the file for one jaw is
-- jaw_<skin>_<shape>.png. Each city has its own skin, city_<key>, painted in a
-- material that suits it by tools/make_ai_art.py on the outlines from
-- tools/make_pipe_shapes.py (whose original sewer skins are no longer used).
--
-- lat/lon place the city on the stage-select map (STAGE.mapXY), and
-- labelUp says whether its name goes above or below the node, chosen by hand
-- so neighbouring labels do not collide.
--
-- Everything stage-related lives in this one table rather than in locals of
-- its own; see the note on JAW about the 200-local ceiling on main().
local STAGE = {
  list = {
    { key = "newyork", name = "NEW YORK", country = "USA", lat = 40.7, lon = -74.0, labelUp = true,
      kit = "sewer", pipes = { "city_newyork" },
      gap = 1.15, ramp = 1.0, hazard = 0.4, speed = 1.00, aiLoss = { 0.30, 0.45 } },
    { key = "rio", name = "RIO DE JANEIRO", country = "BRAZIL", lat = -22.9, lon = -43.2, labelUp = false,
      kit = "surface", pipes = { "city_rio" },
      gap = 1.10, ramp = 1.1, hazard = 0.55, speed = 1.02, aiLoss = { 0.26, 0.40 } },
    { key = "paris", name = "PARIS", country = "FRANCE", lat = 48.9, lon = 2.35, labelUp = true,
      kit = "sewer", pipes = { "city_paris" },
      gap = 1.05, ramp = 1.2, hazard = 0.7, speed = 1.04, aiLoss = { 0.22, 0.36 } },
    { key = "rome", name = "ROME", country = "ITALY", lat = 41.9, lon = 12.5, labelUp = false,
      kit = "sewer", pipes = { "city_rome" },
      gap = 1.0, ramp = 1.3, hazard = 0.85, speed = 1.06, aiLoss = { 0.18, 0.32 } },
    { key = "cairo", name = "CAIRO", country = "EGYPT", lat = 30.0, lon = 31.2, labelUp = false,
      kit = "surface", pipes = { "city_cairo" },
      gap = 1.0, ramp = 1.45, hazard = 1.0, speed = 1.08, aiLoss = { 0.15, 0.28 } },
    { key = "agra", name = "AGRA", country = "INDIA", lat = 27.2, lon = 78.0, labelUp = true,
      kit = "surface", pipes = { "city_agra" },
      gap = 0.97, ramp = 1.6, hazard = 1.15, speed = 1.10, aiLoss = { 0.12, 0.24 } },
    { key = "tokyo", name = "TOKYO", country = "JAPAN", lat = 35.7, lon = 139.7, labelUp = true,
      kit = "sewer", pipes = { "city_tokyo" },
      gap = 0.94, ramp = 1.8, hazard = 1.3, speed = 1.13, aiLoss = { 0.09, 0.20 } },
    { key = "sydney", name = "SYDNEY", country = "AUSTRALIA", lat = -33.9, lon = 151.2, labelUp = false,
      kit = "sewer", pipes = { "city_sydney" },
      gap = 0.9, ramp = 2.0, hazard = 1.5, speed = 1.16, aiLoss = { 0.06, 0.15 } },
  },
  current = 1,   -- the stage being played, or selected on the map
  unlocked = 1,  -- first stage not yet cleared (#list + 1 once all are); saved in progress.txt
}
for _, s in ipairs(STAGE.list) do
  s.background = "Assets/stage_" .. s.key .. "_bg.png"
  s.land = "Assets/stage_" .. s.key .. "_land.png"
end

STAGE.cur = function()
  return STAGE.list[STAGE.current]
end

-- A gameSetting.csv chance scaled by the stage's hazard level.
STAGE.chance = function(c)
  return math.min(1, c * STAGE.cur().hazard)
end

-- ---------- Pilots ----------
-- Five ratcopter pilots, picked on the select screen before the map. They
-- share one physics model and differ only in what a tap does (CHAR.flap,
-- next to flapLane) and how hard gravity pulls (CHAR.gravity):
--
--   flap     the tap's upward kick, as a multiple of FLAP_VY
--   gravity  multiple of GRAVITY
--   double   ZIPPY: a 2nd tap inside `window` ms kicks this much instead
--   hover    MIMI: seconds after a tap that gravity is cut to hoverGravity
--   combo    VOLT: this many taps, each inside `window` ms of the last,
--            fire a free mini-dash of comboDash x DASH_DISTANCE
--   slam     TANK: a 2nd tap inside `window` ms dives at this speed
--
-- Only the player flies by these rules. The AI keeps its own autopilot
-- (updateAI owns its velocity outright) and just wears the rival's colours:
-- each city has its own rival, the next pilot along from yours.
-- `sheet` is painted from bird.png frame 1 by tools/make_ai_art.py, so all of
-- them share bird.png's 4-frame layout and tilt; portraits come from
-- tools/make_ai_art.py. Kept in one table for the 200-local ceiling (JAW).
local CHAR = {
  list = {
    { key = "rufus", name = "RUFUS", sheet = "Assets/char_rufus.png", color = { 0.95, 0.6, 0.25 },
      ability = "STEADY FLAP", desc = "The original. Every tap is the same clean, even lift -- no tricks, no surprises.",
      flap = 1, gravity = 1 },
    { key = "zippy", name = "ZIPPY", sheet = "Assets/char_zippy.png", color = { 0.3, 0.6, 1 },
      ability = "DOUBLE-TAP BOOST", desc = "Tap twice, fast, for a big burst upward. Single taps lift a little less.",
      flap = 0.88, gravity = 1, double = 1.45, window = 250 },
    { key = "mimi", name = "MIMI", sheet = "Assets/char_mimi.png", color = { 1, 0.5, 0.75 },
      ability = "HOVER TAP", desc = "Each tap is a soft lift that hangs in the air for a moment before she drops.",
      flap = 0.7, gravity = 0.95, hover = 0.25, hoverGravity = 0.45 },
    { key = "volt", name = "VOLT", sheet = "Assets/char_volt.png", color = { 1, 0.92, 0.2 },
      ability = "COMBO DASH", desc = "Keep a quick rhythm: every 5th tap in a row zaps a free mini-dash forward.",
      flap = 1, gravity = 1, combo = 5, window = 380, comboDash = 0.4 },
    { key = "tank", name = "TANK", sheet = "Assets/char_tank.png", color = { 0.65, 0.68, 0.72 },
      ability = "SLAM TAP", desc = "Heavy and strong. A lightning-fast double tap slams him straight down.",
      flap = 1.12, gravity = 1.18, slam = 620, window = 170 },
  },
  current = 1, -- the player's pilot
  rival = 2,   -- the AI's, set per city by CHAR.rivalFor
}
CHAR.cur = function() return CHAR.list[CHAR.current] end
CHAR.portrait = function(i) return "Assets/portrait_" .. CHAR.list[i].key .. ".png" end

-- Each city's rival: walks through the other four pilots in turn.
CHAR.rivalFor = function(stageIndex)
  local others = {}
  for i = 1, #CHAR.list do
    if i ~= CHAR.current then others[#others + 1] = i end
  end
  return others[(stageIndex - 1) % #others + 1]
end

-- A pilot's flying sprite; every sheet has bird.png's frame layout.
CHAR.newSprite = function(parent, i, loop)
  local sheet = graphics.newImageSheet(CHAR.list[i].sheet, {
    width = 280, height = 200, numFrames = 4,
    sheetContentWidth = 1120, sheetContentHeight = 200,
  })
  local seq = { name = "walking", start = 1, count = 3, time = 300, loopCount = loop and 0 or 2, loopDirection = "forward" }
  return display.newSprite(parent, sheet, seq)
end

local function randomPipeSkin()
  local skins = STAGE.cur().pipes
  return skins[math.random(#skins)]
end

local function jawImage(skin, shape)
  return "Assets/jaw_" .. skin .. "_" .. shape .. ".png"
end

-- ---------- Sounds ----------
local dieSound, hitSound, pointSound, swooshingSound, wingSound, boomSound

-- The coin-launch sound gets a channel to itself. Every other audio.play in
-- this file auto-allocates a channel, and reserving channel 1 keeps those
-- allocations away from it -- which buys two things: the softer volume set
-- here applies to the coin alone instead of bleeding into the flap/point/hit
-- effects, and every pickup can retrigger this one channel so the sound
-- repeats on each coin earned rather than the second one landing on top of
-- a copy still playing.
local COIN_SOUND_CHANNEL = 1
local COIN_SOUND_VOLUME = 0.3 -- against 1.0 for everything else

-- ---------- 16-bit music and effects ----------
-- From tools/make_audio.py (ImageGenFarm's ACE-Step and AudioLDM2), all MP3:
-- the browser build could not decode the old .caf/.aif effects, so the flap,
-- point, hit and dash used to be silent there. Channel 2 is the music's own,
-- reserved next to the coin's channel 1 so effects never cut it off.
-- `track` is what is playing; asking for it again leaves it running, which
-- is how a race theme carries on across the five rounds of a match.
local SND = {
  sfx = {},
  MUSIC_CH = 2,
  MUSIC_VOLUME = 0.42,
  -- each city's race theme, by region
  race = { newyork = "race_americas", rio = "race_americas", paris = "race_europe",
           rome = "race_europe", cairo = "race_europe", agra = "race_asia",
           tokyo = "race_asia", sydney = "race_asia" },
}

SND.play = function(name)
  if SND.sfx[name] then audio.play(SND.sfx[name]) end
end

SND.music = function(name)
  if SND.track == name then return end
  SND.track = name
  audio.stop(SND.MUSIC_CH)
  if SND.stream then
    audio.dispose(SND.stream)
    SND.stream = nil
  end
  if not name then return end
  local jingle = name == "win" or name == "lose"
  SND.stream = audio.loadStream("Sounds/music_" .. name .. ".mp3")
  audio.play(SND.stream, { channel = SND.MUSIC_CH, loops = jingle and 0 or -1, fadein = jingle and 0 or 400 })
end

-- Browsers hold audio back until the page's first click or key, so the
-- menu theme asked for at boot may never have started. Any input re-asks for
-- the current loop if its channel is silent (never for a finished jingle).
SND.kick = function()
  local t = SND.track
  if t and t ~= "win" and t ~= "lose" and not audio.isChannelPlaying(SND.MUSIC_CH) then
    SND.track = nil
    SND.music(t)
  end
end
Runtime:addEventListener("mouse", function(e)
  if e.isPrimaryButtonDown or e.isSecondaryButtonDown then SND.kick() end
  return false
end)
Runtime:addEventListener("key", function(e)
  if e.phase == "down" then SND.kick() end
  return false
end)
Runtime:addEventListener("touch", function(e)
  if e.phase == "began" then SND.kick() end
  return false
end)

local function loadSounds()
  dieSound = audio.loadSound("Sounds/sfx16_crash.mp3")
  hitSound = audio.loadSound("Sounds/sfx16_crash.mp3")
  pointSound = audio.loadSound("Sounds/sfx16_coin.mp3")
  swooshingSound = audio.loadSound("Sounds/sfx16_dash.mp3")
  wingSound = audio.loadSound("Sounds/sfx16_flap.mp3")
  boomSound = audio.loadSound("Sounds/sfx_boom.mp3")
  for _, name in ipairs({ "select", "confirm", "powerup", "slam", "vs", "fly" }) do
    SND.sfx[name] = audio.loadSound("Sounds/sfx16_" .. name .. ".mp3")
  end

  audio.reserveChannels(SND.MUSIC_CH) -- 1 (the coin's) and 2 (music)
  audio.setVolume(COIN_SOUND_VOLUME, { channel = COIN_SOUND_CHANNEL })
  audio.setVolume(SND.MUSIC_VOLUME, { channel = SND.MUSIC_CH })
end

-- Plays the coin-launch sound, restarting it if it's still going. audio.play
-- on a busy channel is refused rather than queued, so without the stop a coin
-- earned while the previous one is still sounding would be silent -- and at
-- the current spawn rate two pickups inside one sound's length is common.
local function playCoinSound()
  audio.stop(COIN_SOUND_CHANNEL)
  audio.play(boomSound, { channel = COIN_SOUND_CHANNEL })
end

-- ---------- Constants (one lane's local coordinate space, 0..LANE_W) ----------
-- The content canvas is 960x540 (16:9); each lane is half that width.
-- Horizontal metrics scale relative to the original 320-wide single-lane
-- design; vertical metrics (gap size, gravity, ground/ceiling) are left
-- alone since they're already computed from the actual canvas height.
--
-- Under "letterbox" scaling, actualContentWidth/Height can exceed the
-- configured 960x540 when the device/browser aspect doesn't match 16:9
-- exactly -- and when that happens, the true visible top-left corner sits
-- at (screenOriginX, screenOriginY), which is negative, NOT (0,0). Every
-- screen position in this file is anchored off SCREEN_LEFT/SCREEN_TOP
-- instead of assuming (0,0) is the corner, so the whole layout stays
-- pinned to the actual visible edges instead of drifting off them.
local SCREEN_LEFT = display.screenOriginX
local SCREEN_TOP = display.screenOriginY
local LANE_GAP = 28
local LANE_W = (display.actualContentWidth - LANE_GAP) / 2
local LANE_SCALE = LANE_W / 320
local LANE_H = display.actualContentHeight

-- Shared with the land strip's own height in buildLaneVisuals (which the
-- land art is built from too), so GROUND_LIMIT can be pinned to a specific
-- depth into that strip instead of a magic number that could drift out of
-- sync with where the ground actually is drawn.
local LAND_HEIGHT_FRACTION = 0.19
local LAND_TOP = LANE_H * (1 - LAND_HEIGHT_FRACTION) -- where the ground art's top edge sits

-- Death triggers halfway down into the ground art rather than right at its
-- surface, so the bird visibly sinks partway into the dirt before losing
-- instead of stopping dead the instant it touches the top edge.
local GROUND_LIMIT = LAND_TOP + (LANE_H - LAND_TOP) / 2
local CEIL_LIMIT = LANE_H * 0.1
local GRAVITY = 1500
local FLAP_VY = -430
local SCROLL_SPEED = 108 * LANE_SCALE
local PIPE_SPACING = 190 * LANE_SCALE
local PIPE_HALF_W = 32 * LANE_SCALE -- 20% narrower than the original 40

-- ---------- Pipe jaw geometry ----------
-- These mirror constants of the same name in tools/make_pipe_shapes.py. They
-- describe art that is already generated, so changing one here without
-- re-running that script puts the hitbox out of step with the picture --
-- unlike the gameSetting.csv values further down, which are read fresh every
-- launch and are safe to tune on their own.
--
-- They are one table rather than three bare locals on purpose: every line of
-- this file lives inside main(), and Lua allows a single function only 200
-- locals. The settings tables further down are grouped for the same reason.
local JAW = {
  -- How tall each jaw image is drawn. It has to outrun the lane from any gap
  -- height (the furthest a jaw ever reaches is about 470px), with room to
  -- spare for a clamp closing on top of that.
  h = 560,
  -- How far past the flat gap edge a shaped tip reaches at its deepest.
  notch = 20,
  -- The pipe art only paints the middle 63% of its own width -- the rest is
  -- transparent margin, and has been since these images were first drawn.
  -- Shape profiles run across that painted body rather than the full hitbox,
  -- so a triangle tapers to a point at the edge of the pipe you can see.
  artHalf = 0.63,
}

-- Shapes, and how deeply each bites into the opening as a fraction of
-- JAW.notch. The wider the tight stretch a shape creates, the shallower it is
-- allowed to bite: a triangle pinches only at the exact centre so it can take
-- the full notch, while a pentagon holds its tight band across the middle 45%
-- and would be brutal at the same depth. Teeth are three small triangles
-- side by side: no deeper than a triangle's point, just three of them to line
-- up with, so they give up a little depth for it.
--
-- Triangle and half-moon tips used to be in this list too. They are ground
-- obstacles now (GROUND, below) -- a brick pyramid and a hump, far wider than
-- a pipe -- and their depths stay here only because the generator's notch
-- profile still describes them.
local SHAPES = {
  list = { "straight", "pentagon", "teeth" },
  depth = { straight = 0, triangle = 1.0, halfmoon = 0.8, pentagon = 0.65, teeth = 0.85 },
  teeth = 3, -- mirrors TEETH in the generator
  -- chance is filled in with the rest of the gameSetting.csv values below,
  -- which are not readable this early in the file
}

-- Depth in px that `shape`'s tip reaches past the flat edge, at -1 <= u <= 1
-- across the painted body. Mirrors notch_at() in the generator script; the
-- two have to agree or the art stops matching what kills you.
local function shapeNotchPx(shape, u)
  local depth = (SHAPES.depth[shape] or 0) * JAW.notch
  if depth <= 0 then return 0 end
  local a = math.abs(u)
  if a >= 1 then return 0 end
  if shape == "triangle" then
    return depth * (1 - a)
  elseif shape == "halfmoon" then
    return depth * math.sqrt(math.max(0, 1 - a * a))
  elseif shape == "pentagon" then
    local flat = 0.45
    if a <= flat then return depth end
    return depth * (1 - (a - flat) / (1 - flat))
  elseif shape == "teeth" then
    -- A sawtooth across -1..1, taken on u rather than a so an odd number of
    -- teeth puts the middle one's point at u = 0, where pipeAim reads the
    -- tightest spot from.
    local t = (u + 1) * SHAPES.teeth / 2
    local f = t - math.floor(t)
    return depth * (1 - math.abs(2 * f - 1))
  end
  return 0
end

-- ---------- Ground obstacles ----------
-- A column's bottom half can be something standing on the ground instead of
-- a pipe: a stepped brick pyramid or a rounded hump. They are much wider than
-- a pipe and are not pipes at all, so they get their own art and their own
-- hitbox rather than a notch cut into a jaw. The art is generated by
-- tools/make_ground_obstacles.py; every number in `pyramid` and `humps`
-- mirrors a constant there and has to agree with it, exactly as JAW does
-- with the pipe generator.
--
-- Sizes are in lane pixels on both axes -- unlike pipes they are not
-- stretched by LANE_SCALE, since bricks drawn at one size and shown at
-- another would stop being square to the grid.
local GROUND = {
  kinds = { "pyramid", "hump" },
  -- Where both stand: a few pixels down into the top of the ground art, so
  -- they read as planted on it rather than hovering on its edge.
  baseY = LAND_TOP + 5,
  -- A pyramid is `rows` courses of bricks, one brick narrower (half a brick
  -- in from each side) per course, with a single brick on top.
  pyramid = { brickW = 28, brickH = 18, rows = { 3, 4, 5, 6 } },
  -- A hump is half an ellipse, w wide and h tall.
  humps = { { w = 150, h = 56 }, { w = 190, h = 74 }, { w = 230, h = 92 } },
  -- How much of the column's usual opening is left between the pipe hanging
  -- above and the obstacle's highest point, as a fraction of it. Set by
  -- simulation so each is about as hard to get past as the narrow pipe tip
  -- it replaced (see the README entry for 2026-09-28).
  open = { pyramid = 0.85, hump = 0.83 },
  -- chance is read from gameSetting.csv further down, with the others
}

-- Height, width and art for one obstacle of `kind` at size index `size`.
GROUND.dims = function(kind, size)
  if kind == "pyramid" then
    local rows = GROUND.pyramid.rows[size]
    return rows * GROUND.pyramid.brickH, rows * GROUND.pyramid.brickW
  end
  local h = GROUND.humps[size]
  return h.h, h.w
end

GROUND.image = function(kind, size, themeKey)
  return "Assets/" .. kind .. "_" .. themeKey .. "_" .. size .. ".png"
end

-- y of the obstacle's surface `dx` pixels either side of its centre, or nil
-- where there is no obstacle at all. This is what kills you, and it is the
-- same outline the art is drawn to.
GROUND.surfaceAt = function(kind, size, dx)
  local a = math.abs(dx)
  if kind == "pyramid" then
    local py = GROUND.pyramid
    local rows = py.rows[size]
    -- course k (0 at the bottom) spans (rows - k) bricks, so the courses
    -- still under this point are those with (rows - k) * brickW / 2 > a
    local courses = math.min(rows, math.ceil(rows - 2 * a / py.brickW))
    if courses <= 0 then return nil end
    return GROUND.baseY - courses * py.brickH
  end
  local h = GROUND.humps[size]
  local r = a / (h.w / 2)
  if r >= 1 then return nil end
  return GROUND.baseY - h.h * math.sqrt(1 - r * r)
end
local BIRD_LOCAL_X = 90 * LANE_SCALE
local PIPE_SPAWN_X = LANE_W + 40
local TICK_DT = 0.025
local WINS_NEEDED = 2 -- best of 3
local AI_DELAY_TICKS = 4 -- 4 * 25ms tick = 100ms reaction lag on the AI's controller

-- Deliberate handicap so the AI doesn't just win every round outright: every
-- 5 pipes it clears, it rolls a fresh chance to lose right there, somewhere
-- in the current stage's aiLoss range (30-45% in New York down to 6-15% in
-- Sydney; see STAGE).
-- A "loss" is just forcing the same death lane.alive=false/rotation=90 state
-- a real collision produces (see updateLane), so it reads the same as any
-- other crash instead of looking like a scripted event. Declared up here
-- (not next to the AI's other tuning constants further down) because
-- updateLane -- which is defined earlier in the file than updateAI -- is
-- what actually applies the roll, and needs these in scope by then.
local AI_LOSS_CHECK_PIPES = 5

-- Right-click dash (player only): a permanent forward skip. The bird's own
-- position never changes -- instead, all of the player's pipes and the
-- scrolling ground advance by an extra DASH_DISTANCE, i.e. the world
-- advances under the bird rather than the bird lunging out and being
-- pulled back to where it started. That extra distance is covered over
-- DASH_TRANSITION_TIME by boosting scroll speed for a few ticks, rather
-- than teleporting all of it in a single instant jump -- once it's covered,
-- scrolling just returns to normal and none of the gained ground is lost.
local DASH_DISTANCE = 150 * LANE_SCALE
local DASH_TRANSITION_TIME = 0.9 -- seconds for the extra distance to play out
local DASH_COOLDOWN = 2.5 -- seconds before another dash is allowed

-- How long the flap input (left click or the flap key) must be held, when
-- "hold to dash" is on, before it fires a dash instead of a flap. The
-- actual value (holdDashDelayMs, below) is adjustable in the keybind menu
-- via a slider between these bounds and persists across sessions.
local HOLD_DASH_DELAY_MIN_MS = 50
local HOLD_DASH_DELAY_MAX_MS = 600
local HOLD_DASH_DELAY_DEFAULT_MS = 200

-- ---------- Game settings (externalized to gameSetting.csv so the pipe
-- gap formula, the pipe-to-pipe spacing and the coin rate can all be tuned
-- without touching code) ----------
-- Sits up here, above every constant that reads it, because the coin spawn
-- rate just below is now the first of them.
-- File format is "setting,value" rows (a header row is skipped since it
-- doesn't parse as a number). A missing file or a missing individual key
-- falls back to the hardcoded default at its own call site, so a malformed
-- CSV can't break the build.
local function loadGameSettings()
  local settings = {}
  local path = system.pathForFile("gameSetting.csv", system.ResourceDirectory)
  local file = path and io.open(path, "r")
  if file then
    for line in file:lines() do
      local key, value = line:match("^%s*([%a_][%w_]*)%s*,%s*(-?[%d%.]+)%s*$")
      if key then
        settings[key] = tonumber(value)
      end
    end
    io.close(file)
  end
  return settings
end

local gameSettings = loadGameSettings()
local function settingOrDefault(key, default)
  local v = gameSettings[key]
  if v == nil then return default end
  return v
end

-- ---------- Coins ----------
-- A pickup that scrolls in from the right exactly like a pipe. Touching one
-- neither gains nor costs the collector any points -- it's an attack
-- instead: COIN_PIPE_DELAY seconds later, one pipe is generated in the
-- OTHER lane (the player collecting a coin puts a pipe on the AI's screen,
-- and vice versa). Since pipes never spawn on their own any more (see
-- "On-demand pipes" below), coins are the only thing that puts an obstacle
-- on either screen. A coin that scrolls past untouched just fizzles.
local DOT_SIZE = 22 * LANE_SCALE
local DOT_HIT_RADIUS = 22 * LANE_SCALE -- generous relative to DOT_SIZE/2 since it's a small target flown past at speed
-- The wait before each coin is rolled uniformly between these two, both
-- tunable in gameSetting.csv. The defaults are the original 3.5-7.0s window
-- divided by 5: with pipes now coming only from coins, the original rate
-- left both lanes near-empty, and even 3x was sparse enough that a round
-- could end 0-0 with barely a pipe to clear.
local DOT_SPAWN_MIN_INTERVAL = settingOrDefault("coin_spawn_interval_min", 0.7)
-- Clamped up to the min rather than trusted as-is: a max below it would
-- make rollNextDotSpawnIn return negative waits and spawn a coin every
-- single tick, which is a silent flood rather than the loud startup error a
-- bad gap_roll_min/max pair produces.
local DOT_SPAWN_MAX_INTERVAL = math.max(DOT_SPAWN_MIN_INTERVAL,
  settingOrDefault("coin_spawn_interval_max", 1.4))
-- How long after a coin is collected the opposing lane's pipe shows up.
-- This doubles as the flight time of the animation below, so the coin lands
-- exactly as the pipe it earned scrolls in.
local COIN_PIPE_DELAY = 1.0 -- seconds

-- The collected coin doesn't just vanish: it's knocked out of its lane and
-- bounces across to the right edge of the OTHER lane -- the point that
-- lane's pipes scroll in from -- so a player can see an obstacle coming and
-- who sent it, the way a Tetris garbage line telegraphs itself before it
-- lands. Both directions animate: your pickup flies right into the AI's
-- lane, the AI's flies left into yours.
local COIN_FLIGHT_HOPS = 3 -- arcs traced on the way across
local COIN_FLIGHT_HOP_HEIGHT = 80 * LANE_SCALE
local COIN_FLIGHT_SPINS = 2 -- full rotations over the trip

-- ---------- Star coins ----------
-- Now and then a coin comes in as a star instead. It sends no pipe; taking
-- it makes the collector invincible for STAR.time seconds -- pipes, flies,
-- the death line and the AI's scripted loss roll all pass it by. Rolled
-- once per coin spawn, so it shares the coin's timing and placement.
local STAR = {
  chance = settingOrDefault("star_coin_chance", 0.06),
  time = settingOrDefault("star_invincible_time", 3),
  blinkFrom = 0.75, -- seconds left when the glow starts blinking as a warning
}

-- ---------- Flies ----------
-- A fly crosses the lane from right to left, faster than the scroll and on
-- a gentle wobble, and touching one kills the bird like a pipe does. Every
-- FLY.every seconds of a round a chance is rolled to send one; the chance
-- starts at FLY.chanceStart and climbs by FLY.chanceStep per roll up to
-- FLY.chanceMax, starting over each round. A fly that comes is sent down
-- both lanes at the same height, so neither side gets an easier one.
local FLY = {
  every = math.max(1, settingOrDefault("fly_roll_interval", 15)),
  chanceStart = settingOrDefault("fly_chance_start", 0.05),
  chanceStep = settingOrDefault("fly_chance_step", 0.05),
  chanceMax = settingOrDefault("fly_chance_max", 0.40),
  speed = 140 * LANE_SCALE, -- its own airspeed, on top of the scroll
  wobble = 18, -- px either side of its line
  wobbleSpeed = 5, -- radians/sec
  hitR = 16 * LANE_SCALE,
  rollIn = 0, -- countdown to the next roll; set when a round starts
  rolls = 0, -- rolls made so far this round
}

-- Sudden death: from sudden_death_at REAL seconds into a round the coins stop
-- (so no new pipes or stars are earned) and flies stream down both lanes, one
-- every sudden_death_fly_every seconds, closing to sudden_death_fly_every_min
-- over sudden_death_ramp seconds. Same heights on both sides, so it is a
-- straight survival duel. The regular fly roll is off while it runs.
FLY.sd = {
  at = settingOrDefault("sudden_death_at", 75),
  every = math.max(0.2, settingOrDefault("sudden_death_fly_every", 1.0)),
  everyMin = math.max(0.2, settingOrDefault("sudden_death_fly_every_min", 0.4)),
  ramp = math.max(1, settingOrDefault("sudden_death_ramp", 15)),
  on = false, -- live this round
  spawnIn = 0,
}

-- Original formula was the literal expression "100 + 20 * math.random(1, 10)"
-- (gaps land on 120, 140, ... 300); each piece is now its own tunable value.
-- ---------- Opening size, shapes and clamps (gameSetting.csv) ----------
-- Half the height of a pipe's opening, before any shape bites into it. Was a
-- hardcoded 50 and is now the reference every other number here is measured
-- against, including the AI's bob.
local GAP_HALF_H = settingOrDefault("pipe_gap_half_height", 50)

-- Chance a pipe gets a shaped tip (triangle/half-moon/pentagon) rather than
-- the flat one pipes have always had. 0 restores the old game exactly.
SHAPES.chance = settingOrDefault("pipe_shaped_chance", 0.35)

-- Chance a column's bottom half is a ground obstacle (pyramid or hump) rather
-- than a pipe. Rolled for any column with something on the bottom that did
-- not become a clamp or a breather, including the one-piece columns of the
-- opening era. The 0.25 default is about the share of columns the triangle
-- and half-moon tips took between them when they were pipe shapes (0.55 of
-- columns shaped, two shapes out of four), and pipe_shaped_chance came down
-- to match, so the two remaining tips turn up about as often as before.
GROUND.chance = settingOrDefault("ground_obstacle_chance", 0.25)

-- Chance a pipe is a clamp instead: flat jaws that squeeze shut as it comes
-- at you. Rolled before the shape roll, and a clamp always keeps flat jaws --
-- a shaped tip on a closing opening stacks two narrowings and can leave
-- nothing to fly through.
local CLAMP = {}
CLAMP.chance = settingOrDefault("clamp_pipe_chance", 0.18)

-- Seconds a clamp takes to close the whole way, counted only while it is on
-- screen so a pipe queued far off to the right does not arrive already shut.
-- The budget it has to fit inside: a pipe is visible for about 3.6s, and
-- reaches the bird about 2.1s in. 2.5s therefore closes slowly and visibly
-- the whole way across, and is about 85% shut at the moment you have to fly
-- through it. Set it past 3.6 and the pipe leaves the lane still closing, so
-- clamp_gap_min stops being reachable at all. Floored well clear of zero: at
-- 0 the division below would blow up.
CLAMP.closeTime = math.max(0.25, settingOrDefault("clamp_close_time", 2.5))

-- What a fully closed clamp leaves open, as a fraction of GAP_HALF_H. Held
-- inside 0.2..1 so a bad value cannot produce a pipe with no opening at all
-- (or one that closes into a wider gap than it started with).
CLAMP.gapMin = math.max(0.2, math.min(1, settingOrDefault("clamp_gap_min", 0.45)))

-- A breather is a clamp that does not stay shut: its flat jaws close and
-- reopen on a steady rhythm the whole way across, so the question is when to
-- go through rather than whether there is room. Rolled only for a two-jaw
-- column that did not become a clamp, and keeps flat jaws for the same reason
-- a clamp does. It is always wide open on the frame it comes on screen, so
-- the first thing you see of one is the gap at its widest.
local BREATHE = {}
BREATHE.chance = settingOrDefault("breathe_pipe_chance", 0.12)
-- Seconds for one full close-and-reopen. Floored so the jaws cannot strobe.
BREATHE.period = math.max(0.5, settingOrDefault("breathe_period", 1.6))
-- How far it closes at the tightest point of each breath, as a fraction of
-- GAP_HALF_H. Looser than CLAMP.gapMin by default: a breather's squeeze
-- comes round again every period, so it is met far more often than a
-- clamp's single close.
BREATHE.gapMin = math.max(0.2, math.min(1, settingOrDefault("breathe_gap_min", 0.55)))

-- A drifting column slides slowly up and down as it comes, jaws and opening
-- together, so the height you lined up for is not quite the height you
-- arrive at. It can be any column -- one jaw or two, flat or shaped -- except
-- a clamp or a breather, since a moving opening that is also changing size
-- asks two things of you at once. The drift starts at a random point in its
-- swing and, like a clamp, only advances while the pipe is on screen.
local DRIFT = {}
DRIFT.chance = settingOrDefault("drift_pipe_chance", 0.2)
-- Pixels either side of where the column was placed. Held under
-- GAP_HALF_H: the most a column is ever placed away from the edge of where
-- gaps can go is less than that, so this keeps a drifting opening from
-- sliding into the ceiling or the floor.
DRIFT.amp = math.max(0, math.min(GAP_HALF_H, settingOrDefault("drift_amplitude", 35)))
-- Seconds for one full swing down and back. Floored for the same reason as
-- a breather's period.
DRIFT.period = math.max(0.5, settingOrDefault("drift_period", 3.0))

-- ---------- Difficulty ramp over a round (gameSetting.csv) ----------
-- A round opens gently and works up. Three eras, on a clock that restarts
-- from zero every round:
--   0..ramp_single_pipe_until  every column carries ONE jaw, hanging from
--                              the ceiling or standing off the floor, with
--                              open lane above or below it to fly round
--   ..ramp_two_pipe_by         columns gradually start arriving with both
--                              jaws -- a real gap -- mixed in with singles
--   ramp_tighten_at..by        that gap closes from wide down to tight
-- Note the whole curve is per round, so the later eras only turn up in a run
-- that actually lasts that long. The defaults pack it into the first minute,
-- and overtime (below) keeps a round from outlasting it by much.
local RAMP = {
  singleUntil = settingOrDefault("ramp_single_pipe_until", 30),
  twoBy = settingOrDefault("ramp_two_pipe_by", 90),
  tightenAt = settingOrDefault("ramp_tighten_at", 120),
  tightenBy = settingOrDefault("ramp_tighten_by", 180),
  gapWide = settingOrDefault("ramp_gap_wide", 1.35),
  gapTight = settingOrDefault("ramp_gap_tight", 0.85),
}
-- Keep each era ending after it starts, whatever the file asks for: a
-- backwards pair would make rampLerp divide by a negative span.
RAMP.twoBy = math.max(RAMP.singleUntil + 1, RAMP.twoBy)
RAMP.tightenBy = math.max(RAMP.tightenAt + 1, RAMP.tightenBy)

-- ---------- Overtime (gameSetting.csv) ----------
-- Caps how long a round can run. From overtime_at to overtime_by REAL
-- seconds into a round (not the stage-scaled ramp clock, so every city gets
-- the same cap) the scroll speeds up, openings squeeze and the AI picks up an
-- extra per-pipe chance to crash on top of its usual aiLoss roll. All three
-- hold at full strength past overtime_by, so even a perfect player sees the
-- AI go down a few pipes later: a round tops out at about a minute and a
-- best-of-3 at about three.
RAMP.ot = {
  at = settingOrDefault("overtime_at", 40),
  by = settingOrDefault("overtime_by", 60),
  speed = settingOrDefault("overtime_speed", 1.3),
  gap = settingOrDefault("overtime_gap", 0.8),
  aiLoss = math.max(0, math.min(1, settingOrDefault("overtime_ai_loss", 0.5))),
}
RAMP.ot.by = math.max(RAMP.ot.at + 1, RAMP.ot.by)
RAMP.real = 0 -- real seconds into the round; reset and advanced alongside roundElapsed

-- Seconds into the current round. Reset by onFlapInput when a round starts
-- and advanced by gameLoop; both lanes read the same number, so the two
-- sides always face the same era of the ramp.
local roundElapsed = 0

-- Least open lane a one-jaw column ever leaves, measured from its edge to
-- the ceiling or the floor. Expressed against GAP_HALF_H so it keeps its
-- proportions if the opening is retuned; four times the half-gap is a very
-- forgiving hole, which is the point of the first era.
RAMP.singleOpenMin = GAP_HALF_H * 4

local function rampLerp(t, fromT, toT, fromV, toV)
  if t <= fromT then return fromV end
  if t >= toT then return toV end
  return fromV + (toV - fromV) * ((t - fromT) / (toT - fromT))
end

-- Chance the next column arrives with both jaws rather than just one.
local function twoJawChance()
  return rampLerp(roundElapsed, RAMP.singleUntil, RAMP.twoBy, 0, 1)
end

-- What to multiply the base opening by right now: wide while two-jaw columns
-- are still arriving, closing down to tight once past ramp_tighten_at.
local function rampGapScale()
  return rampLerp(roundElapsed, RAMP.tightenAt, RAMP.tightenBy, RAMP.gapWide, RAMP.gapTight)
    * rampLerp(RAMP.real, RAMP.ot.at, RAMP.ot.by, 1, RAMP.ot.gap)
end

-- 0..1: how far into overtime the round is.
RAMP.overtime = function()
  return rampLerp(RAMP.real, RAMP.ot.at, RAMP.ot.by, 0, 1)
end

-- The newer pipe kinds are held back and phased in on the same round clock,
-- so a round works up through them instead of meeting them all from the
-- first column. Each has a window: absent before `from`, then its chance
-- climbs from nothing to the full drift_/breathe_ chance (or, for teeth, to
-- an equal share of the shape roll) by `to`. The defaults slot them into
-- the eras above -- drift across the one-jaw opening, teeth as columns start
-- pairing up, breathers once most columns have both jaws to breathe with.
RAMP.unlocks = {
  drift = { from = settingOrDefault("ramp_drift_from", 10), to = settingOrDefault("ramp_drift_by", 30) },
  teeth = { from = settingOrDefault("ramp_teeth_from", 20), to = settingOrDefault("ramp_teeth_by", 45) },
  breathe = { from = settingOrDefault("ramp_breathe_from", 45), to = settingOrDefault("ramp_breathe_by", 90) },
}
for _, w in pairs(RAMP.unlocks) do
  w.to = math.max(w.from, w.to) -- a backwards window just unlocks all at once at `from`
end

-- 0..1: how far `kind` has been phased in at this point in the round. Kept
-- in RAMP rather than as its own local; see the note on JAW about the
-- 200-local ceiling.
RAMP.unlocked = function(kind)
  local w = RAMP.unlocks[kind]
  if not w then return 1 end
  if w.to <= w.from then return roundElapsed >= w.from and 1 or 0 end
  return rampLerp(roundElapsed, w.from, w.to, 0, 1)
end

local GAP_BASE = settingOrDefault("gap_base", 100)
local GAP_INCREMENT = settingOrDefault("gap_increment", 20)
local GAP_ROLL_MIN = settingOrDefault("gap_roll_min", 1)
local GAP_ROLL_MAX = settingOrDefault("gap_roll_max", 10)

local function randomGapY()
  return GAP_BASE + GAP_INCREMENT * math.random(GAP_ROLL_MIN, GAP_ROLL_MAX)
end

-- ---------- Flip (not mirror) ----------
-- The AI lane's artwork is horizontally flipped (background, land, pipes,
-- and bird each get xScale = -1, applied per-image in buildLaneVisuals),
-- but layout and motion are NOT mirrored: the bird sits at the same
-- BIRD_LOCAL_X within its own lane, and pipes travel the same direction
-- (right to left) at the same lane-local positions on both sides. This
-- function is a passthrough kept only so every position write goes through
-- one place; positions are identical for both lanes, only the pixels of
-- each individual image are flipped.
local function laneDisplayX(lane, simX)
  return simX
end

-- ---------- On-demand pipes ----------
-- Nothing spawns pipes on a timer or rides a pre-built course: a lane stays
-- completely empty until the OPPOSING lane's bird collects a coin, which
-- generates exactly one pipe here COIN_PIPE_DELAY seconds later (queued in
-- updateLane, spawned by gameLoop). The two lanes therefore no longer fly
-- an identical shared course -- each one's obstacles are whatever the other
-- player earned for it -- so pipes are per-lane display objects created and
-- destroyed on demand rather than three recycled slots reading a shared
-- course table.
--
-- The spacing rules are unchanged from when pipes did ride a fixed course:
-- consecutive pipes in a lane are never closer than PIPE_SPACING (the
-- minimum), but every pipe_spacing_interval_min..max pipes one gap gets
-- stretched by a random pipe_spacing_expand_min..max fraction so the rhythm
-- isn't perfectly uniform. Since spawns are now driven by each lane's own
-- coin traffic instead of one shared course, the "pipes to go until the
-- next stretched gap" counter is per-lane state (lane.pipesUntilWideGap)
-- rather than a single shared one.
local PIPE_SPACING_INTERVAL_MIN = settingOrDefault("pipe_spacing_interval_min", 2)
local PIPE_SPACING_INTERVAL_MAX = settingOrDefault("pipe_spacing_interval_max", 7)
local PIPE_SPACING_EXPAND_MIN = settingOrDefault("pipe_spacing_expand_min", 0.20)
local PIPE_SPACING_EXPAND_MAX = settingOrDefault("pipe_spacing_expand_max", 0.30)

local function rollPipesUntilWideGap()
  return math.random(PIPE_SPACING_INTERVAL_MIN, PIPE_SPACING_INTERVAL_MAX)
end

-- Minimum distance to leave between a lane's newest pipe and the one before
-- it. Every rollPipesUntilWideGap()-th call returns a stretched gap instead
-- of the plain minimum; the countdown lives on the lane, so each side's
-- rhythm follows its own pipe count.
local function nextPipeSpacing(lane)
  lane.pipesUntilWideGap = lane.pipesUntilWideGap - 1
  if lane.pipesUntilWideGap <= 0 then
    lane.pipesUntilWideGap = rollPipesUntilWideGap()
    local expandFrac = PIPE_SPACING_EXPAND_MIN + math.random() * (PIPE_SPACING_EXPAND_MAX - PIPE_SPACING_EXPAND_MIN)
    return PIPE_SPACING * (1 + expandFrac)
  end
  return PIPE_SPACING
end

-- ---------- Match state ----------
local match = {
  round = 1,
  playerTotal = 0, -- points, summed over the match only for the end screen
  aiTotal = 0,
  playerWins = 0, -- rounds won; WINS_NEEDED of these takes the match
  aiWins = 0,
  bestTotal = 0,
  phase = "ready", -- select | map | flight | vs | ready | playing | roundover | matchover
  won = false, -- set at matchover: did the player clear the stage?
  eliminated = nil, -- "you" | "ai" | "both" -- who went down to end the round
}

local function loadBestTotal()
  local path = system.pathForFile("bestscore.txt", system.DocumentsDirectory)
  local file, err = io.open(path, "r")
  if not file then
    print("File error: " .. tostring(err))
  else
    match.bestTotal = tonumber(file:read("*a")) or 0
    io.close(file)
  end
end

local function saveBestTotal()
  local path = system.pathForFile("bestscore.txt", system.DocumentsDirectory)
  local file, err = io.open(path, "w")
  if not file then
    print("File error: " .. tostring(err))
  else
    file:write(tostring(match.bestTotal))
    io.close(file)
  end
end

-- How far along the world tour the player has got, kept beside
-- bestscore.txt. Only the highest unlocked stage is stored; everything below
-- it counts as cleared.
STAGE.loadProgress = function()
  local path = system.pathForFile("progress.txt", system.DocumentsDirectory)
  local file = path and io.open(path, "r")
  if file then
    local n = tonumber((file:read("*a") or ""):match("unlocked=(%d+)"))
    io.close(file)
    -- one past the last stage means the whole tour has been cleared
    if n then STAGE.unlocked = math.max(1, math.min(#STAGE.list + 1, n)) end
  end
  STAGE.current = math.min(STAGE.unlocked, #STAGE.list)
end

STAGE.saveProgress = function()
  local path = system.pathForFile("progress.txt", system.DocumentsDirectory)
  local file, err = io.open(path, "w")
  if not file then
    print("File error: " .. tostring(err))
  else
    file:write("unlocked=" .. STAGE.unlocked .. "\n")
    io.close(file)
  end
end

-- ---------- Keyboard bindings ----------
-- User-adjustable via the in-game keybind menu (see the settings button UI
-- further down), persisted to DocumentsDirectory the same way bestscore.txt
-- is -- unlike gameSetting.csv, which is a bundled/shipped design-tuning
-- file, this is per-player runtime preference.
local keyBindings = { flap = "space", dash1 = "z", dash2 = "right" }

-- Whether holding the flap input (left click or the flap key) for
-- holdDashDelayMs triggers a dash, toggled via the checkbox in the
-- keybind menu. Persisted alongside keyBindings even though neither is a
-- key binding itself, since they live in the same per-player preferences
-- file.
local holdToDashEnabled = false
local holdDashDelayMs = HOLD_DASH_DELAY_DEFAULT_MS

local function loadKeyBindings()
  local path = system.pathForFile("keybinds.txt", system.DocumentsDirectory)
  local file = path and io.open(path, "r")
  if file then
    for line in file:lines() do
      local key, value = line:match("^(%a+)=([%w]+)$")
      if key and keyBindings[key] ~= nil then
        keyBindings[key] = value
      elseif key == "holdToDash" then
        holdToDashEnabled = (value == "true")
      elseif key == "holdDashDelayMs" then
        local ms = tonumber(value)
        if ms then
          holdDashDelayMs = math.max(HOLD_DASH_DELAY_MIN_MS, math.min(HOLD_DASH_DELAY_MAX_MS, ms))
        end
      end
    end
    io.close(file)
  end
end

local function saveKeyBindings()
  local path = system.pathForFile("keybinds.txt", system.DocumentsDirectory)
  local file, err = io.open(path, "w")
  if not file then
    print("File error: " .. tostring(err))
  else
    file:write("flap=" .. keyBindings.flap .. "\n")
    file:write("dash1=" .. keyBindings.dash1 .. "\n")
    file:write("dash2=" .. keyBindings.dash2 .. "\n")
    file:write("holdToDash=" .. tostring(holdToDashEnabled) .. "\n")
    file:write("holdDashDelayMs=" .. tostring(math.floor(holdDashDelayMs + 0.5)) .. "\n")
    io.close(file)
  end
end

-- ---------- Lanes ----------
local function newLane(isAI)
  -- "frame" is a container purely so pipes/etc. that are momentarily
  -- positioned outside 0..LANE_W (e.g. a freshly spawned pipe waiting to
  -- scroll in) are clipped instead of bleeding into the other lane. It is
  -- never scaled -- the AI lane's flip is applied per-image instead, in
  -- buildLaneVisuals.
  local frame = display.newContainer(LANE_W, LANE_H)
  local content = display.newGroup()
  frame:insert(content)
  content.x = -LANE_W / 2
  content.y = -LANE_H / 2

  return {
    isAI = isAI,
    frame = frame,
    group = content,
    pipes = {},
    pipeGroup = nil,
    pipesUntilWideGap = rollPipesUntilWideGap(),
    dots = {},
    dotGroup = nil,
    flies = {},
    invincible = 0, -- seconds of star invincibility left
    bird = nil,
    background = nil,
    land = nil,
    landSimX = LANE_W,
    scoreText = nil,
    label = nil,
    alive = false,
    score = 0,
    velocityY = 0,
    aiCooldown = 0,
    aiDelayQueue = {},
    aiBobPhase = 0,
    dashCooldownRemaining = 0,
    dashRemaining = 0,
    tapAt = -1e9, combo = 0, hoverT = 0, -- CHAR.flap's tap memory
  }
end

local function buildLaneVisuals(lane)
  local g = lane.group
  local flip = lane.isAI and -1 or 1

  lane.background = display.newImageRect(g, STAGE.cur().background, LANE_W, LANE_H)
  lane.background.x = laneDisplayX(lane, LANE_W / 2)
  lane.background.y = LANE_H / 2
  lane.background.xScale = flip

  local landH = LANE_H * LAND_HEIGHT_FRACTION
  lane.land = display.newImageRect(g, STAGE.cur().land, LANE_W * 2, landH)
  lane.land.x = laneDisplayX(lane, lane.landSimX)
  lane.land.y = LANE_H - landH / 2
  lane.land.xScale = flip

  -- The lane starts with no pipes at all -- they're created on demand by
  -- spawnPipe as the other lane earns them. They go into their own group,
  -- created here between the land and the bird purely for z-order: dropping
  -- each new pipe straight into `g` would stack it above the bird and the
  -- score text (both built below) instead of behind them.
  lane.pipeGroup = display.newGroup()
  g:insert(lane.pipeGroup)

  -- Coins need the same treatment for the same reason: spawned straight into
  -- `g` they landed on top of the bird, the score and the lane label (a coin
  -- can sit as high as CEIL_LIMIT, which is level with the score readout).
  -- Their own group, inserted after the pipes', keeps them above the pipes
  -- and behind everything built below.
  lane.dotGroup = display.newGroup()
  g:insert(lane.dotGroup)

  -- Red line marking GROUND_LIMIT, the depth at which the bird dies. Built
  -- after the pipes and coins so ground obstacles never hide it, but before
  -- the bird so the bird still sinks visibly over it.
  lane.deathLine = display.newLine(g, 0, GROUND_LIMIT, LANE_W, GROUND_LIMIT)
  lane.deathLine:setStrokeColor(1, 0, 0, 0.85)
  lane.deathLine.strokeWidth = 2

  -- the AI flies its rival pilot's recolor of the same sprite sheet (swapped
  -- per city by CHAR.applyToLanes) and, unlike the rest of its lane's art,
  -- is NOT flipped: it faces right, same as the player, rather than
  -- mirroring the flipped background/pipes
  lane.bird = CHAR.newSprite(g, lane.isAI and CHAR.rival or CHAR.current)
  lane.bird.xScale = 0.25 * LANE_SCALE
  lane.bird.yScale = 0.25 * LANE_SCALE
  lane.bird.x = laneDisplayX(lane, BIRD_LOCAL_X)
  lane.bird.y = LANE_H * 0.42

  -- text is never flipped -- it's positioned identically in both lanes
  -- (LANE_W/2, i.e. each lane's own center) and always renders normally
  lane.scoreText = display.newText({ text = "0", x = 0, y = 0, font = "Assets/troika.otf", fontSize = 36 })
  g:insert(lane.scoreText)
  lane.scoreText.x = laneDisplayX(lane, LANE_W / 2)
  lane.scoreText.y = 50
  lane.scoreText:setFillColor(1, 1, 1)
  -- points no longer decide anything (elimination does), so they are kept
  -- off the field and only shown on the match-over screen
  lane.scoreText.isVisible = false

  lane.label = display.newText({ text = lane.isAI and "AI" or "YOU", x = 0, y = 0, font = "Assets/troika.otf", fontSize = 20 })
  g:insert(lane.label)
  lane.label.x = laneDisplayX(lane, LANE_W / 2)
  lane.label.y = 88
  lane.label:setFillColor(1, 1, 1)
end

local function applyThemeToLane(lane)
  lane.background.fill = { type = "image", filename = STAGE.cur().background }
  lane.land.fill = { type = "image", filename = STAGE.cur().land }
  -- re-skin whatever pipes this lane happens to be holding at the moment;
  -- the two lanes no longer carry the same pipes, so each re-rolls its own
  for _, p in ipairs(lane.pipes) do
    p.skin = randomPipeSkin()
    local jaw = jawImage(p.skin, p.shape) -- the shape survives a theme swap
    if p.topJaw then p.topJaw.fill = { type = "image", filename = jaw } end
    if p.botJaw then p.botJaw.fill = { type = "image", filename = jaw } end
    if p.groundImg then
      p.groundImg.fill = { type = "image", filename = GROUND.image(p.ground, p.groundSize, STAGE.cur().kit) }
    end
  end
end

local function resetLane(lane)
  lane.alive = true
  lane.score = 0
  lane.scoreText.text = "0"
  lane.velocityY = FLAP_VY * 0.6
  lane.bird.y = LANE_H * 0.42
  lane.bird.rotation = 0
  lane.bird.alpha = 1
  lane.aiCooldown = 0

  -- pre-fill so the FIFO immediately has AI_DELAY_TICKS entries; without
  -- this the queue would start empty and the first few ticks would have
  -- zero delay (insert-then-remove only holds a fixed backlog once it's
  -- already at that size)
  lane.aiDelayQueue = {}
  for _ = 1, AI_DELAY_TICKS do
    lane.aiDelayQueue[#lane.aiDelayQueue + 1] = 0
  end
  lane.aiBobPhase = math.random() * 6.28
  lane.aiLastTarget, lane.aiLastAimY = nil, 0 -- updateAI's drift feed-forward

  lane.dashCooldownRemaining = 0
  lane.dashRemaining = 0
  lane.tapAt, lane.combo, lane.hoverT = -1e9, 0, 0 -- CHAR.flap's tap memory

  for _, d in ipairs(lane.dots) do
    d.display:removeSelf()
  end
  lane.dots = {}

  for _, f in ipairs(lane.flies) do
    f.display:removeSelf()
  end
  lane.flies = {}
  lane.invincible = 0
  lane.bird:setFillColor(1, 1, 1)

  lane.landSimX = LANE_W

  -- every round opens on a completely clear lane: the first pipe only shows
  -- up once the other lane's bird has collected a coin
  for _, p in ipairs(lane.pipes) do
    p:removeSelf()
  end
  lane.pipes = {}
  lane.pipesUntilWideGap = rollPipesUntilWideGap()
end

-- Puts a pipe's two jaw images either side of its opening. Called once when
-- the pipe is built and again on every tick a clamp closes a little further.
-- A jaw image carries JAW.notch of shaped tip below the row that represents a
-- flat edge, so the image sits that much lower than its own half-height.
local function layoutPipeJaws(pipe)
  local edge = JAW.h / 2 - JAW.notch
  if pipe.topJaw then pipe.topJaw.y = -pipe.gapHalf - edge end
  if pipe.botJaw then pipe.botJaw.y = pipe.gapHalf + edge end
end

-- Where the AI should aim at this column, and how much room it has there.
-- For a two-jaw column that is the middle of the gap, tightest point first.
-- A one-jaw column has no middle -- the open lane runs from its single edge
-- out to the ceiling or the floor -- so it aims at the middle of that open
-- lane instead. Worked out fresh on every call rather than stored at spawn,
-- since a drifting column carries its edge up and down with it.
local function pipeAim(pipe)
  if pipe.hasTop and pipe.hasBot then
    return pipe.y, pipe.gapHalf - shapeNotchPx(pipe.shape, 0)
  end
  if pipe.hasTop then
    local edgeY = pipe.y - pipe.gapHalf
    return (edgeY + GROUND_LIMIT) / 2, (GROUND_LIMIT - edgeY) / 2
  end
  local edgeY = pipe.y + pipe.gapHalf
  return (CEIL_LIMIT + edgeY) / 2, (edgeY - CEIL_LIMIT) / 2
end

-- Half the opening at `atX`, in lane coordinates: the pipe's current opening
-- (which a clamp shrinks over time) minus however far its tip bites in at
-- that point across. This is the one place the shape turns into something
-- that can kill you, and it is the same profile the art was drawn from.
local function pipeGapHalfAt(pipe, atX)
  local u = (atX - pipe.simX) / (PIPE_HALF_W * JAW.artHalf)
  return pipe.gapHalf - shapeNotchPx(pipe.shape, u)
end

local function laneCollides(lane, pipe)
  if BIRD_LOCAL_X > pipe.simX - PIPE_HALF_W and BIRD_LOCAL_X < pipe.simX + PIPE_HALF_W then
    local half = pipeGapHalfAt(pipe, BIRD_LOCAL_X)
    -- Only the jaws this column actually has can hit you: a ceiling-only
    -- column leaves the whole lane below it open, and vice versa.
    if pipe.hasTop and lane.bird.y < pipe.y - half then return true end
    if pipe.hasBot and not pipe.ground and lane.bird.y > pipe.y + half then return true end
  end
  -- A ground obstacle is far wider than the pipe above it, so it is tested
  -- across its own width against its own outline.
  if pipe.ground then
    local surface = GROUND.surfaceAt(pipe.ground, pipe.groundSize, BIRD_LOCAL_X - pipe.simX)
    if surface and lane.bird.y > surface then return true end
  end
  return false
end

-- Clearance kept between a coin and a pipe, so neither rides in on top of
-- (or visually touching) the other -- half a pipe's width plus the coin's
-- own full size. Pipes and coins are placed by independent spawners now,
-- rather than coins being slotted into a course the pipes already defined,
-- so each has to be nudged clear of the other explicitly.
local COIN_PIPE_CLEARANCE = PIPE_HALF_W + DOT_SIZE

-- Slides `simX` right until it clears every entry of the lists passed after
-- it (any lists of things carrying a .simX) by COIN_PIPE_CLEARANCE. Walking
-- them in ascending order means one pass settles it: each push can only move
-- simX further right, i.e. toward entries not yet checked. Takes several
-- lists because a spot usually has to clear both kinds of object at once,
-- and clearing them one list at a time could undo the previous pass.
local function pushClearOf(simX, ...)
  local xs = {}
  for _, list in ipairs({ ... }) do
    for _, o in ipairs(list) do
      xs[#xs + 1] = o.simX
    end
  end
  table.sort(xs)
  for _, x in ipairs(xs) do
    if math.abs(x - simX) < COIN_PIPE_CLEARANCE then
      simX = x + COIN_PIPE_CLEARANCE
    end
  end
  return simX
end

-- True when nothing in `others` sits within COIN_PIPE_CLEARANCE of `simX`.
-- Used where a spot has to be accepted or rejected as-is rather than nudged:
-- pushing a between-the-pipes coin to the right would shove it through the
-- pipe the midpoint was measured from.
local function isClearOf(simX, others)
  for _, o in ipairs(others) do
    if math.abs(o.simX - simX) < COIN_PIPE_CLEARANCE then
      return false
    end
  end
  return true
end

-- Generates one pipe in `lane`, riding in from off-screen right exactly the
-- way course pipes used to. Called only by the delayed coin payoff in
-- gameLoop -- nothing spawns pipes on a timer. The spacing rules are kept
-- by placing it a full nextPipeSpacing() behind the lane's current
-- rightmost pipe whenever that already sits further out than the normal
-- spawn point, so a lane fed a burst of coins gets its pipes queued up at
-- proper spacing instead of stacked on top of each other.
local function spawnPipe(lane)
  -- A pipe is a group holding two jaws, not a single image: the opening
  -- between them is set at runtime rather than baked into the picture, which
  -- is what lets a clamp close. The group's own y doubles as the centre of
  -- the opening, exactly as the old image's y did, so everything that reads
  -- p.y (the AI's target, coin placement) is unchanged.
  local p = display.newGroup()
  lane.pipeGroup:insert(p)
  p.scored = false
  p.skin = randomPipeSkin()

  -- How far this column's opening reaches from p.y out to a jaw edge. The
  -- ramp widens it while two-jaw columns are still being introduced and
  -- closes it down again past ramp_tighten_at.
  p.gapHalf = GAP_HALF_H * rampGapScale() * STAGE.cur().gap
  p.gapHalfBase = p.gapHalf
  p.clampT = 0

  p.hasTop = true
  p.hasBot = true
  if math.random() >= twoJawChance() then
    -- Early in the round a column carries one jaw only, and the whole lane
    -- past its edge is open to fly through.
    if math.random() < 0.5 then p.hasBot = false else p.hasTop = false end
  end

  -- Only a two-jaw column can clamp: there has to be something on both
  -- sides for the opening to squeeze shut between.
  p.clamping = p.hasTop and p.hasBot and math.random() < STAGE.chance(CLAMP.chance)
  -- A breather needs both jaws for the same reason, and is only rolled for a
  -- column the clamp roll passed over, so the two never stack.
  p.breathing = p.hasTop and p.hasBot and not p.clamping
    and math.random() < STAGE.chance(BREATHE.chance) * RAMP.unlocked("breathe")
  p.breathT = 0

  -- The bottom half may be a pyramid or a hump standing on the ground. The
  -- pipe above one keeps a flat tip: a shaped tip biting down on top of an
  -- obstacle reaching up would narrow the same opening from both sides.
  if p.hasBot and not p.clamping and not p.breathing and math.random() < STAGE.chance(GROUND.chance) then
    p.ground = GROUND.kinds[math.random(#GROUND.kinds)]
    local sizes = p.ground == "pyramid" and #GROUND.pyramid.rows or #GROUND.humps
    p.groundSize = math.random(sizes)
    p.gapHalf = p.gapHalf * GROUND.open[p.ground]
    p.gapHalfBase = p.gapHalf
  end

  p.shape = "straight"
  if not p.clamping and not p.breathing and not p.ground and math.random() < STAGE.chance(SHAPES.chance) then
    -- index 1 is "straight", so roll across the shaped ones only. A shape
    -- that is still being phased in (see RAMP.unlocks) is weighted by how
    -- far in it is: teeth at half-unlocked are half as likely as any other
    -- shape, and at nothing the roll falls to the rest.
    local total = 0
    for i = 2, #SHAPES.list do total = total + RAMP.unlocked(SHAPES.list[i]) end
    local r = math.random() * total
    for i = 2, #SHAPES.list do
      local w = RAMP.unlocked(SHAPES.list[i])
      if w > 0 then
        p.shape = SHAPES.list[i]
        if r < w then break end
        r = r - w
      end
    end
  end

  -- Any column whose opening keeps its size may drift, shaped or not, one
  -- jaw or two. Starts at a random point in its swing so a run of drifters
  -- is not a row of pipes moving in lockstep.
  p.drifting = DRIFT.amp > 0 and not p.clamping and not p.breathing and not p.ground
    and math.random() < STAGE.chance(DRIFT.chance) * RAMP.unlocked("drift")
  p.driftPhase = math.random() * 2 * math.pi

  if p.ground then
    -- Nothing to choose: the obstacle stands on the ground, so its peak is
    -- fixed by its height, and the opening sits directly on top of it. p.y
    -- is still the centre of the opening, so pipeAim needs no special case
    -- -- for a one-piece column its "edge" is simply the peak.
    local h = GROUND.dims(p.ground, p.groundSize)
    p.y = GROUND.baseY - h - p.gapHalf
  elseif p.hasTop and p.hasBot then
    p.y = randomGapY()
  else
    -- Place the single jaw by its EDGE rather than by a gap centre, so the
    -- lane it leaves open is a known size instead of whatever randomGapY
    -- happens to give once the ramp has scaled the opening. RAMP.singleOpenMin
    -- is the least it ever leaves.
    local lo, hi, edgeY
    if p.hasTop then
      lo, hi = CEIL_LIMIT + 60, GROUND_LIMIT - RAMP.singleOpenMin
      edgeY = math.random(math.floor(lo), math.floor(math.max(lo, hi)))
      p.y = edgeY + p.gapHalf
    else
      lo, hi = CEIL_LIMIT + RAMP.singleOpenMin, GROUND_LIMIT - 60
      edgeY = math.random(math.floor(math.min(lo, hi)), math.floor(hi))
      p.y = edgeY - p.gapHalf
    end
  end
  -- The drift swings about wherever the column was placed; p.y itself is
  -- what moves, so everything that reads it follows along.
  p.driftBaseY = p.y
  if p.drifting then
    p.y = p.driftBaseY + math.sin(p.driftPhase) * DRIFT.amp
  end

  local jaw = jawImage(p.skin, p.shape)
  if p.hasTop then
    p.topJaw = display.newImageRect(p, jaw, PIPE_HALF_W * 2, JAW.h)
  end
  if p.hasBot and not p.ground then
    p.botJaw = display.newImageRect(p, jaw, PIPE_HALF_W * 2, JAW.h)
    p.botJaw.yScale = -1 -- the bottom jaw is the same art stood on its head
  end
  layoutPipeJaws(p)

  -- How far the column reaches either side of its centre -- a pipe's
  -- half-width, or an obstacle's if it is wider. Spawning, spacing and
  -- clean-up all measure off this rather than off PIPE_HALF_W, or a wide
  -- obstacle would pop into view already half on screen and vanish while
  -- half of it was still showing.
  p.halfW = PIPE_HALF_W
  if p.ground then
    local h, w = GROUND.dims(p.ground, p.groundSize)
    p.groundImg = display.newImageRect(p, GROUND.image(p.ground, p.groundSize, STAGE.cur().kit), w, h)
    -- the group sits at p.y, the obstacle's feet at GROUND.baseY
    p.groundImg.y = GROUND.baseY - h / 2 - p.y
    p.halfW = math.max(PIPE_HALF_W, w / 2)
  end

  -- Placed last, now that its width is known. The spacing rule is between
  -- the EDGES of neighbouring columns rather than their centres, so two wide
  -- obstacles in a row keep the same clear run between them as two pipes.
  local simX = math.max(PIPE_SPAWN_X, LANE_W + p.halfW)
  local rightmost = nil
  for _, q in ipairs(lane.pipes) do
    if (not rightmost) or q.simX > rightmost.simX then rightmost = q end
  end
  -- rolled on every spawn, as it always was: it also advances the counter
  -- behind the occasional widened gap
  local spacing = nextPipeSpacing(lane)
  if rightmost then
    spacing = spacing + (rightmost.halfW - PIPE_HALF_W) + (p.halfW - PIPE_HALF_W)
    simX = math.max(simX, rightmost.simX + spacing)
  end
  simX = pushClearOf(simX, lane.dots)
  p.simX = simX

  p.xScale = lane.isAI and -1 or 1
  p.x = laneDisplayX(lane, simX)
  lane.pipes[#lane.pipes + 1] = p
end

-- Spawns one coin into `lane`. The preferred spot is the midpoint of an
-- open gap between two of the lane's pipes that's still ahead of the bird:
-- since PIPE_SPACING is much wider than a pipe's own PIPE_HALF_W, a
-- midpoint is clear of both regardless of y, instead of landing on top of
-- one or too close to be grabbable. Requiring the gap to be ahead of the
-- bird keeps a coin from appearing behind it, already uncatchable. A lane
-- now routinely holds fewer than two pipes (they only exist while the other
-- lane is collecting coins), so with no such gap available the coin simply
-- rides in from the usual off-screen spawn point instead, pushed clear of
-- anything already out there.
local function spawnDot(lane, isStar)
  local pipesByX = {}
  for _, p in ipairs(lane.pipes) do
    pipesByX[#pipesByX + 1] = p
  end
  table.sort(pipesByX, function(a, b) return a.simX < b.simX end)

  local candidates = {}
  for i = 1, #pipesByX - 1 do
    local a, b = pipesByX[i], pipesByX[i + 1]
    local midX = (a.simX + b.simX) / 2
    -- ...and clear of any coin already sitting there. Without this a coin
    -- riding in from off-screen and a later coin placed at a midpoint could
    -- land on exactly the same spot -- two coins drawn as one, both
    -- collected by a single pass, sending two pipes for one visible pickup.
    if midX > BIRD_LOCAL_X + 40 and isClearOf(midX, lane.dots) then
      candidates[#candidates + 1] = { a = a, b = b, simX = midX }
    end
  end

  local simX, y
  if #candidates > 0 then
    local pick = candidates[math.random(#candidates)]
    simX = pick.simX
    local aimA = pipeAim(pick.a)
    local aimB = pipeAim(pick.b)
    y = (aimA + aimB) / 2 + math.random(-20, 20)
  else
    simX = pushClearOf(PIPE_SPAWN_X, lane.pipes, lane.dots)
    y = randomGapY() + math.random(-20, 20)
  end
  -- Clamped to the ground's surface (LAND_TOP), not GROUND_LIMIT -- that's
  -- the deeper death line the bird can sink into, and a coin spawned that
  -- low would visually land inside the dirt. The coin is drawn from its
  -- centre, so the limit is half a coin above the surface: clamping the
  -- centre to LAND_TOP itself still buried the bottom half of it.
  y = math.max(CEIL_LIMIT, math.min(LAND_TOP - DOT_SIZE / 2, y))

  local img
  if isStar then
    -- drawn rather than loaded: a five-point star, a touch larger than a coin
    local verts = {}
    for k = 0, 9 do
      local r = (k % 2 == 0) and DOT_SIZE * 0.65 or DOT_SIZE * 0.28
      local a = -math.pi / 2 + k * math.pi / 5
      verts[#verts + 1] = r * math.cos(a)
      verts[#verts + 1] = r * math.sin(a)
    end
    img = display.newPolygon(lane.dotGroup, 0, 0, verts)
    img:setFillColor(1, 0.85, 0.15)
    img:setStrokeColor(1, 1, 1)
    img.strokeWidth = 1.5
  else
    img = display.newImageRect(lane.dotGroup, "Assets/gold.png", DOT_SIZE, DOT_SIZE)
    img.xScale = lane.isAI and -1 or 1
  end
  img.x = laneDisplayX(lane, simX)
  img.y = y

  lane.dots[#lane.dots + 1] = { simX = simX, y = y, display = img, star = isStar }
end

-- Sends one fly into `lane` from just off its right edge at height `y`.
-- Drawn from primitives: a dark body and two pale wings that buzz.
FLY.spawn = function(lane, y)
  local g = display.newGroup()
  lane.dotGroup:insert(g)
  local s = LANE_SCALE
  local wingL = display.newCircle(g, -2 * s, -5 * s, 5 * s)
  local wingR = display.newCircle(g, 3 * s, -5 * s, 5 * s)
  for _, w in ipairs({ wingL, wingR }) do
    w:setFillColor(0.85, 0.92, 1, 0.65)
    w.yScale = 0.5
  end
  local body = display.newCircle(g, 0, 0, 5 * s)
  body:setFillColor(0.12, 0.12, 0.12)
  local eye = display.newCircle(g, -4 * s, -1 * s, 2.2 * s)
  eye:setFillColor(0.7, 0.1, 0.1)
  g.xScale = lane.isAI and -1 or 1

  local simX = LANE_W + 20
  g.x = laneDisplayX(lane, simX)
  g.y = y
  lane.flies[#lane.flies + 1] = {
    simX = simX, baseY = y, y = y, phase = math.random() * 6.28,
    display = g, wings = { wingL, wingR },
  }
end

-- Coin payoffs queued by updateLane (below): one entry per collected coin,
-- holding the lane that collected it and the countdown left before the
-- OTHER lane gets its pipe. updateLane can't resolve "the other lane" or
-- spawn into it itself: it's defined before playerLane/aiLane exist as
-- locals, so referencing them directly here would silently resolve as
-- globals instead (the same pitfall AI_LOSS_CHECK_PIPES hit once, see the
-- README). gameLoop ticks these down every frame -- deliberately on the
-- game's own clock rather than via timer.performWithDelay, so a pending
-- pipe freezes along with everything else while the keybind menu is open,
-- and is dropped cleanly when a round resets.
local pendingPipeSpawns = {}

-- A floating word over the bird when a pilot's ability fires.
CHAR.pop = function(lane, text)
  local c = CHAR.cur().color
  local t = display.newText({ parent = lane.group, text = text, x = lane.bird.x, y = lane.bird.y - 34, font = "Assets/troika.otf", fontSize = 18 })
  t:setFillColor(c[1], c[2], c[3])
  transition.to(t, { time = 550, y = t.y - 30, alpha = 0, onComplete = function() t:removeSelf() end })
end

-- The player's tap, by pilot (see CHAR). The double-tap pilots forget a tap
-- once it has paired, so a third quick tap starts a new pair instead of
-- chaining boosts or slams.
CHAR.flap = function(lane)
  local c = CHAR.cur()
  local now = system.getTimer()
  local quick = now - lane.tapAt < (c.window or 0)
  lane.velocityY = FLAP_VY * c.flap
  if c.double and quick then
    lane.velocityY = FLAP_VY * c.double
    CHAR.pop(lane, "BOOST!")
    SND.play("powerup")
  elseif c.slam and quick then
    lane.velocityY = c.slam
    CHAR.pop(lane, "SLAM!")
    SND.play("slam")
  elseif c.hover then
    lane.hoverT = c.hover
  elseif c.combo then
    lane.combo = quick and lane.combo + 1 or 1
    if lane.combo >= c.combo then
      lane.combo = 0
      lane.dashRemaining = lane.dashRemaining + DASH_DISTANCE * c.comboDash
      CHAR.pop(lane, "ZAP!")
      if CHAR.onMiniDash then CHAR.onMiniDash() end
    end
  end
  lane.tapAt = ((c.double or c.slam) and quick) and -1e9 or now
end

-- This tick's gravity multiplier for the player's pilot.
CHAR.gravity = function(lane, dt)
  local c = CHAR.cur()
  if lane.hoverT > 0 then
    lane.hoverT = lane.hoverT - dt
    return c.gravity * c.hoverGravity
  end
  return c.gravity
end

local function flapLane(lane)
  if not lane.alive then return end
  if lane.isAI then
    lane.velocityY = FLAP_VY
  else
    CHAR.flap(lane)
  end
  lane.bird:play()
  if not lane.isAI then
    audio.play(wingSound)
  end
end

local function updateLane(lane, dt)
  if not lane.alive then return end

  -- gravity only applies to the player; the AI lane's velocity is fully
  -- owned by updateAI's proportional controller (see the note there for why)
  if not lane.isAI then
    lane.velocityY = lane.velocityY + GRAVITY * CHAR.gravity(lane, dt) * dt
  end
  lane.bird.y = lane.bird.y + lane.velocityY * dt
  lane.bird.rotation = math.max(-30, math.min(70, lane.velocityY * 0.06))
  if lane.bird.y < CEIL_LIMIT then
    lane.bird.y = CEIL_LIMIT
  end

  if lane.dashCooldownRemaining > 0 then
    lane.dashCooldownRemaining = math.max(0, lane.dashCooldownRemaining - dt)
  end

  -- spend down any pending dash distance at a fixed extra rate so it plays
  -- out over DASH_TRANSITION_TIME as a burst of speed rather than an
  -- instant jump; once dashRemaining hits 0 scrolling just returns to
  -- SCROLL_SPEED, keeping all the ground already gained
  local dashStep = 0
  if lane.dashRemaining > 0 then
    dashStep = math.min(lane.dashRemaining, (DASH_DISTANCE / DASH_TRANSITION_TIME) * dt)
    lane.dashRemaining = lane.dashRemaining - dashStep
  end
  local scrollThisTick = SCROLL_SPEED * STAGE.cur().speed * dt
    * (1 + (RAMP.ot.speed - 1) * RAMP.overtime()) + dashStep

  -- Star invincibility: the bird glows gold while it lasts and blinks for
  -- the last STAR.blinkFrom seconds as a warning.
  local invincible = lane.invincible > 0
  if invincible then
    lane.invincible = math.max(0, lane.invincible - dt)
    if lane.invincible <= 0 then
      lane.bird:setFillColor(1, 1, 1)
    elseif lane.invincible < STAR.blinkFrom and math.floor(lane.invincible * 10) % 2 == 0 then
      lane.bird:setFillColor(1, 1, 1)
    else
      lane.bird:setFillColor(1, 0.85, 0.3)
    end
  end

  local died = false
  if lane.bird.y > GROUND_LIMIT then
    lane.bird.y = GROUND_LIMIT
    if invincible then
      lane.velocityY = math.min(0, lane.velocityY) -- rests on the line instead
    else
      died = true
    end
  end

  lane.landSimX = lane.landSimX - scrollThisTick
  if lane.landSimX <= 0 then
    lane.landSimX = lane.landSimX + LANE_W
  end
  lane.land.x = laneDisplayX(lane, lane.landSimX)

  -- walked back-to-front so a pipe can be dropped from the list mid-loop
  for i = #lane.pipes, 1, -1 do
    local p = lane.pipes[i]
    p.simX = p.simX - scrollThisTick

    -- A clamp squeezes shut on its way across. The countdown only runs once
    -- the pipe is actually on screen, so one queued up behind a burst of
    -- coins arrives at the same stage of closing as any other rather than
    -- having quietly shut while it waited off to the right.
    if p.clamping and p.simX <= LANE_W + PIPE_HALF_W and p.clampT < CLAMP.closeTime then
      p.clampT = math.min(CLAMP.closeTime, p.clampT + dt)
      local closed = p.clampT / CLAMP.closeTime
      p.gapHalf = p.gapHalfBase * (1 - closed * (1 - CLAMP.gapMin))
      layoutPipeJaws(p)
    end

    -- Breathers and drifters run on the same on-screen-only clock. A
    -- breather's cosine starts at 1, i.e. wide open, the moment it appears.
    local onScreen = p.simX <= LANE_W + PIPE_HALF_W
    if p.breathing and onScreen then
      p.breathT = p.breathT + dt
      local open = 0.5 + 0.5 * math.cos(p.breathT / BREATHE.period * 2 * math.pi)
      p.gapHalf = p.gapHalfBase * (BREATHE.gapMin + (1 - BREATHE.gapMin) * open)
      layoutPipeJaws(p)
    end
    if p.drifting and onScreen then
      p.driftPhase = p.driftPhase + dt / DRIFT.period * 2 * math.pi
      p.y = p.driftBaseY + math.sin(p.driftPhase) * DRIFT.amp
    end

    if not died and (not p.scored) and p.simX < BIRD_LOCAL_X then
      p.scored = true
      lane.score = lane.score + 1
      lane.scoreText.text = tostring(lane.score)
      if not lane.isAI then
        audio.play(pointSound)
      end

      if lane.isAI and not invincible and lane.score % AI_LOSS_CHECK_PIPES == 0 then
        local lo, hi = STAGE.cur().aiLoss[1], STAGE.cur().aiLoss[2]
        local lossChance = lo + math.random() * (hi - lo)
        if math.random() < lossChance then
          died = true
        end
      end
      -- overtime: every pipe also rolls, rising to RAMP.ot.aiLoss
      if lane.isAI and not invincible and not died
        and math.random() < RAMP.ot.aiLoss * RAMP.overtime() then
        died = true
      end
    end

    if p.simX < -p.halfW - 14 then
      -- nothing recycles any more: once a pipe is off the left edge it's
      -- gone for good, until the other lane earns this one another
      p:removeSelf()
      table.remove(lane.pipes, i)
    else
      p.x = laneDisplayX(lane, p.simX)

      if not died and not invincible and laneCollides(lane, p) then
        died = true
      end
    end
  end

  for i = #lane.dots, 1, -1 do
    local d = lane.dots[i]
    d.simX = d.simX - scrollThisTick
    d.display.x = laneDisplayX(lane, d.simX)

    if d.star then
      d.display.rotation = d.display.rotation + 180 * dt
    end

    local remove = false
    if d.simX < -60 then
      remove = true -- missed -- scrolled off unclaimed, so no pipe is earned
    elseif not died and d.star
      and math.abs(BIRD_LOCAL_X - d.simX) < DOT_HIT_RADIUS
      and math.abs(lane.bird.y - d.y) < DOT_HIT_RADIUS
    then
      -- a star sends nothing across; it just switches on invincibility
      remove = true
      lane.invincible = STAR.time
      invincible = true
      lane.bird:setFillColor(1, 0.85, 0.3)
      if not lane.isAI then
        SND.play("powerup")
      end
    elseif not died
      and math.abs(BIRD_LOCAL_X - d.simX) < DOT_HIT_RADIUS
      and math.abs(lane.bird.y - d.y) < DOT_HIT_RADIUS
    then
      -- collecting it neither adds to nor takes from this lane's score; it
      -- queues a pipe for the OTHER lane, COIN_PIPE_DELAY seconds out.
      -- fromSimX/fromY are where the flight animation starts from, captured
      -- here because the coin itself is removed on the next line. The launch
      -- sound is played by beginCoinFlight rather than here, so that it
      -- fires for the AI's pickups too -- being sent a pipe should be as
      -- audible as sending one.
      remove = true
      pendingPipeSpawns[#pendingPipeSpawns + 1] = {
        from = lane,
        remaining = COIN_PIPE_DELAY,
        fromSimX = d.simX,
        fromY = d.y,
      }
    end

    if remove then
      d.display:removeSelf()
      table.remove(lane.dots, i)
    end
  end

  -- Flies: carried by the scroll plus their own airspeed, wobbling about
  -- their line. Touching one kills -- unless the bird is invincible, in
  -- which case the fly is swatted out of the air instead.
  for i = #lane.flies, 1, -1 do
    local f = lane.flies[i]
    f.simX = f.simX - scrollThisTick - FLY.speed * dt
    f.phase = f.phase + FLY.wobbleSpeed * dt
    f.y = f.baseY + math.sin(f.phase) * FLY.wobble
    f.display.x = laneDisplayX(lane, f.simX)
    f.display.y = f.y
    local buzz = (math.floor(f.phase * 6) % 2 == 0) and 0.5 or 0.2
    f.wings[1].yScale, f.wings[2].yScale = buzz, buzz

    local remove = f.simX < -30
    if not remove and not died
      and math.abs(BIRD_LOCAL_X - f.simX) < FLY.hitR
      and math.abs(lane.bird.y - f.y) < FLY.hitR
    then
      if invincible then
        remove = true
      else
        died = true
      end
    end
    if remove then
      f.display:removeSelf()
      table.remove(lane.flies, i)
    end
  end

  if died then
    lane.alive = false
    lane.bird.rotation = 90
    if not lane.isAI then
      audio.play(hitSound)
    end
  end
end

-- A single flap is a fixed, fairly strong impulse (FLAP_VY) meant for a
-- human tapping irregularly -- worked out on paper (and confirmed with a
-- standalone simulation of this exact physics), one flap swings the bird
-- roughly 60px if uncorrected, which is bigger than the pipe gap's own
-- +/-50px tolerance. That means no amount of clever *timing* of full-power
-- discrete flaps can reliably thread the gap: reactive, predictive, and
-- hysteresis-gated versions were all tried and all failed almost every run
-- in simulation. Instead, the AI flies on a proportional "autopilot" that
-- continuously blends its velocity toward a desired speed proportional to
-- how far it is from the gap center (capped, and eased in over each tick
-- rather than snapping) -- gravity is skipped for this lane in updateLane
-- so this is the sole author of its vertical motion. In 60 simulated
-- matches this reliably ran past 280 pipes (test was capped there) with
-- zero deaths, comfortably past the 5-20 pipe target.
local AI_KP = 4        -- desired speed per pixel of vertical error
local AI_CAP = 300     -- max commanded vertical speed (px/s)
local AI_BLEND = 0.3   -- fraction of the way to desired speed covered per tick
local AI_ANIM_INTERVAL = 0.3 -- just cosmetic: how often to replay the wing flap

-- The autopilot above reacts instantly, which is what made it fly this
-- well in the first place -- but that reads as inhumanly perfect. AI_DELAY_TICKS
-- (declared up with the other constants, since resetLane needs it too) gives
-- it a fixed 100ms reaction lag instead of slowing it down or making it
-- less accurate: each tick's computed correction is queued and only
-- actually applied AI_DELAY_TICKS ticks later, like a human noticing and
-- reacting to the gap slightly after the fact rather than an AI reading
-- the game state instantly.

-- On top of the lag, the target itself rides a slow sine wave instead of
-- sitting still, so the AI visibly bobs up and down in flight rather than
-- gliding to a dead stop on the gap's exact center -- closer to how a
-- human's altitude wanders a bit even while roughly tracking the gap.
-- Amplitude was found by simulation: 28-38px all survived 300/300 trials
-- with zero deaths, while 45px started killing it almost every run, so
-- 32px keeps a comfortable margin below that cliff.
local AI_BOB_AMPLITUDE = 32
-- That 32 was measured against a 50px half-opening. Shaped tips and clamps
-- both leave less than that, so the amplitude is held to the same share of
-- whatever the pipe actually leaves open rather than to the raw number --
-- which also means it tracks pipe_gap_half_height if that is retuned.
local AI_BOB_GAP_RATIO = AI_BOB_AMPLITUDE / GAP_HALF_H
local AI_BOB_SPEED = 3.5 -- radians/sec, ~1.8s per full bob cycle

local function updateAI(lane, dt)
  if not lane.alive then return end

  -- may find nothing at all: the lane is empty whenever the player hasn't
  -- fed it a pipe lately, in which case the autopilot just holds the
  -- resting altitude below
  local target, bestDist = nil, math.huge
  for _, p in ipairs(lane.pipes) do
    local dist = p.simX - BIRD_LOCAL_X
    if dist > -p.halfW and dist < bestDist then
      bestDist = dist
      target = p
    end
  end

  lane.aiBobPhase = lane.aiBobPhase + AI_BOB_SPEED * dt
  -- Wandering 32px inside an opening only 30px from centre to edge is a
  -- guaranteed crash, so the wander is sized off the tightest point of the
  -- pipe being flown at -- a triangle's point, or a clamp at whatever it has
  -- closed to this tick -- and not off the old fixed number.
  local aimY, aimHalf = LANE_H * 0.42, GAP_HALF_H
  if target then aimY, aimHalf = pipeAim(target) end
  -- A breather comes round to its tightest every period, and sizing the
  -- wander off how open it is *this* tick leaves the bird out near the edge
  -- when the jaws come back in -- the harness lost the AI to breathers that
  -- way more than to anything else. So it wanders only as far as the
  -- tightest breath allows.
  if target and target.breathing then
    aimHalf = math.min(aimHalf, target.gapHalfBase * BREATHE.gapMin)
  end
  local amplitude = math.min(AI_BOB_AMPLITUDE, aimHalf * AI_BOB_GAP_RATIO)
  local bob = math.sin(lane.aiBobPhase) * amplitude
  local targetY = aimY + bob

  -- Steer round a fly coming in on its line: aim a clearance above or
  -- below it, whichever side is nearer the opening's middle, held inside
  -- the opening. Skipped while invincible -- the fly can't hurt it then.
  if lane.invincible <= 0 then
    local clear = FLY.hitR + FLY.wobble + 12
    for _, f in ipairs(lane.flies) do
      local ahead = f.simX - BIRD_LOCAL_X
      if ahead > -FLY.hitR and ahead < 200 * LANE_SCALE and math.abs(f.baseY - targetY) < clear then
        local side = (aimY >= f.baseY) and 1 or -1
        targetY = f.baseY + side * clear
        targetY = math.max(aimY - aimHalf * 0.85, math.min(aimY + aimHalf * 0.85, targetY))
        targetY = math.max(CEIL_LIMIT + 10, math.min(LAND_TOP, targetY))
        break
      end
    end
  end

  -- Feed forward how fast the aim point itself is moving. The controller
  -- only pushes in proportion to how far off it is, so against a drifting
  -- column it settles into trailing it -- about 18px behind at full drift
  -- speed, which on top of the bob was enough to put it into a jaw. Only
  -- counted while it is still the same pipe, or switching to the next one
  -- would read as one enormous tick of motion.
  local aimV = 0
  if target and target == lane.aiLastTarget then
    aimV = (aimY - lane.aiLastAimY) / dt
  end
  lane.aiLastTarget, lane.aiLastAimY = target, aimY

  local error = targetY - lane.bird.y
  local desiredV = math.max(-AI_CAP, math.min(AI_CAP, error * AI_KP + aimV))

  table.insert(lane.aiDelayQueue, desiredV)
  local delayedV = table.remove(lane.aiDelayQueue, 1)

  lane.velocityY = lane.velocityY + (delayedV - lane.velocityY) * AI_BLEND

  lane.aiCooldown = lane.aiCooldown - dt
  if lane.aiCooldown <= 0 then
    lane.bird:play()
    lane.aiCooldown = AI_ANIM_INTERVAL
  end
end

-- ---------- Build the two lanes ----------
loadSounds()
loadBestTotal()
loadKeyBindings()
STAGE.loadProgress() -- before the lanes are built, so they open on the right city

local playerLane = newLane(false)
local aiLane = newLane(true)
buildLaneVisuals(playerLane)
buildLaneVisuals(aiLane)

-- position each lane's clipping frame (its local origin is its own center,
-- so x/y here are screen midpoints, not top-left corners). LANE_W already
-- has LANE_GAP subtracted out, so the two frames land exactly LANE_GAP
-- pixels apart with a clean seam in between for the divider below.
playerLane.frame.x = SCREEN_LEFT + LANE_W / 2
playerLane.frame.y = SCREEN_TOP + LANE_H / 2

aiLane.frame.x = SCREEN_LEFT + display.actualContentWidth - LANE_W / 2
aiLane.frame.y = SCREEN_TOP + LANE_H / 2

local laneDivider = display.newRect(SCREEN_LEFT + display.actualContentWidth / 2, SCREEN_TOP + LANE_H / 2, LANE_GAP, LANE_H)
laneDivider:setFillColor(0.04, 0.04, 0.04)

resetLane(playerLane)
resetLane(aiLane)

local function otherLane(lane)
  return lane.isAI and playerLane or aiLane
end

-- ---------- Coin flight (the cross-lane "sent garbage") ----------
-- Each lane's frame is a display.newContainer, which clips its contents, so
-- a coin travelling between lanes cannot live in either lane's group -- it
-- would be cut off at the lane edge. Flights ride in this top-level group
-- instead, created here so it sits directly above both lane frames and the
-- divider, and below every HUD element built further down.
local coinFlightGroup = display.newGroup()

-- Lane-local coordinates out to screen coordinates. A lane frame is centered
-- on screen and its content group is offset by half the lane, which works out
-- to the lane's left edge plus the local x.
local function laneScreenX(lane, localX)
  local laneLeft = lane.isAI
    and (SCREEN_LEFT + display.actualContentWidth - LANE_W)
    or SCREEN_LEFT
  return laneLeft + localX
end

local function laneScreenY(localY)
  return SCREEN_TOP + localY
end

-- Starts the visual for one queued payoff: a coin lifted out of the lane
-- that collected it, at the exact spot it was taken, aimed at the ground at
-- the far right edge of the opposing lane.
local function beginCoinFlight(pending)
  local target = otherLane(pending.from)
  local img = display.newImageRect(coinFlightGroup, "Assets/gold.png", DOT_SIZE, DOT_SIZE)
  pending.flight = {
    display = img,
    x0 = laneScreenX(pending.from, pending.fromSimX),
    y0 = laneScreenY(pending.fromY),
    x1 = laneScreenX(target, LANE_W),
    y1 = laneScreenY(LAND_TOP),
  }
  img.x, img.y = pending.flight.x0, pending.flight.y0
  playCoinSound()
end

-- Advances a flight to `t` -- 0 at the pickup, 1 as the pipe lands. x is a
-- straight run across; y falls toward the ground line while a decaying |sin|
-- lifts it into COIN_FLIGHT_HOPS successively smaller arcs, so it reads as a
-- coin skipping across the screen rather than gliding over it. Both ends are
-- exact: the arc term is zero at t=0 and t=1, leaving y0 and y1 untouched.
local function updateCoinFlight(flight, t)
  local arc = math.abs(math.sin(t * math.pi * COIN_FLIGHT_HOPS)) * COIN_FLIGHT_HOP_HEIGHT * (1 - t)
  flight.display.x = flight.x0 + (flight.x1 - flight.x0) * t
  flight.display.y = flight.y0 + (flight.y1 - flight.y0) * t - arc
  flight.display.rotation = t * 360 * COIN_FLIGHT_SPINS
end

local function endCoinFlight(pending)
  if pending.flight then
    pending.flight.display:removeSelf()
    pending.flight = nil
  end
end

-- Drops every queued payoff along with its coin, so a flight left over from
-- the previous round can't land into a lane that has since been rebuilt or
-- leave its coin stranded mid-screen.
local function clearPendingPipeSpawns()
  for _, pending in ipairs(pendingPipeSpawns) do
    endCoinFlight(pending)
  end
  pendingPipeSpawns = {}
end

-- Counts down to the next steal-dot spawn; re-rolled after each spawn and
-- at the start of every round (see onFlapInput below).
local function rollNextDotSpawnIn()
  return DOT_SPAWN_MIN_INTERVAL + math.random() * (DOT_SPAWN_MAX_INTERVAL - DOT_SPAWN_MIN_INTERVAL)
end
local nextDotSpawnIn = rollNextDotSpawnIn()

-- ---------- Input plumbing (forward-declared; the full body is assigned
-- further down once refreshOverlay exists, but the tap catcher needs to be
-- created now, BELOW the theme button in z-order, so the button keeps
-- getting first claim on taps that land inside it) ----------
local onFlapInput
local finishRound -- forward-declared for the same reason; onFlapInput calls it
local tryDash -- forward-declared too: onKeyEvent (Z / right arrow) calls it before its real body is defined further down
local setDashIndicatorReady -- forward-declared too: onFlapInput resets it to "ready" at the start of every round, before its real body is defined further down

local screenCenterX = SCREEN_LEFT + display.actualContentWidth / 2
local screenCenterY = SCREEN_TOP + LANE_H / 2

-- Guards against Corona's synthetic "tap" event also firing for a
-- right-click (behavior isn't verified here, so this is cheap insurance):
-- a right-click dash marks a brief window during which a "tap" is ignored
-- instead of also triggering a flap.
local ignoreTapUntil = 0

-- Set right after "hold to dash" fires a dash from a held left click, so
-- the "tap" event generated when the button is finally released doesn't
-- also flap. Cleared the moment that one tap is swallowed -- and again at
-- the start of every press, because that swallowing tap does not always
-- arrive. The HUD buttons (theme, KEYS) carry a "tap" listener but no
-- "touch" one, so a press on them still reaches the tapCatcher underneath
-- and arms its hold timer, while the release's tap is claimed by the button
-- and never reaches the handler that would clear this. Holding either of
-- them with hold-to-dash on therefore left the flag set and ate the next
-- genuine flap. Clearing on "began" is safe: the tap that pairs with a
-- press is always delivered before the next press starts.
local holdDashSuppressTap = false

-- True while the keybind settings menu is open; guards every gameplay
-- input listener (tap, key, mouse) further down so a tap/keypress meant for
-- the menu never also flaps or dashes underneath it.
local menuOpen = false

-- Set to "flap"/"dash1"/"dash2" while the menu is waiting for the next
-- keypress to assign to that binding; nil the rest of the time.
local listeningForBinding = nil

-- Forward-declared: the menu UI (built further down) assigns this to update
-- its on-screen key labels after a rebind; onKeyEvent needs to call it
-- before that UI exists yet.
local refreshKeybindLabels

local tapCatcher = display.newRect(screenCenterX, screenCenterY, display.actualContentWidth, LANE_H)
tapCatcher:setFillColor(0, 0, 0, 0)
tapCatcher.isHitTestable = true
tapCatcher:addEventListener("tap", function()
  if menuOpen then
    return true
  end
  if system.getTimer() < ignoreTapUntil then
    return true
  end
  if holdDashSuppressTap then
    holdDashSuppressTap = false
    return true
  end
  onFlapInput()
  return true
end)

-- Touch mirror of onMouseEvent's hold-to-dash timer further down. Corona
-- raises "mouse" events only for a real pointer, so on a phone that timer
-- was never armed and the hold-to-dash option silently did nothing. The flap
-- still comes from the "tap" listener above -- this only watches for a press
-- held long enough to become a dash, and reuses holdDashSuppressTap so the
-- release tap is swallowed exactly the way it is for a mouse.
local holdDashTouchTimer = nil

local function cancelHoldDashTouchTimer()
  if holdDashTouchTimer then
    timer.cancel(holdDashTouchTimer)
    holdDashTouchTimer = nil
  end
end

tapCatcher:addEventListener("touch", function(event)
  if event.phase == "began" then
    cancelHoldDashTouchTimer()
    holdDashSuppressTap = false -- a stale one would eat this press's own tap
    if holdToDashEnabled and not menuOpen then
      holdDashTouchTimer = timer.performWithDelay(holdDashDelayMs, function()
        holdDashTouchTimer = nil
        if tryDash() then
          holdDashSuppressTap = true
        end
      end)
    end
  elseif event.phase == "ended" or event.phase == "cancelled" then
    cancelHoldDashTouchTimer()
  end
  return false
end)

-- ---------- Top-level UI (unflipped, spans the full width) ----------
local bestLabel = display.newText({ text = "BEST " .. match.bestTotal, x = SCREEN_LEFT + 70, y = SCREEN_TOP + 24, font = "Assets/troika.otf", fontSize = 16 })
bestLabel:setFillColor(1, 1, 1)

-- Where the theme toggle used to be: opens the world map, and says which
-- city you are in underneath. A stage now decides the look, so there is no
-- theme left to toggle. Ignored mid-round -- leaving would abandon the match
-- -- and live in STAGE rather than locals of their own.
STAGE.button = display.newImageRect("Assets/map_button.png", 96, 54)
STAGE.button.x = SCREEN_LEFT + display.actualContentWidth - 56
STAGE.button.y = SCREEN_TOP + 34
STAGE.button.alpha = 0.92

STAGE.buttonLabel = display.newText({ text = STAGE.cur().name, x = STAGE.button.x, y = STAGE.button.y + 38, font = "Assets/troika.otf", fontSize = 13 })
STAGE.buttonLabel:setFillColor(1, 1, 1)

STAGE.button:addEventListener("tap", function()
  if match.phase ~= "playing" and not menuOpen then
    STAGE.showMap()
  end
  return true
end)

local overlayBackdrop = display.newRect(screenCenterX, screenCenterY, 640, 240)
overlayBackdrop:setFillColor(0, 0, 0, 0.62)

local overlayTitle = display.newText({ text = "", x = screenCenterX, y = screenCenterY - 60, width = 600, font = "Assets/troika.otf", fontSize = 34, align = "center" })
overlayTitle:setFillColor(1, 1, 1)

local overlaySubtitle = display.newText({ text = "", x = screenCenterX, y = screenCenterY + 25, width = 600, font = "Assets/troika.otf", fontSize = 19, align = "center" })
overlaySubtitle:setFillColor(0.92, 0.92, 0.92)

local function setOverlayVisible(visible)
  overlayBackdrop.isVisible = visible
  overlayTitle.isVisible = visible
  overlaySubtitle.isVisible = visible
end

-- The "spectating" phase and its banner are gone: under the elimination rule
-- a round ends the instant either bird goes down, so there is never an AI run
-- left to watch after the player crashes.
local function refreshOverlay()
  if match.phase == "playing" then
    setOverlayVisible(false)
    return
  end

  setOverlayVisible(true)

  if match.phase == "ready" then
    overlayTitle.text = "STAGE " .. STAGE.current .. ": " .. STAGE.cur().name
    overlaySubtitle.text = "ROUND " .. match.round .. "   -   YOU " .. match.playerWins .. "  -  " .. match.aiWins .. " AI   -   BEST OF 3\nTAP, CLICK, OR PRESS ESC TO START"
  elseif match.phase == "roundover" then
    -- the round goes to whoever is still flying; points don't enter into it
    local tally = "ROUNDS  YOU " .. match.playerWins .. "  -  " .. match.aiWins .. " AI"
    if match.eliminated == "both" then
      overlayTitle.text = "DOUBLE KNOCKOUT!"
      overlaySubtitle.text = "NOBODY TAKES IT   -   " .. tally .. "\n(tap to fly it again)"
    else
      overlayTitle.text = match.eliminated == "ai" and "YOU TAKE ROUND " .. match.round .. "!" or "AI TAKES ROUND " .. match.round
      overlaySubtitle.text = tally .. "\n(tap for round " .. (match.round + 1) .. ")"
    end
  elseif match.phase == "matchover" then
    -- someone always reaches WINS_NEEDED, so there are no ties any more
    local rounds = match.playerWins .. "-" .. match.aiWins
    overlayTitle.text = match.won and "YOU WIN THE RACE " .. rounds .. "!" or "AI WINS THE RACE " .. rounds
    -- what the tap does next depends on how the stage went: a win goes back
    -- to the map (with the next city unlocked), anything else retries it
    local next
    if match.won and STAGE.current == #STAGE.list then
      next = "WORLD TOUR COMPLETE!  tap for the map"
    elseif match.won then
      next = STAGE.cur().name .. " CLEARED!  tap for the map"
    else
      next = "tap to retry " .. STAGE.cur().name
    end
    overlaySubtitle.text = "JUST FOR FUN, POINTS:  YOU " .. match.playerTotal .. "  -  AI " .. match.aiTotal .. "   (best " .. match.bestTotal .. ")\n" .. next
  end
end
refreshOverlay()

-- ---------- Input (real implementation; onFlapInput was forward-declared
-- above so the tap catcher could be wired up before the theme button) ----------
onFlapInput = function()
  if match.phase == "playing" then
    flapLane(playerLane)
    return
  end

  if match.phase == "map" then
    CHAR.fly(STAGE.current) -- Esc (or a tap) on the map flies to the selected city
    return
  end
  if match.phase == "select" then
    CHAR.confirm()
    return
  end
  if match.phase == "flight" or match.phase == "vs" then
    CHAR.skip()
    return
  end

  if match.phase == "matchover" and match.won then
    STAGE.showMap()
    return
  end

  if match.phase == "matchover" then
    match.round = 1
    match.playerTotal = 0
    match.aiTotal = 0
    match.playerWins, match.aiWins = 0, 0
  elseif match.phase == "roundover" then
    match.round = match.round + 1
  end

  resetLane(playerLane)
  resetLane(aiLane)
  setDashIndicatorReady(true)
  roundElapsed = 0 -- the difficulty ramp starts over with every round
  RAMP.real = 0
  nextDotSpawnIn = rollNextDotSpawnIn()
  FLY.rollIn, FLY.rolls = FLY.every, 0 -- and so does the fly chance
  FLY.sdStop()
  clearPendingPipeSpawns()
  match.phase = "playing"
  SND.music(SND.race[STAGE.cur().key])
  audio.play(swooshingSound)
  refreshOverlay()
end

-- Mirrors the mouse's hold-to-dash timer (see onMouseEvent below) but for
-- the flap key: while holdToDashEnabled, pressing it doesn't flap right
-- away -- it waits to see whether the key comes back up before
-- holdDashDelayMs (a tap, so it flaps on "up") or is still down when the
-- timer fires (a hold, so it dashes instead and the eventual "up" is a
-- no-op). flapKeyHeld guards against OS key-repeat re-arming the timer.
local flapKeyHeld = false
local holdDashKeyTimer = nil
local holdDashSuppressFlapKeyUp = false

local function cancelHoldDashKeyTimer()
  if holdDashKeyTimer then
    timer.cancel(holdDashKeyTimer)
    holdDashKeyTimer = nil
  end
end

local function onKeyEvent(event)
  if event.phase == "up" then
    if event.keyName == keyBindings.flap then
      flapKeyHeld = false
      cancelHoldDashKeyTimer()
      local suppressed = holdDashSuppressFlapKeyUp
      holdDashSuppressFlapKeyUp = false
      if not suppressed and not menuOpen and holdToDashEnabled and match.phase == "playing" then
        onFlapInput()
      end
      return true
    end
    return false
  end

  if event.phase ~= "down" then return false end

  if listeningForBinding then
    keyBindings[listeningForBinding] = event.keyName
    saveKeyBindings()
    listeningForBinding = nil
    refreshKeybindLabels()
    return true
  end

  if menuOpen then
    return true -- swallow gameplay keys while the menu is open
  end

  -- the arrow keys walk the route on the world map
  if match.phase == "map" and (event.keyName == "left" or event.keyName == "right") then
    STAGE.select(event.keyName == "left" and -1 or 1)
    return true
  end
  if match.phase == "select" and (event.keyName == "left" or event.keyName == "right") then
    CHAR.select(event.keyName == "left" and -1 or 1)
    return true
  end

  -- Off the field (the map and the ready/round/match screens) the keyboard
  -- moves on with Esc only; the flap key is swallowed so it can't skip past
  -- a summary by accident. Taps and clicks still advance as before.
  if match.phase ~= "playing" then
    if event.keyName == "escape" then
      onFlapInput()
      return true
    end
    return event.keyName == keyBindings.flap
  end

  if event.keyName == keyBindings.flap then
    if not holdToDashEnabled then
      onFlapInput()
      return true
    end
    if not flapKeyHeld then
      flapKeyHeld = true
      cancelHoldDashKeyTimer()
      holdDashKeyTimer = timer.performWithDelay(holdDashDelayMs, function()
        holdDashKeyTimer = nil
        if tryDash() then
          holdDashSuppressFlapKeyUp = true
        end
      end)
    end
    return true
  end
  if event.keyName == keyBindings.dash1 or event.keyName == keyBindings.dash2 then
    tryDash()
    return true
  end
  return false
end
Runtime:addEventListener("key", onKeyEvent)

-- ---------- Right-click dash ----------
-- A phone has no right-click and no Z key, and hold-to-dash is off by
-- default, so without a tappable control the dash is simply unreachable
-- there. This is that control: a finger-sized target sitting *behind* the
-- indicator and its label, both of which have no listeners of their own, so
-- a tap anywhere on the cluster falls through to the one handler here. It is
-- created after the tapCatcher, so it takes the tap rather than flapping.
-- Sized against the visible content width (a portrait phone shows far fewer
-- content units than a 16:9 window) and floored at something a thumb can
-- actually hit.
local DASH_BUTTON_SIZE = math.max(56, math.min(78, display.actualContentWidth * 0.17))
local dashButton = display.newRoundedRect(SCREEN_LEFT + 40, SCREEN_TOP + 82, DASH_BUTTON_SIZE, DASH_BUTTON_SIZE, 12)
dashButton:setFillColor(1, 1, 1, 0.07)
dashButton:setStrokeColor(1, 1, 1, 0.22)
dashButton.strokeWidth = 1
dashButton.isHitTestable = true

-- The dash fires from "touch" (on press), not "tap": returning true here to
-- stop the press also reaching the tapCatcher underneath -- which would arm
-- its hold timer, fire a second dash and leave holdDashSuppressTap set,
-- eating the next genuine flap -- also stops Corona synthesising a "tap" for
-- this object, so a tap listener alone would never run. The "tap" listener
-- below stays as a fallback for any path that delivers a tap without a
-- touch; the dash cooldown makes the duplicate call a no-op.
dashButton:addEventListener("touch", function(event)
  if event.phase == "began" and not menuOpen then
    tryDash()
  end
  return true
end)

dashButton:addEventListener("tap", function()
  if menuOpen then return true end
  tryDash()
  return true
end)

local dashIndicator = display.newCircle(SCREEN_LEFT + 40, SCREEN_TOP + 74, 9)
dashIndicator:setFillColor(0.25, 0.85, 0.3)
dashIndicator:setStrokeColor(0, 0, 0, 0.6)
dashIndicator.strokeWidth = 2

local dashIndicatorLabel = display.newText({ text = "DASH", x = dashIndicator.x, y = dashIndicator.y + 20, font = "Assets/troika.otf", fontSize = 10 })
dashIndicatorLabel:setFillColor(0.85, 0.85, 0.85)

setDashIndicatorReady = function(ready)
  dashIndicator.alpha = 1 -- in case a round boundary landed mid-blink
  if ready then
    dashIndicator:setFillColor(0.25, 0.85, 0.3)
  else
    dashIndicator:setFillColor(0.4, 0.4, 0.4)
  end
end

-- Flashes the indicator a few times right as the cooldown finishes, so the
-- moment the dash becomes available again is obvious rather than just a
-- static color change you might not notice.
local function blinkDashIndicator()
  setDashIndicatorReady(true)
  local blinksLeft = 6
  local function step()
    dashIndicator.alpha = (dashIndicator.alpha < 1) and 1 or 0.15
    blinksLeft = blinksLeft - 1
    if blinksLeft > 0 then
      timer.performWithDelay(80, step)
    else
      dashIndicator.alpha = 1
    end
  end
  step()
end

-- A handful of thin streak rects near the bird, parented into the player's
-- own lane group so they're clipped to it the same as everything else,
-- kicked backward and faded/stretched out to read as a gust of wind.
local function spawnDashWind()
  local birdScreenX = laneDisplayX(playerLane, BIRD_LOCAL_X)
  local birdY = playerLane.bird.y

  for _ = 1, 7 do
    local streak = display.newRect(
      playerLane.group,
      birdScreenX - 6 - math.random(0, 14),
      birdY + math.random(-26, 26),
      math.random(20, 36),
      math.random(2, 3)
    )
    streak:setFillColor(1, 1, 1, 0.35 + math.random() * 0.4)
    streak.rotation = math.random(-10, 10)

    local travel = 55 + math.random(0, 35)
    transition.to(streak, {
      time = 320 + math.random(0, 160),
      delay = math.random(0, 90),
      x = streak.x - travel,
      xScale = 1.8,
      alpha = 0,
      onComplete = function(obj)
        if obj.removeSelf then obj:removeSelf() end
      end,
    })
  end
end

-- Returns true if a dash actually fired, false if it was blocked (menu
-- open, not playing, dead, or still on cooldown) -- callers that need to
-- react only to a real dash (e.g. hold-to-dash deciding whether to swallow
-- the eventual release tap) check this instead of assuming it always fires.
tryDash = function()
  if menuOpen then return false end
  if match.phase ~= "playing" then return false end
  if not playerLane.alive then return false end
  if playerLane.dashCooldownRemaining > 0 then return false end

  -- the world advances under the bird, permanently, instead of the bird
  -- lunging out and snapping back: updateLane spends this down as extra
  -- scroll speed over DASH_TRANSITION_TIME, so it plays out as a quick
  -- burst rather than an instant jump, with nothing given back afterward.
  playerLane.dashRemaining = playerLane.dashRemaining + DASH_DISTANCE
  playerLane.dashCooldownRemaining = DASH_COOLDOWN
  setDashIndicatorReady(false)
  audio.play(swooshingSound)
  spawnDashWind()
  ignoreTapUntil = system.getTimer() + 60
  return true
end

-- VOLT's combo mini-dash: the dash's look and sound, without its cooldown.
CHAR.onMiniDash = function()
  audio.play(swooshingSound)
  spawnDashWind()
end

-- Running timer waiting to see if a left click held down for
-- holdDashDelayMs should turn into a dash; cancelled on release (or a
-- fresh press) so a quick click still just flaps as normal.
local holdDashTimer = nil

local function cancelHoldDashTimer()
  if holdDashTimer then
    timer.cancel(holdDashTimer)
    holdDashTimer = nil
  end
end

local function onMouseEvent(event)
  if event.type == "down" and event.isSecondaryButtonDown then
    tryDash()
    return true
  end

  if event.type == "down" and event.isPrimaryButtonDown and not event.isSecondaryButtonDown then
    cancelHoldDashTimer()
    holdDashSuppressTap = false -- as above: don't carry one press's flag into the next
    if holdToDashEnabled and not menuOpen then
      holdDashTimer = timer.performWithDelay(holdDashDelayMs, function()
        holdDashTimer = nil
        if tryDash() then
          holdDashSuppressTap = true
        end
      end)
    end
    return false
  end

  if event.type == "up" then
    cancelHoldDashTimer()
  end
  return false
end
Runtime:addEventListener("mouse", onMouseEvent)

-- ---------- World map (stage select) ----------
-- A full-screen layer over the lanes, the HUD and the round overlay: the
-- route east around the world drawn over map_world.png, one node per city.
-- Cleared cities are gold, the next one to beat is green, the rest are grey
-- and cannot be picked. Tap a city to select it and again (or PLAY, or the
-- flap key) to race there; the arrow keys move the selection. Built before
-- the keybind menu so the KEYS button still sits on top of it.
--
-- STAGE.unlocked runs one past the last stage once Sydney is beaten, so
-- every city reads as cleared; the playable range is capped separately.
STAGE.lastPlayable = function()
  return math.min(STAGE.unlocked, #STAGE.list)
end

STAGE.map = display.newGroup()
STAGE.nodes = {}
STAGE.route = {}
do
  local g = STAGE.map
  local W, H = display.actualContentWidth, LANE_H

  -- Swallows every press so nothing reaches the lanes underneath.
  local blocker = display.newRect(g, screenCenterX, screenCenterY, W, H)
  blocker:setFillColor(64 / 255, 119 / 255, 161 / 255) -- the map art's ocean, on average
  blocker.isHitTestable = true
  blocker:addEventListener("tap", function()
    if match.phase == "flight" then CHAR.skip() end
    return true
  end)
  blocker:addEventListener("touch", function() return true end)

  -- Fit the map (720x280 art) to the width, leaving room above for the
  -- title and below for the stage info.
  local aspect = 720 / 280 -- map_world.png is now 1440x560, same shape
  local mapW = math.min(W - 40, (H - 170) * aspect)
  local mapH = mapW / aspect
  local left = screenCenterX - mapW / 2
  local top = SCREEN_TOP + 64
  local img = display.newImageRect(g, "Assets/map_world.png", mapW, mapH)
  img.x, img.y = screenCenterX, top + mapH / 2

  -- Equirectangular, 80N to 60S, matching MAP_LAT_TOP/BOTTOM in
  -- tools/make_stages.py.
  STAGE.mapXY = function(lat, lon)
    return left + (lon + 180) / 360 * mapW, top + (80 - lat) / 140 * mapH
  end

  -- left-aligned so it stays clear of the KEYS button at the top centre
  local title = display.newText({ parent = g, text = "WORLD TOUR", x = left, y = SCREEN_TOP + 34, font = "Assets/troika.otf", fontSize = 28 })
  title.anchorX = 0
  title:setFillColor(1, 0.85, 0.25)

  for i = 1, #STAGE.list - 1 do
    local ax, ay = STAGE.mapXY(STAGE.list[i].lat, STAGE.list[i].lon)
    local bx, by = STAGE.mapXY(STAGE.list[i + 1].lat, STAGE.list[i + 1].lon)
    STAGE.route[i] = display.newLine(g, ax, ay, bx, by)
  end

  for i, s in ipairs(STAGE.list) do
    local x, y = STAGE.mapXY(s.lat, s.lon)
    local n = {}
    n.ring = display.newCircle(g, x, y, 17)
    n.ring:setFillColor(0, 0, 0, 0)
    n.ring:setStrokeColor(1, 1, 1)
    n.ring.strokeWidth = 3
    transition.to(n.ring, { time = 700, xScale = 1.2, yScale = 1.2, iterations = -1, transition = easing.continuousLoop })
    n.dot = display.newCircle(g, x, y, 11)
    n.dot:setStrokeColor(0.1, 0.08, 0.05)
    n.dot.strokeWidth = 2
    n.num = display.newText({ parent = g, text = tostring(i), x = x, y = y + 1, font = "Assets/troika.otf", fontSize = 13 })
    n.num:setFillColor(0.1, 0.08, 0.05)
    n.label = display.newText({ parent = g, text = s.name, x = x, y = y + (s.labelUp and -25 or 25), font = "Assets/troika.otf", fontSize = 12 })
    n.label:setFillColor(1, 1, 1)
    -- an invisible, finger-sized target; Paris and Rome sit close enough
    -- that anything bigger would overlap its neighbour's
    local hit = display.newCircle(g, x, y, 18)
    hit:setFillColor(0, 0, 0, 0)
    hit.isHitTestable = true
    hit:addEventListener("tap", function()
      STAGE.pick(i)
      return true
    end)
    STAGE.nodes[i] = n
  end

  -- Stage info and PLAY underneath the map: stacked on a tall screen,
  -- side by side on a wide one.
  local bottom = SCREEN_TOP + H
  local spare = bottom - (top + mapH)
  local infoY, playX, playY
  if spare > 160 then
    infoY, playX, playY = top + mapH + 40, screenCenterX, top + mapH + 105
  else
    infoY, playX, playY = top + mapH + spare / 2 - 14, left + mapW - 60, top + mapH + spare / 2
  end
  STAGE.info = display.newText({ parent = g, text = "", x = screenCenterX, y = infoY, font = "Assets/troika.otf", fontSize = 20 })
  STAGE.info:setFillColor(1, 1, 1)
  STAGE.infoSub = display.newText({ parent = g, text = "", x = screenCenterX, y = infoY + 28, font = "Assets/troika.otf", fontSize = 13 })
  STAGE.infoSub:setFillColor(0.85, 0.9, 0.95)

  local play = display.newRoundedRect(g, playX, playY, 110, 40, 8)
  play:setFillColor(0.2, 0.62, 0.3)
  play:setStrokeColor(1, 1, 1, 0.7)
  play.strokeWidth = 2
  play:addEventListener("tap", function()
    CHAR.fly(STAGE.current)
    return true
  end)
  display.newText({ parent = g, text = "PLAY", x = playX, y = playY, font = "Assets/troika.otf", fontSize = 18 })

  -- DEBUG: opens every city for testing, bottom left opposite PLAY. Saved
  -- like a real unlock (progress.txt), so it lasts across reloads; clearing
  -- the site's data in the browser starts the tour over.
  local dbg = display.newRoundedRect(g, left + 62, playY, 116, 30, 6)
  dbg:setFillColor(0.55, 0.12, 0.12, 0.85)
  dbg:setStrokeColor(1, 0.85, 0.3, 0.8)
  dbg.strokeWidth = 2
  STAGE.debugLabel = display.newText({ parent = g, text = "DEBUG: UNLOCK ALL", x = dbg.x, y = dbg.y, font = "Assets/troika.otf", fontSize = 11 })
  dbg:addEventListener("tap", function()
    if match.phase ~= "map" then return true end
    if STAGE.unlocked < #STAGE.list then
      STAGE.unlocked = #STAGE.list -- every city playable; Sydney stays "next"
      STAGE.saveProgress()
      SND.play("confirm")
      STAGE.refreshMap()
    end
    return true
  end)
end

STAGE.refreshMap = function()
  for i, n in ipairs(STAGE.nodes) do
    if i < STAGE.unlocked then
      n.dot:setFillColor(1, 0.8, 0.2)     -- cleared
    elseif i == STAGE.unlocked then
      n.dot:setFillColor(0.35, 0.85, 0.4) -- next to beat
    else
      n.dot:setFillColor(0.5, 0.5, 0.52)  -- locked
    end
    n.label.alpha = i <= STAGE.unlocked and 1 or 0.5
    n.ring.isVisible = i == STAGE.current
  end
  for i, line in ipairs(STAGE.route) do
    if i < STAGE.unlocked then
      line:setStrokeColor(1, 0.8, 0.2)
      line.strokeWidth = 4
    else
      line:setStrokeColor(1, 1, 1, 0.35)
      line.strokeWidth = 2
    end
  end
  local s = STAGE.cur()
  STAGE.info.text = "STAGE " .. STAGE.current .. ": " .. s.name .. ", " .. s.country
  local status = STAGE.current < STAGE.unlocked and "CLEARED" or "NEXT STOP"
  STAGE.infoSub.text = status .. "   -   DIFFICULTY " .. STAGE.current .. " / " .. #STAGE.list .. "   -   RIVAL: " .. CHAR.list[CHAR.rivalFor(STAGE.current)].name .. "   -   TAP AGAIN OR ESC TO FLY"
  CHAR.badge.fill = { type = "image", filename = CHAR.portrait(CHAR.current) }
  CHAR.badgeText.text = CHAR.cur().name
end

-- Selects city `i`; picking the one already selected plays it.
STAGE.pick = function(i)
  if match.phase == "flight" then CHAR.skip() return end
  if match.phase ~= "map" or i > STAGE.lastPlayable() then return end
  if i == STAGE.current then
    CHAR.fly(i)
    return
  end
  STAGE.current = i
  STAGE.refreshMap()
end

STAGE.select = function(delta)
  SND.play("select")
  STAGE.current = math.max(1, math.min(STAGE.lastPlayable(), STAGE.current + delta))
  STAGE.refreshMap()
end

STAGE.showMap = function()
  -- straight after a win, the selection moves on to the city just unlocked
  if match.won then
    STAGE.current = STAGE.lastPlayable()
    match.won = false
  end
  match.phase = "map"
  SND.music("menu")
  STAGE.map.isVisible = true
  CHAR.park()
  STAGE.refreshMap()
end

-- Leaves the map for a fresh match in city `i`: the lanes are re-skinned
-- and cleared, and the round overlay takes over.
STAGE.enter = function(i)
  STAGE.current = i
  STAGE.map.isVisible = false
  STAGE.buttonLabel.text = STAGE.cur().name
  CHAR.rival = CHAR.rivalFor(i)
  CHAR.applyToLanes()
  SND.music(SND.race[STAGE.cur().key])
  applyThemeToLane(playerLane)
  applyThemeToLane(aiLane)
  resetLane(playerLane)
  resetLane(aiLane)
  clearPendingPipeSpawns()
  match.round = 1
  match.playerTotal = 0
  match.aiTotal = 0
  match.playerWins, match.aiWins = 0, 0
  match.won = false
  match.phase = "ready"
  refreshOverlay()
end

-- ---------- Pilot select, the flight, and the VS screen ----------
-- The game opens on the pilot select screen; picking one goes to the map.
-- Racing a city from the map no longer cuts straight to it: the player's
-- ratcopter flies a dotted arc there from the last city it raced in, then a
-- VS screen puts the two pilots face to face before the round overlay.
-- A tap (or Esc) skips the flight and the VS screen. Phases: "select",
-- "flight" and "vs" join match.phase; gameLoop ignores all three.

-- Swaps both lanes' birds for the current pilots' sprites. A sprite cannot
-- change its image sheet, so each is rebuilt at the old one's z-position.
CHAR.applyToLanes = function()
  for _, lane in ipairs({ playerLane, aiLane }) do
    local old, g = lane.bird, lane.group
    local idx = g.numChildren
    for k = 1, g.numChildren do
      if g[k] == old then idx = k break end
    end
    local b = CHAR.newSprite(g, lane.isAI and CHAR.rival or CHAR.current)
    g:insert(idx, b)
    b.xScale, b.yScale, b.x, b.y = old.xScale, old.yScale, old.x, old.y
    old:removeSelf()
    lane.bird = b
  end
  aiLane.label.text = "AI: " .. CHAR.list[CHAR.rival].name
end

CHAR.screen = display.newGroup()
CHAR.tiles = {}
CHAR.previews = {}
do
  local g = CHAR.screen
  local W, H = display.actualContentWidth, LANE_H
  local top = SCREEN_TOP

  local bg = display.newRect(g, screenCenterX, screenCenterY, W, H)
  bg:setFillColor(0.09, 0.07, 0.16)
  bg.isHitTestable = true
  bg:addEventListener("tap", function() return true end)
  bg:addEventListener("touch", function() return true end)
  for i = -8, 16 do
    local stripe = display.newRect(g, SCREEN_LEFT + i * 80, screenCenterY, 30, H * 1.6)
    stripe.rotation = 25
    stripe:setFillColor(1, 1, 1, 0.035)
  end

  local title = display.newText({ parent = g, text = "SELECT YOUR PILOT", x = screenCenterX, y = top + 38, font = "Assets/troika.otf", fontSize = 30 })
  title:setFillColor(1, 0.85, 0.25)

  -- the highlighted pilot, large, with its card to the right
  local size = math.max(120, math.min(230, H - 310))
  local bigX, bigY = screenCenterX - 210, top + 80 + size / 2
  CHAR.bigFrame = display.newRect(g, bigX, bigY, size + 10, size + 10)
  CHAR.bigFrame.strokeWidth = 5
  CHAR.big = display.newImageRect(g, CHAR.portrait(1), size, size)
  CHAR.big.x, CHAR.big.y = bigX, bigY

  local infoX, infoTop = bigX + size / 2 + 34, bigY - size / 2
  CHAR.nameText = display.newText({ parent = g, text = "", x = infoX, y = infoTop + 22, font = "Assets/troika.otf", fontSize = 40 })
  CHAR.nameText.anchorX = 0
  CHAR.abilityText = display.newText({ parent = g, text = "", x = infoX, y = infoTop + 66, font = "Assets/troika.otf", fontSize = 20 })
  CHAR.abilityText.anchorX = 0
  CHAR.descText = display.newText({ parent = g, text = "", x = infoX, y = infoTop + 88, width = 290, font = "Assets/troika.otf", fontSize = 14 })
  CHAR.descText.anchorX, CHAR.descText.anchorY = 0, 0
  CHAR.descText:setFillColor(0.88, 0.88, 0.95)

  -- LIFT and WEIGHT bars, from the pilot's flap and gravity multipliers
  CHAR.bars = {}
  for k, label in ipairs({ "LIFT", "WEIGHT" }) do
    local y = infoTop + 158 + (k - 1) * 26
    local t = display.newText({ parent = g, text = label, x = infoX, y = y, font = "Assets/troika.otf", fontSize = 13 })
    t.anchorX = 0
    local track = display.newRect(g, infoX + 72, y, 160, 10)
    track.anchorX = 0
    track:setFillColor(1, 1, 1, 0.15)
    local fill = display.newRect(g, infoX + 72, y, 160, 10)
    fill.anchorX = 0
    CHAR.bars[k] = fill
  end

  -- each pilot's flying sprite, shown one at a time, bobbing
  for i = 1, #CHAR.list do
    local s = CHAR.newSprite(g, i, true)
    s.xScale, s.yScale = 0.45, 0.45
    s.x, s.y = infoX + 400, bigY - 10
    transition.to(s, { time = 900, y = s.y + 14, iterations = -1, transition = easing.continuousLoop })
    CHAR.previews[i] = s
  end

  local fly = display.newRoundedRect(g, infoX + 400, bigY + size / 2 - 18, 120, 40, 8)
  fly:setFillColor(0.2, 0.62, 0.3)
  fly:setStrokeColor(1, 1, 1, 0.7)
  fly.strokeWidth = 2
  fly:addEventListener("tap", function()
    CHAR.confirm()
    return true
  end)
  display.newText({ parent = g, text = "FLY!", x = fly.x, y = fly.y, font = "Assets/troika.otf", fontSize = 18 })

  -- the roster row
  local n, tile, gap = #CHAR.list, 92, 16
  local rowY = top + H - 100
  local x0 = screenCenterX - ((n - 1) * (tile + gap)) / 2
  for i, c in ipairs(CHAR.list) do
    local x = x0 + (i - 1) * (tile + gap)
    local back = display.newRect(g, x, rowY, tile + 4, tile + 4)
    back:setFillColor(0, 0, 0, 0.5)
    local img = display.newImageRect(g, CHAR.portrait(i), tile, tile)
    img.x, img.y = x, rowY
    local name = display.newText({ parent = g, text = c.name, x = x, y = rowY + tile / 2 + 14, font = "Assets/troika.otf", fontSize = 13 })
    name:setFillColor(c.color[1], c.color[2], c.color[3])
    img:addEventListener("tap", function()
      CHAR.pick(i)
      return true
    end)
    CHAR.tiles[i] = { x = x, img = img }
  end
  CHAR.cursor = display.newRect(g, x0, rowY, tile + 8, tile + 8)
  CHAR.cursor:setFillColor(0, 0, 0, 0)
  CHAR.cursor:setStrokeColor(1, 0.85, 0.2)
  CHAR.cursor.strokeWidth = 5
  transition.to(CHAR.cursor, { time = 350, alpha = 0.35, iterations = -1, transition = easing.continuousLoop })
  CHAR.cursorTag = display.newText({ parent = g, text = "1P", x = x0, y = rowY - tile / 2 - 14, font = "Assets/troika.otf", fontSize = 15 })
  CHAR.cursorTag:setFillColor(1, 0.85, 0.2)

  local hint = display.newText({ parent = g, text = "LEFT / RIGHT TO CHOOSE   -   TAP AGAIN, FLY!, OR ESC TO CONFIRM", x = screenCenterX, y = top + H - 16, font = "Assets/troika.otf", fontSize = 12 })
  hint:setFillColor(0.75, 0.75, 0.85)
end
CHAR.screen.isVisible = false

CHAR.refresh = function()
  local c = CHAR.cur()
  CHAR.big.fill = { type = "image", filename = CHAR.portrait(CHAR.current) }
  CHAR.bigFrame:setFillColor(c.color[1], c.color[2], c.color[3])
  CHAR.bigFrame:setStrokeColor(1, 1, 1)
  CHAR.nameText.text = c.name
  CHAR.nameText:setFillColor(c.color[1], c.color[2], c.color[3])
  CHAR.abilityText.text = c.ability
  CHAR.descText.text = c.desc
  CHAR.bars[1].width = 160 * math.min(1, c.flap / 1.2)
  CHAR.bars[2].width = 160 * math.min(1, c.gravity / 1.25)
  for _, bar in ipairs(CHAR.bars) do
    bar:setFillColor(c.color[1], c.color[2], c.color[3])
  end
  for i, s in ipairs(CHAR.previews) do
    s.isVisible = i == CHAR.current
    if s.isVisible then s:play() end
  end
  local t = CHAR.tiles[CHAR.current]
  CHAR.cursor.x, CHAR.cursorTag.x = t.x, t.x
end

CHAR.pick = function(i)
  if i == CHAR.current then
    CHAR.confirm()
    return
  end
  CHAR.current = i
  SND.play("select")
  CHAR.refresh()
end

CHAR.select = function(delta)
  CHAR.current = (CHAR.current - 1 + delta) % #CHAR.list + 1
  SND.play("select")
  CHAR.refresh()
end

CHAR.show = function()
  SND.music("menu")
  match.phase = "select"
  STAGE.map.isVisible = false
  CHAR.screen.isVisible = true
  CHAR.refresh()
end

CHAR.confirm = function()
  CHAR.screen.isVisible = false
  SND.play("confirm")
  STAGE.showMap()
end

-- On the map: which pilot you are flying, and a button back to the select
-- screen, top right (the title is top left and KEYS top centre).
do
  local g = STAGE.map
  local x, y = SCREEN_LEFT + display.actualContentWidth - 96, SCREEN_TOP + 34
  local back = display.newRoundedRect(g, x, y, 168, 48, 8)
  back:setFillColor(0, 0, 0, 0.45)
  back:setStrokeColor(1, 1, 1, 0.6)
  back.strokeWidth = 2
  back:addEventListener("tap", function()
    if match.phase == "map" then CHAR.show() end
    return true
  end)
  CHAR.badge = display.newImageRect(g, CHAR.portrait(1), 40, 40)
  CHAR.badge.x, CHAR.badge.y = x - 58, y
  CHAR.badgeText = display.newText({ parent = g, text = "", x = x - 30, y = y - 8, font = "Assets/troika.otf", fontSize = 15 })
  CHAR.badgeText.anchorX = 0
  local sub = display.newText({ parent = g, text = "CHANGE PILOT", x = x - 30, y = y + 11, font = "Assets/troika.otf", fontSize = 10 })
  sub.anchorX = 0
  sub:setFillColor(0.8, 0.85, 0.9)
end

-- The flight. CHAR.parkedAt is the city the ratcopter last flew to; it sits
-- there on the map between races and the next flight leaves from it.
CHAR.trail = display.newGroup()
STAGE.map:insert(CHAR.trail)

CHAR.clearFlight = function()
  if CHAR.flightTimer then timer.cancel(CHAR.flightTimer) CHAR.flightTimer = nil end
  if CHAR.landTimer then timer.cancel(CHAR.landTimer) CHAR.landTimer = nil end
  for k = CHAR.trail.numChildren, 1, -1 do
    CHAR.trail[k]:removeSelf()
  end
  if CHAR.flyer then CHAR.flyer:removeSelf() CHAR.flyer = nil end
end

CHAR.newFlyer = function(x, y)
  CHAR.flyer = CHAR.newSprite(STAGE.map, CHAR.current, true)
  CHAR.flyer:play()
  CHAR.flyer.xScale, CHAR.flyer.yScale = 0.2, 0.2
  CHAR.flyer.x, CHAR.flyer.y = x, y - 22
end

CHAR.park = function()
  CHAR.clearFlight()
  if CHAR.parkedAt then
    local s = STAGE.list[CHAR.parkedAt]
    local x, y = STAGE.mapXY(s.lat, s.lon)
    CHAR.newFlyer(x, y)
  end
end

CHAR.fly = function(i)
  if match.phase ~= "map" then return end
  match.phase = "flight"
  CHAR.flightTo = i
  CHAR.clearFlight()
  local s = STAGE.list[i]
  local bx, by = STAGE.mapXY(s.lat, s.lon)
  local ax, ay
  if CHAR.parkedAt and CHAR.parkedAt ~= i then
    local p = STAGE.list[CHAR.parkedAt]
    ax, ay = STAGE.mapXY(p.lat, p.lon)
  else
    -- first flight (or a re-race): take off from a little way off, toward
    -- the middle of the map so it never starts off the edge
    ax, ay = bx + (bx < screenCenterX and 150 or -150), by + 50
  end
  local dist = math.sqrt((bx - ax) ^ 2 + (by - ay) ^ 2)
  local cx, cy = (ax + bx) / 2, math.min(ay, by) - dist * 0.3 - 20 -- arc up and over
  local duration = math.max(900, math.min(2200, dist * 4))
  CHAR.newFlyer(ax, ay)
  local dir = bx < ax and -1 or 1
  CHAR.flyer.xScale = 0.2 * dir
  SND.play("fly")

  local start = system.getTimer()
  local lastX, lastY = ax, ay
  CHAR.flightTimer = timer.performWithDelay(16, function()
    local t = math.min(1, (system.getTimer() - start) / duration)
    local u = 1 - t
    local x = u * u * ax + 2 * u * t * cx + t * t * bx
    local y = u * u * ay + 2 * u * t * cy + t * t * by
    if (x - lastX) ^ 2 + (y - lastY) ^ 2 > 144 then -- a dot every 12px
      local dot = display.newCircle(CHAR.trail, x, y, 3)
      dot:setFillColor(1, 0.95, 0.6)
      lastX, lastY = x, y
    end
    -- tilt with the climb, then the descent
    local dy = 2 * u * (cy - ay) + 2 * t * (by - cy)
    local dx = 2 * u * (cx - ax) + 2 * t * (bx - cx)
    CHAR.flyer.rotation = math.max(-25, math.min(25, math.deg(math.atan2(dy, math.abs(dx) + 1e-6)) * 0.5)) * dir
    CHAR.flyer.x, CHAR.flyer.y = x, y - 22
    if t >= 1 then
      timer.cancel(CHAR.flightTimer)
      CHAR.flightTimer = nil
      CHAR.flyer.rotation = 0
      CHAR.parkedAt = i
      audio.play(pointSound)
      CHAR.landTimer = timer.performWithDelay(450, function()
        CHAR.landTimer = nil
        CHAR.showVS(i)
      end)
    end
  end, 0)
end

-- VS: your pilot slides in from the left, the city's rival from the right.
CHAR.vs = display.newGroup()
do
  local g = CHAR.vs
  local W, H = display.actualContentWidth, LANE_H
  local bg = display.newRect(g, screenCenterX, screenCenterY, W, H)
  bg:setFillColor(0.04, 0.03, 0.06)
  bg.isHitTestable = true
  bg:addEventListener("tap", function()
    CHAR.skip()
    return true
  end)
  bg:addEventListener("touch", function() return true end)

  -- two slanted halves, blue for you and red for the rival
  local lp = display.newRect(g, screenCenterX - W * 0.3, screenCenterY, W * 0.62, H * 1.5)
  lp.rotation = 12
  lp:setFillColor(0.12, 0.25, 0.6)
  local rp = display.newRect(g, screenCenterX + W * 0.3, screenCenterY, W * 0.62, H * 1.5)
  rp.rotation = 12
  rp:setFillColor(0.6, 0.12, 0.14)

  local size = math.min(260, H - 200)
  CHAR.vsSide = {}
  for k, sx in ipairs({ -1, 1 }) do
    local side = {}
    side.homeX = screenCenterX + sx * W * 0.25
    side.frame = display.newRect(g, side.homeX, screenCenterY - 20, size + 10, size + 10)
    side.img = display.newImageRect(g, CHAR.portrait(1), size, size)
    side.img.x, side.img.y = side.homeX, screenCenterY - 20
    if sx > 0 then side.img.xScale = -1 end -- the rival faces you
    side.name = display.newText({ parent = g, text = "", x = side.homeX, y = screenCenterY + size / 2 + 12, font = "Assets/troika.otf", fontSize = 30 })
    side.tag = display.newText({ parent = g, text = k == 1 and "YOU" or "RIVAL", x = side.homeX, y = screenCenterY - size / 2 - 42, font = "Assets/troika.otf", fontSize = 16 })
    CHAR.vsSide[k] = side
  end

  CHAR.vsShadow = display.newText({ parent = g, text = "VS", x = screenCenterX + 5, y = screenCenterY - 15, font = "Assets/troika.otf", fontSize = 110 })
  CHAR.vsShadow:setFillColor(0, 0, 0, 0.7)
  CHAR.vsText = display.newText({ parent = g, text = "VS", x = screenCenterX, y = screenCenterY - 20, font = "Assets/troika.otf", fontSize = 110 })
  CHAR.vsText:setFillColor(1, 0.85, 0.15)
  CHAR.vsCity = display.newText({ parent = g, text = "", x = screenCenterX, y = SCREEN_TOP + H - 30, font = "Assets/troika.otf", fontSize = 20 })
  CHAR.vsCity:setFillColor(1, 1, 1)
end
CHAR.vs.isVisible = false

CHAR.showVS = function(i)
  match.phase = "vs"
  CHAR.vsStage = i
  CHAR.rival = CHAR.rivalFor(i)
  local W = display.actualContentWidth
  for k, idx in ipairs({ CHAR.current, CHAR.rival }) do
    local c, side = CHAR.list[idx], CHAR.vsSide[k]
    side.img.fill = { type = "image", filename = CHAR.portrait(idx) }
    side.frame:setFillColor(c.color[1], c.color[2], c.color[3])
    side.name.text = c.name
    side.name:setFillColor(c.color[1], c.color[2], c.color[3])
    local from = (k == 1 and -1 or 1) * W * 0.6
    for _, o in ipairs({ side.img, side.frame, side.name, side.tag }) do
      transition.cancel(o)
      o.x = side.homeX + from
      transition.to(o, { time = 380, delay = (k - 1) * 120, x = side.homeX, transition = easing.outBack })
    end
  end
  for _, o in ipairs({ CHAR.vsText, CHAR.vsShadow }) do
    transition.cancel(o)
    o.xScale, o.yScale, o.alpha = 3, 3, 0
    transition.to(o, { time = 260, delay = 480, xScale = 1, yScale = 1, alpha = 1, transition = easing.outQuad })
  end
  local s = STAGE.list[i]
  CHAR.vsCity.text = "STAGE " .. i .. ":  " .. s.name .. ", " .. s.country
  CHAR.vs.isVisible = true
  SND.play("vs")
  CHAR.vsTimer = timer.performWithDelay(2600, function()
    CHAR.vsTimer = nil
    CHAR.skip()
  end)
end

-- A tap or Esc during the flight jumps to VS; during VS, to the race.
CHAR.skip = function()
  if match.phase == "flight" then
    CHAR.clearFlight()
    CHAR.parkedAt = CHAR.flightTo
    CHAR.park()
    CHAR.showVS(CHAR.flightTo)
  elseif match.phase == "vs" then
    if CHAR.vsTimer then timer.cancel(CHAR.vsTimer) CHAR.vsTimer = nil end
    CHAR.vs.isVisible = false
    STAGE.enter(CHAR.vsStage)
  end
end

CHAR.show() -- the game opens on pilot select

-- ---------- Keybind settings menu ----------
-- A small always-visible "KEYS" button that opens a panel of the 3
-- rebindable actions (flap, and the dash's two keys). Tapping a row's
-- CHANGE button puts onKeyEvent into "listening" mode (see
-- listeningForBinding above) so the very next key pressed anywhere becomes
-- that binding. Built last so it renders on top of everything else, same
-- as the theme button.
local keybindButton = display.newRect(screenCenterX, SCREEN_TOP + 20, 70, 28)
keybindButton:setFillColor(0.12, 0.12, 0.12, 0.85)
keybindButton:setStrokeColor(1, 1, 1, 0.5)
keybindButton.strokeWidth = 1
keybindButton.isHitTestable = true

local keybindButtonLabel = display.newText({ text = "KEYS", x = keybindButton.x, y = keybindButton.y, font = "Assets/troika.otf", fontSize = 14 })
keybindButtonLabel:setFillColor(1, 1, 1)

local keybindMenuGroup = display.newGroup()
keybindMenuGroup.isVisible = false

local keybindBackdrop = display.newRect(keybindMenuGroup, screenCenterX, screenCenterY, 460, 430)
keybindBackdrop:setFillColor(0.05, 0.05, 0.05, 0.93)
keybindBackdrop:setStrokeColor(1, 1, 1, 0.4)
keybindBackdrop.strokeWidth = 2

local keybindTitle = display.newText({ parent = keybindMenuGroup, text = "KEY BINDINGS", x = screenCenterX, y = screenCenterY - 105, font = "Assets/troika.otf", fontSize = 22 })
keybindTitle:setFillColor(1, 1, 1)

local keybindHint = display.newText({ parent = keybindMenuGroup, text = "", x = screenCenterX, y = screenCenterY + 150, width = 400, font = "Assets/troika.otf", fontSize = 13, align = "center" })
keybindHint:setFillColor(1, 0.85, 0.25)

local keybindValueTexts = {} -- binding key ("flap"/"dash1"/"dash2") -> its value display text object

local BINDING_ROWS = {
  { key = "flap", label = "FLAP", y = screenCenterY - 55 },
  { key = "dash1", label = "DASH 1", y = screenCenterY - 10 },
  { key = "dash2", label = "DASH 2", y = screenCenterY + 35 },
}

for _, row in ipairs(BINDING_ROWS) do
  local actionText = display.newText({ parent = keybindMenuGroup, text = row.label, x = screenCenterX - 160, y = row.y, font = "Assets/troika.otf", fontSize = 16 })
  actionText.anchorX = 0
  actionText:setFillColor(0.85, 0.85, 0.85)

  local valueText = display.newText({ parent = keybindMenuGroup, text = string.upper(keyBindings[row.key]), x = screenCenterX + 10, y = row.y, font = "Assets/troika.otf", fontSize = 16 })
  valueText:setFillColor(1, 0.85, 0.25)
  keybindValueTexts[row.key] = valueText

  local changeButton = display.newRect(keybindMenuGroup, screenCenterX + 150, row.y, 90, 30)
  changeButton:setFillColor(0.2, 0.2, 0.2)
  changeButton:setStrokeColor(1, 1, 1, 0.4)
  changeButton.strokeWidth = 1
  changeButton.isHitTestable = true

  local changeLabel = display.newText({ parent = keybindMenuGroup, text = "CHANGE", x = changeButton.x, y = changeButton.y, font = "Assets/troika.otf", fontSize = 12 })
  changeLabel:setFillColor(1, 1, 1)

  changeButton:addEventListener("tap", function()
    listeningForBinding = row.key
    keybindHint.text = "PRESS A KEY FOR " .. row.label .. "..."
    return true
  end)
end

-- "Hold to dash" checkbox: holding the flap input (left click or the flap
-- key) down for holdDashDelayMs then fires a dash instead of that input
-- just flapping, handled by the hold timers in onMouseEvent and onKeyEvent.
local holdToDashCheckboxX = screenCenterX - 160 + 9
local holdToDashRowY = screenCenterY + 68

local holdToDashCheckbox = display.newRect(keybindMenuGroup, holdToDashCheckboxX, holdToDashRowY, 18, 18)
holdToDashCheckbox:setStrokeColor(1, 1, 1, 0.6)
holdToDashCheckbox.strokeWidth = 1
holdToDashCheckbox.isHitTestable = true

local holdToDashCheckmark = display.newText({ parent = keybindMenuGroup, text = "X", x = holdToDashCheckboxX, y = holdToDashRowY - 1, font = "Assets/troika.otf", fontSize = 13 })
holdToDashCheckmark:setFillColor(0.25, 0.85, 0.3)

local holdToDashLabel = display.newText({ parent = keybindMenuGroup, text = "HOLD TO DASH", x = holdToDashCheckboxX + 18, y = holdToDashRowY, font = "Assets/troika.otf", fontSize = 14 })
holdToDashLabel.anchorX = 0
holdToDashLabel:setFillColor(0.85, 0.85, 0.85)
holdToDashLabel.isHitTestable = true

local function refreshHoldToDashCheckbox()
  if holdToDashEnabled then
    holdToDashCheckbox:setFillColor(0.15, 0.3, 0.15)
  else
    holdToDashCheckbox:setFillColor(0.12, 0.12, 0.12)
  end
  holdToDashCheckmark.isVisible = holdToDashEnabled
end
refreshHoldToDashCheckbox()

local function toggleHoldToDash()
  holdToDashEnabled = not holdToDashEnabled
  saveKeyBindings()
  refreshHoldToDashCheckbox()
end
holdToDashCheckbox:addEventListener("tap", function()
  toggleHoldToDash()
  return true
end)
holdToDashLabel:addEventListener("tap", function()
  toggleHoldToDash()
  return true
end)

-- Hold-delay slider: drags between HOLD_DASH_DELAY_MIN_MS and
-- HOLD_DASH_DELAY_MAX_MS, snapped to the nearest 10ms. Works from either
-- the handle or a tap/drag anywhere on the track, via Solar2D's "touch"
-- event (fired for mouse drags too, same as everything else in this menu).
local SLIDER_TRACK_LEFT_X = screenCenterX - 160
local SLIDER_TRACK_RIGHT_X = screenCenterX + 160
local SLIDER_TRACK_WIDTH = SLIDER_TRACK_RIGHT_X - SLIDER_TRACK_LEFT_X
local holdDashDelayRowY = screenCenterY + 100
local holdDashDelayTrackY = screenCenterY + 122

local holdDashDelayLabel = display.newText({ parent = keybindMenuGroup, text = "HOLD DELAY", x = SLIDER_TRACK_LEFT_X, y = holdDashDelayRowY, font = "Assets/troika.otf", fontSize = 14 })
holdDashDelayLabel.anchorX = 0
holdDashDelayLabel:setFillColor(0.85, 0.85, 0.85)

local holdDashDelayValueText = display.newText({ parent = keybindMenuGroup, text = "", x = SLIDER_TRACK_RIGHT_X, y = holdDashDelayRowY, font = "Assets/troika.otf", fontSize = 14 })
holdDashDelayValueText.anchorX = 1
holdDashDelayValueText:setFillColor(1, 0.85, 0.25)

local holdDashDelayTrack = display.newRect(keybindMenuGroup, screenCenterX, holdDashDelayTrackY, SLIDER_TRACK_WIDTH, 6)
holdDashDelayTrack:setFillColor(0.25, 0.25, 0.25)
holdDashDelayTrack:setStrokeColor(1, 1, 1, 0.3)
holdDashDelayTrack.strokeWidth = 1
holdDashDelayTrack.isHitTestable = true

local holdDashDelayHandle = display.newCircle(keybindMenuGroup, SLIDER_TRACK_LEFT_X, holdDashDelayTrackY, 9)
holdDashDelayHandle:setFillColor(1, 0.85, 0.25)
holdDashDelayHandle:setStrokeColor(0, 0, 0, 0.6)
holdDashDelayHandle.strokeWidth = 1
holdDashDelayHandle.isHitTestable = true

local function refreshHoldDashDelayUI()
  local fraction = (holdDashDelayMs - HOLD_DASH_DELAY_MIN_MS) / (HOLD_DASH_DELAY_MAX_MS - HOLD_DASH_DELAY_MIN_MS)
  holdDashDelayHandle.x = SLIDER_TRACK_LEFT_X + fraction * SLIDER_TRACK_WIDTH
  holdDashDelayValueText.text = string.format("%.2fs", holdDashDelayMs / 1000)
end
refreshHoldDashDelayUI()

local function setHoldDashDelayFromX(x)
  local clampedX = math.max(SLIDER_TRACK_LEFT_X, math.min(SLIDER_TRACK_RIGHT_X, x))
  local fraction = (clampedX - SLIDER_TRACK_LEFT_X) / SLIDER_TRACK_WIDTH
  local ms = HOLD_DASH_DELAY_MIN_MS + fraction * (HOLD_DASH_DELAY_MAX_MS - HOLD_DASH_DELAY_MIN_MS)
  ms = math.floor(ms / 10 + 0.5) * 10
  holdDashDelayMs = math.max(HOLD_DASH_DELAY_MIN_MS, math.min(HOLD_DASH_DELAY_MAX_MS, ms))
  refreshHoldDashDelayUI()
end

local function onHoldDashDelayTouch(event)
  if event.phase == "began" then
    display.getCurrentStage():setFocus(event.target, event.id)
    event.target.isFocus = true
    setHoldDashDelayFromX(event.x)
  elseif event.target.isFocus then
    if event.phase == "moved" then
      setHoldDashDelayFromX(event.x)
    elseif event.phase == "ended" or event.phase == "cancelled" then
      display.getCurrentStage():setFocus(nil, event.id)
      event.target.isFocus = false
      saveKeyBindings()
    end
  end
  return true
end
holdDashDelayHandle:addEventListener("touch", onHoldDashDelayTouch)
holdDashDelayTrack:addEventListener("touch", onHoldDashDelayTouch)

local keybindCloseButton = display.newRect(keybindMenuGroup, screenCenterX, screenCenterY + 185, 120, 34)
keybindCloseButton:setFillColor(0.3, 0.05, 0.05)
keybindCloseButton:setStrokeColor(1, 1, 1, 0.4)
keybindCloseButton.strokeWidth = 1
keybindCloseButton.isHitTestable = true

local keybindCloseLabel = display.newText({ parent = keybindMenuGroup, text = "CLOSE", x = keybindCloseButton.x, y = keybindCloseButton.y, font = "Assets/troika.otf", fontSize = 15 })
keybindCloseLabel:setFillColor(1, 1, 1)

local function closeKeybindMenu()
  menuOpen = false
  listeningForBinding = nil
  keybindHint.text = ""
  keybindMenuGroup.isVisible = false
end
keybindCloseButton:addEventListener("tap", function()
  closeKeybindMenu()
  return true
end)

keybindButton:addEventListener("tap", function()
  menuOpen = true
  keybindHint.text = ""
  keybindMenuGroup.isVisible = true
  return true
end)

refreshKeybindLabels = function()
  for key, valueText in pairs(keybindValueTexts) do
    valueText.text = string.upper(keyBindings[key])
  end
  keybindHint.text = ""
end

-- ---------- Round bookkeeping ----------
-- Finalizes the round: totals both lanes' scores as they stand at the moment
-- of the crash and moves on to the round/match summary. Under the
-- elimination rule this is called from exactly one place -- the tick on
-- which either bird goes down -- rather than from a spectate/skip path.
finishRound = function()
  match.playerTotal = match.playerTotal + playerLane.score
  match.aiTotal = match.aiTotal + aiLane.score

  -- Both can go down on the same tick: the AI's handicap roll fires while
  -- updateLane is scoring its pipe, which is the same tick the player may
  -- hit something, so "both" is a real outcome and not just a tidy default.
  if not playerLane.alive and not aiLane.alive then
    match.eliminated = "both"
  elseif not playerLane.alive then
    match.eliminated = "you"
  else
    match.eliminated = "ai"
  end

  if match.eliminated == "ai" then
    match.playerWins = match.playerWins + 1
  elseif match.eliminated == "you" then
    match.aiWins = match.aiWins + 1
  end

  if match.playerWins >= WINS_NEEDED or match.aiWins >= WINS_NEEDED then
    match.phase = "matchover"
    -- Taking the match clears the stage and unlocks the next city.
    -- Replaying an already-cleared city unlocks nothing new.
    match.won = match.playerWins > match.aiWins
    SND.music(match.won and "win" or "lose")
    if match.won and STAGE.current == STAGE.unlocked then
      STAGE.unlocked = STAGE.unlocked + 1
      STAGE.saveProgress()
    end
    if match.playerTotal > match.bestTotal then
      match.bestTotal = match.playerTotal
      saveBestTotal()
      bestLabel.text = "BEST " .. match.bestTotal
    end
  else
    match.phase = "roundover"
  end
  FLY.sdStop() -- take the banner down before the result overlay
  refreshOverlay()
end

-- ---------- Sudden death ----------
-- Turned on by gameLoop at FLY.sd.at, off again when the round ends.
FLY.sdStart = function()
  FLY.sd.on, FLY.sd.spawnIn = true, 0
  SND.play("vs")
  local g = display.newGroup()
  local y = SCREEN_TOP + 70
  local shadow = display.newText({ parent = g, text = "SUDDEN DEATH", x = screenCenterX + 4, y = y + 4, font = "Assets/troika.otf", fontSize = 46 })
  shadow:setFillColor(0.15, 0, 0.05)
  local t = display.newText({ parent = g, text = "SUDDEN DEATH", x = screenCenterX, y = y, font = "Assets/troika.otf", fontSize = 46 })
  t:setFillColor(1, 0.25, 0.2)
  local sub = display.newText({ parent = g, text = "DODGE THE FLIES!", x = screenCenterX, y = y + 38, font = "Assets/troika.otf", fontSize = 18 })
  sub:setFillColor(1, 0.9, 0.6)
  g:toFront()
  -- slam in, then settle to a small pulsing tag that stays up for the round
  g.xScale, g.yScale = 2.2, 2.2
  g.x, g.y = screenCenterX * (1 - 2.2), y * (1 - 2.2)
  transition.to(g, { time = 300, xScale = 1, yScale = 1, x = 0, y = 0, transition = easing.outBack })
  FLY.sdBanner = g
  FLY.sdPulse = timer.performWithDelay(400, function()
    if FLY.sdBanner then t.alpha = (t.alpha < 1) and 1 or 0.55 end
  end, 0)
end

FLY.sdStop = function()
  FLY.sd.on = false
  if FLY.sdPulse then timer.cancel(FLY.sdPulse); FLY.sdPulse = nil end
  if FLY.sdBanner then
    transition.cancel(FLY.sdBanner)
    FLY.sdBanner:removeSelf()
    FLY.sdBanner = nil
  end
end

-- ---------- Main loop ----------
local function gameLoop()
  if menuOpen then return end -- freeze the action while the keybind menu is open
  -- Nothing ticks outside a live round: the payoff/flight pass below is part
  -- of the action too, so it stops with the rest of it rather than bouncing
  -- coins across a finished round's overlay and dropping pipes into two
  -- frozen lanes. Whatever is still queued is destroyed by
  -- clearPendingPipeSpawns when the next round starts.
  if match.phase ~= "playing" then return end

  roundElapsed = roundElapsed + TICK_DT * STAGE.cur().ramp -- later stages run the ramp faster
  RAMP.real = RAMP.real + TICK_DT

  if not FLY.sd.on and RAMP.real >= FLY.sd.at then
    FLY.sdStart()
  end

  nextDotSpawnIn = nextDotSpawnIn - TICK_DT
  if nextDotSpawnIn <= 0 and not FLY.sd.on then -- no coins in sudden death
    nextDotSpawnIn = rollNextDotSpawnIn()
    local targetLane = (math.random() < 0.5) and playerLane or aiLane
    if targetLane.alive then
      spawnDot(targetLane, math.random() < STAR.chance)
    end
  end

  -- Fly roll: real seconds rather than the stage-scaled ramp clock, so it
  -- is every FLY.every seconds on every stage.
  if FLY.sd.on then
    FLY.sd.spawnIn = FLY.sd.spawnIn - TICK_DT
    if FLY.sd.spawnIn <= 0 then
      FLY.sd.spawnIn = rampLerp(RAMP.real, FLY.sd.at, FLY.sd.at + FLY.sd.ramp, FLY.sd.every, FLY.sd.everyMin)
      local y = CEIL_LIMIT + 30 + math.random() * (LAND_TOP - CEIL_LIMIT - 60)
      FLY.spawn(playerLane, y)
      FLY.spawn(aiLane, y)
    end
  end
  FLY.rollIn = FLY.rollIn - TICK_DT
  if FLY.rollIn <= 0 and not FLY.sd.on then
    FLY.rollIn = FLY.rollIn + FLY.every
    FLY.rolls = FLY.rolls + 1
    local chance = math.min(FLY.chanceMax, FLY.chanceStart + FLY.chanceStep * (FLY.rolls - 1))
    if math.random() < chance then
      local y = CEIL_LIMIT + 30 + math.random() * (LAND_TOP - CEIL_LIMIT - 60)
      FLY.spawn(playerLane, y)
      FLY.spawn(aiLane, y)
    end
  end

  local dashWasOnCooldown = playerLane.dashCooldownRemaining > 0
  updateLane(playerLane, TICK_DT)
  if dashWasOnCooldown and playerLane.dashCooldownRemaining <= 0 then
    blinkDashIndicator()
  end

  if aiLane.alive then
    updateAI(aiLane, TICK_DT)
  end
  updateLane(aiLane, TICK_DT)

  -- Elimination: the first crash ends the round for BOTH lanes. Leaving
  -- "playing" is what stops them -- nothing calls updateLane outside this
  -- branch any more -- so the survivor freezes exactly where it was
  -- instead of flying on alone.
  if not playerLane.alive or not aiLane.alive then
    finishRound()
    return
  end

  -- Delayed coin payoffs: the collected coin bounces across to the opposing
  -- lane over COIN_PIPE_DELAY, and the pipe is generated at the moment it
  -- lands. Walked back-to-front so a payoff can be dropped as it fires.
  for i = #pendingPipeSpawns, 1, -1 do
    local pending = pendingPipeSpawns[i]
    if not pending.flight then
      beginCoinFlight(pending) -- first tick this payoff has been seen
    end
    pending.remaining = pending.remaining - TICK_DT
    updateCoinFlight(pending.flight, 1 - math.max(0, pending.remaining) / COIN_PIPE_DELAY)
    if pending.remaining <= 0 then
      endCoinFlight(pending)
      spawnPipe(otherLane(pending.from))
      table.remove(pendingPipeSpawns, i)
    end
  end
end

local gameLoopTimer = timer.performWithDelay(25, gameLoop, 0)

end -- main()

-- The layout is built exactly once, from display.actualContentWidth/Height,
-- and nothing repositions afterwards -- so those have to be the *settled*
-- values. Deferring one frame (what this used to do) is enough on desktop,
-- but not in a mobile browser: the canvas there was measured stepping
-- 300x150 -> 412x618 -> 412x880 across the first second, and laying out
-- against the middle reading puts the real left edge ~86px inside where the
-- game thinks it is. The lanes still look about right, but everything
-- anchored to SCREEN_LEFT -- the BEST label, and the dash control -- slides
-- off the screen, which is what made the dash unreachable on a phone.
--
-- So poll until the size stops changing before building anything, with a
-- hard cap so a pathological resize loop can still boot the game.
local LAYOUT_POLL_MS = 50
local LAYOUT_STABLE_SAMPLES = 3 -- consecutive identical readings
-- Stability alone isn't enough: the canvas sits at its 300x150 default for
-- the first few hundred milliseconds, which reads as perfectly stable and
-- would boot the layout against the placeholder -- the very thing this is
-- meant to avoid. So don't accept any reading before this floor.
local LAYOUT_MIN_WAIT_MS = 400
local LAYOUT_MAX_WAIT_MS = 3000

local lastW, lastH, stableCount, waited = nil, nil, 0, 0
local layoutWaitTimer
layoutWaitTimer = timer.performWithDelay(LAYOUT_POLL_MS, function()
  local w, h = display.actualContentWidth, display.actualContentHeight
  if w == lastW and h == lastH then
    stableCount = stableCount + 1
  else
    stableCount, lastW, lastH = 0, w, h
  end
  waited = waited + LAYOUT_POLL_MS

  local settled = stableCount >= LAYOUT_STABLE_SAMPLES and waited >= LAYOUT_MIN_WAIT_MS
  if settled or waited >= LAYOUT_MAX_WAIT_MS then
    timer.cancel(layoutWaitTimer)
    main()
  end
end, 0)
