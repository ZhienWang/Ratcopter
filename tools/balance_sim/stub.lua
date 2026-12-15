-- Minimal Solar2D stand-in: enough for main.lua to build and tick headless.
local METHODS = {}
for _, m in ipairs({"removeSelf","setFillColor","setStrokeColor","play","pause","addEventListener",
  "removeEventListener","toFront","toBack","setFocus","setSequence","setFrame"}) do
  METHODS[m] = function() end
end
local function newObj(parent)
  local o = setmetatable({ x = 0, y = 0, xScale = 1, yScale = 1, alpha = 1, rotation = 0, isVisible = true, children = {} },
    { __index = METHODS })
  o.insert = function(self, a, b) local c = b or a; if type(c) == "table" then c.parent = self end end
  o.removeSelf = function(self) self.removed = true end
  if type(parent) == "table" and parent.insert then parent:insert(o) end
  return o
end
display = {
  actualContentWidth = 960, actualContentHeight = 540, screenOriginX = 0, screenOriginY = 0,
  contentWidth = 960, contentHeight = 540, contentCenterX = 480, contentCenterY = 270,
}
STUB_IMAGES = {}
function display.newGroup() return newObj() end
function display.newContainer() return newObj() end
function display.newImageRect(p, f, w, h)
  if type(p) == "string" then f = p; p = nil end
  STUB_IMAGES[f] = (STUB_IMAGES[f] or 0) + 1
  local o = newObj(p); o.file = f; return o end
function display.newRect(p, ...) return newObj(type(p) == "table" and p or nil) end
display.newRoundedRect = display.newRect
display.newCircle = display.newRect
function display.newText(opts) local o = newObj(opts and opts.parent); o.text = opts and opts.text or ""; return o end
function display.newSprite(p) return newObj(p) end
function display.getCurrentStage() return newObj() end
graphics = { newImageSheet = function() return {} end }
audio = { loadSound = function() return {} end, play = function() end, stop = function() end,
  reserveChannels = function() end, setVolume = function() end }
STUB_T = 0
system = { getTimer = function() return STUB_T end, ResourceDirectory = "res", DocumentsDirectory = "doc",
  pathForFile = function(f, d) if d == "res" then return STUB_ROOT .. "/" .. f end return "/tmp/ratstub_" .. f end }
STUB_TIMERS = {}
timer = { performWithDelay = function(ms, fn, n) local t = { fn = fn, ms = ms }; STUB_TIMERS[#STUB_TIMERS + 1] = t; return t end,
  cancel = function(t) if t then t.cancelled = true end end }
transition = { to = function() end }
easing = {}
native = { setProperty = function() end }
Runtime = { addEventListener = function() end, removeEventListener = function() end }
