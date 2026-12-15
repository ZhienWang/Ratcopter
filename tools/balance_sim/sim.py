"""Headless Ratcopter balance harness.

Runs the real mainGame/main.lua under Lua 5.1 (via lupa) against the stubbed
Solar2D calls in stub.lua, then plays rounds with the player bot in bot.lua
against the game's own AI and prints per-round averages. Nothing is drawn;
the game loop is ticked directly at its own 25ms step.

    python tools/balance_sim/sim.py mainGame 400 [seed]

To try other settings, copy main.lua and gameSetting.csv to a scratch folder,
edit them there and point this at that folder.
"""
import sys, os, json
import lupa.lua51 as L

src_dir, rounds = sys.argv[1], int(sys.argv[2])
seed = int(sys.argv[3]) if len(sys.argv) > 3 else 1
here = os.path.dirname(os.path.abspath(__file__))
lua = L.LuaRuntime(unpack_returned_tuples=True)
lua.execute(f"STUB_ROOT = {json.dumps(src_dir)}")
lua.execute(open(os.path.join(here, "stub.lua")).read())
code = open(os.path.join(src_dir, "main.lua")).read()
hook = "local gameLoopTimer = timer.performWithDelay(25, gameLoop, 0)"
assert hook in code
code = code.replace(hook, """__H = { gameLoop = gameLoop, P = playerLane, A = aiLane, match = match,
  start = onFlapInput, aim = pipeAim, BX = BIRD_LOCAL_X, flap = flapLane, LANE_H = LANE_H,
  CEIL = CEIL_LIMIT, GROUND = GROUND_LIMIT, elapsed = function() return roundElapsed end }""")
code = code.replace("math.randomseed(os.time())", "math.randomseed(STUB_SEED)")
code += "\nmain()\n"
lua.execute(f"STUB_SEED = {seed}")
lua.execute(code)
lua.execute(open(os.path.join(here, "bot.lua")).read())
res = lua.eval(f"run_rounds({rounds})")
print(res)
