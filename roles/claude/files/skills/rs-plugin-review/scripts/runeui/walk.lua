-- Plays RuneUI through the fake client the same way every time, so two versions compare step by step. After each step
-- it prints a hash of what is drawn, what of the game is changed and what is saved. compare.sh runs it.
--
-- Usage: WALK_MODE=<mode> lua5.4 ../fake_client.lua <plugin dir> walk.lua, from this folder's path in WALK_HERE.
--   sweep   opens every page and tab once and the guided setup, goes through a boss fight with late frames, then edits
--   random  WALK_STEPS random clicks, drags, typing and game changes, chosen by WALK_SEED. Another mouse button, the
--           game's menu, the wheel, Esc or a game change comes in the middle of every second drag or so
--   budget  the writes, client reads and KB of each handler on a tick where nothing changed, at rest, in a fight and in
--           a crowd of 200, then those of a tick with a cast and how often it built the cooldown bars, then the KB held
--           before and after every page of the options has been open
-- WALK_DB starts from a saved file with the names over players turned on, which new players have off, WALK_SAVE writes
-- one, and WALK_DUMP=<step> writes what a step drew to WALK_OUT.
local HERE = os.getenv("WALK_HERE")
-- The files that build the sidebar's rows, the second in versions up to 1.0.0, and the tabs over a page. What they
-- built says which pages there are, so change these when one of the files is renamed.
local ROWS, TABS = { "/modulelist%.lua", "/pagenav%.lua" }, { "/tabstrip%.lua" }
-- The file whose update builds the cooldown bars.
local BARS = "^src/hud/cooldownbars%.lua"
-- The window the fake client gives the plugin.
local SCREEN_W, SCREEN_H = 1710, 1041
local MODE = os.getenv("WALK_MODE") or "sweep"
local STEPS = tonumber(os.getenv("WALK_STEPS") or "80")
local DUMP = os.getenv("WALK_DUMP")
local seed = tonumber(os.getenv("WALK_SEED") or "1")
-- What every Event.Draw is sent, as the client does: the seconds since the last frame.
local FRAME = { timeDeltaSecs = 0.03 }
-- The logic ticks before a late frame, 0.3 s of them.
local LATE_TICKS = 15

return function(fake)
  if MODE ~= "budget" then fake.repeatable() end
  local dataOf = fake.dataOf
  ui.SelectionChangeEvent = { SELECTED = 1, UNSELECTED = 0 }
  local world = dofile(HERE .. "/world.lua")(fake)
  local C, I = id.Component, id.Interface
  local st = function(c) return c & 0xFFFF end

  -- Saved data to start from, and a literal of a saved table.
  local from = os.getenv("WALK_DB")
  if from then
    local function name(t)
      for k, v in pairs(t) do
        if type(v) == "table" then name(v) elseif k == "plates" or k == "nameplates" then t[k] = true end
      end
    end
    for k, v in pairs(dofile(from)) do fake.db[k] = v end
    name(fake.db)
  end
  local function literal(v)
    if type(v) == "table" then
      local out = {}
      for _, k in ipairs(fake.sortedKeys(v)) do out[#out + 1] = "[" .. literal(k) .. "]=" .. literal(v[k]) end
      return "{" .. table.concat(out, ",") .. "}"
    end
    if type(v) == "number" then return string.format("%.17g", v) .. (math.type(v) == "float" and "" or "") end
    return type(v) == "string" and string.format("%q", v) or tostring(v)
  end

  -- Random numbers and digests -------------------------------------------------------------------------------
  local state = seed * 7919 + 17
  local function rnd(n)
    state = (state * 1103515245 + 12345) % 2147483648
    return (state >> 8) % n + 1
  end
  local SKIP = { hooks = true, children = true, parent = true, source = true, before = true, x = true, y = true,
    anchorX = true, anchorY = true, posArgs = true, sizeArgs = true, width = true, height = true, kind = true,
    destroyed = true, hidden = true, ops = true, calls = true, entry = true, undrawn = true, key = true }
  local str
  local function num(v)
    if math.type(v) == "float" and v == math.floor(v) then return string.format("%d", v) end
    return math.type(v) == "float" and string.format("%.4f", v) or tostring(v)
  end
  function str(v, depth)
    if type(v) == "number" then return num(v) end
    if type(v) == "table" then
      if dataOf[v] then
        local d, out = dataOf[v], {}
        for _, k in ipairs(fake.sortedKeys(d)) do
          if not SKIP[k] then out[#out + 1] = k .. "=" .. str(d[k]) end
        end
        return d.kind .. "{" .. table.concat(out, ",") .. "}"
      end
      local mt = getmetatable(v)
      if mt and mt.__tostring then return tostring(v) end
      if (depth or 0) > 8 then return "..." end
      local out = {}
      for _, k in ipairs(fake.sortedKeys(v)) do
        if type(k) ~= "table" and type(v[k]) ~= "function" then out[#out + 1] = tostring(k) .. "=" .. str(v[k], (depth or 0) + 1) end
      end
      return "{" .. table.concat(out, ",") .. "}"
    end
    return type(v) == "function" and "fn" or tostring(v)
  end
  local function hookNames(d)
    return table.concat(fake.sortedKeys(d.hooks), "+")
  end
  -- A component's own line for the tree and for the paint, which leaves out its place in its parent.
  local buildLine
  local function line(c, d, painted)
    local cached = fake.described[c]
    if cached == nil then
      cached = { tree = buildLine(d) }
      if d.kind ~= "Layer" and d.kind ~= "pluginLayer" then
        local pos, size = d.posArgs, d.sizeArgs
        d.posArgs, d.sizeArgs = nil, nil
        cached.paint = buildLine(d)
        d.posArgs, d.sizeArgs = pos, size
      end
      fake.described[c] = cached
    end
    return painted and cached.paint or cached.tree
  end
  function buildLine(d)
    local out = { d.kind, str(d.posArgs or {}), str(d.sizeArgs or { d.width, d.height }), hookNames(d) }
    for _, k in ipairs(fake.sortedKeys(d)) do
      if not SKIP[k] and not (k == "alpha" and d[k] == 1) then out[#out + 1] = k .. "=" .. str(d[k]) end
    end
    if d.calls then out[#out + 1] = str(d.calls) end
    if d.ops then out[#out + 1] = str(d.ops) end
    return table.concat(out, " ")
  end
  local function walk(c, depth, lines)
    local d = dataOf[c]
    if d.hidden or d.destroyed then return nil end
    local own = {}
    for _, child in ipairs(d.children) do
      local text = walk(child, depth + 1, lines)
      if text then own[#own + 1] = text end
    end
    lines.n = lines.n + 1
    local me = string.rep(" ", depth) .. line(c, d)
    if #own == 0 then return me end
    lines.ordered[#lines.ordered + 1] = table.concat(own, "\n")
    table.sort(own)
    return me .. "\n" .. table.concat(own, "\n")
  end
  -- Every shown component but layers at its place on the screen, so a change of nesting alone does not show.
  local function paint()
    local out = {}
    local function visit(c)
      local d = dataOf[c]
      if d.hidden or d.destroyed then return end
      if d.kind ~= "Layer" and d.kind ~= "pluginLayer" then
        local at = c.xyGlobal
        out[#out + 1] = num(at.x) .. "," .. num(at.y) .. "," .. num(d.width) .. "," .. num(d.height) .. " " .. line(c, d, true)
      end
      for _, child in ipairs(d.children) do visit(child) end
    end
    visit(fake.root); visit(fake.top); visit(fake.bottom)
    table.sort(out)
    return table.concat(out, "\n")
  end
  local function digest(s)
    local h, n = 5381, #s
    local whole = n - n % 8
    for i = 1, whole, 8 do
      h = (h ~ string.unpack("<i8", s, i)) * 0x100000001b3
      h = h ~ (h >> 29)
    end
    for i = whole + 1, n do h = (h ~ s:byte(i)) * 0x100000001b3 end
    return string.format("%012x", (h ~ (h >> 32)) & 0xFFFFFFFFFFFF)
  end
  -- The last text and hash of each section, since most steps leave some sections alone.
  local lastText, lastHash = {}, {}
  local function hash(s, section)
    if lastText[section] ~= s then
      lastText[section], lastHash[section] = s, digest(s)
    end
    return lastHash[section]
  end
  local ribbonLayer
  local stepNo = 0
  local function snapshot(label)
    if MODE == "budget" then return end
    stepNo = stepNo + 1
    local lines = { n = 0, ordered = {} }
    local tree = (walk(fake.root, 0, lines) or "") .. "\n== top\n" .. (walk(fake.top, 0, lines) or "") .. "\n== bottom\n" .. (walk(fake.bottom, 0, lines) or "")
    local game = {}
    for _, k in ipairs(fake.sortedKeys(fake.gameComponents)) do
      local d = dataOf[fake.gameComponents[k]]
      for _, f in ipairs(fake.sortedKeys(d.before)) do game[#game + 1] = k .. "." .. f .. "=" .. str(d[f]) end
    end
    local saved = str(fake.db)
    local order = table.concat(lines.ordered, "\n")
    local painted = paint()
    print(string.format("%s|%s|n%d|paint %s|draw %s|game %s|db %s|order %s", string.format("%03d", stepNo), label, lines.n, hash(painted, 1), hash(tree, 2), hash(table.concat(game, "\n"), 3), hash(saved, 4), hash(order, 5)))
    if DUMP == "all" or DUMP == tostring(stepNo) then
      local f = io.open(os.getenv("WALK_OUT") .. "." .. stepNo .. ".txt", "w")
      f:write(painted, "\n== tree\n", tree, "\n== game\n", table.concat(game, "\n"), "\n== db\n", (saved:gsub(",", ",\n")), "\n")
      f:close()
    end
  end
  local errors = 0
  local function try(what, fn, ...)
    local ok, err = xpcall(fn, function(e) return debug.traceback(e, 2) end, ...)
    if not ok then
      errors = errors + 1
      print("ERROR " .. what .. ": " .. tostring(err):gsub("\n", "\n   "))
    end
    return ok
  end
  fake.top = ui.Layer.new(nil); fake.bottom = ui.Layer.new(nil)
  for _, c in ipairs({ fake.top, fake.bottom }) do dataOf[c].width, dataOf[c].height = SCREEN_W, SCREEN_H end
  fake.quiet = true
  local function measured(kind, fn)
    local s = fake.measure(kind, fn)
    return s.writes, s.reads
  end
  local function logic(label, n)
    for _ = 1, n do try(label .. " logic", fake.fire, "Logic", { logicTick = 1 }) end
  end
  -- Whether the first frame after the next server tick comes late, as on a slow computer.
  local late = false
  local function settle(label)
    logic(label, 1)
    try(label .. " tick", fake.fire, "ServerLogic")
    if late then logic(label .. " late", LATE_TICKS) end
    late = false
    try(label .. " draw", fake.fire, "Draw", FRAME)
    try(label .. " logic", fake.fire, "Logic", { logicTick = 2 })
    try(label .. " hover", fake.hover)
    snapshot(label)
  end
  -- The steady tick bar: a second tick, frame and logic tick with nothing changed, then a tick whose frame comes late.
  local function steady(label)
    if MODE == "budget" then return end
    logic("ease", 40)
    try(label, fake.fire, "ServerLogic"); try(label, fake.fire, "Draw", FRAME); try(label, fake.fire, "Logic", {})
    local w1, r1 = measured("s", function() try(label, fake.fire, "ServerLogic") end)
    local w2, r2 = measured("d", function() try(label, fake.fire, "Draw", FRAME) end)
    local w3, r3 = measured("l", function() try(label, fake.fire, "Logic", {}) end)
    local w4, r4 = measured("d2", function() try(label, fake.fire, "Draw", FRAME) end)
    local w5, r5 = measured("late", function()
      try(label, fake.fire, "ServerLogic")
      logic(label, LATE_TICKS)
      try(label, fake.fire, "Draw", FRAME)
    end)
    print(string.format("STEADY %s tick %d/%d draw %d/%d logic %d/%d frame %d/%d late %d/%d", label, w1, r1, w2, r2, w3, r3,
      w4, r4, w5, r5))
  end

  try("load", fake.load)
  for _ = 1, 12 do try("books", fake.fire, "ServerLogic"); try("books", fake.fire, "Draw", FRAME) end
  settle("loaded")
  steady("loaded")
  ribbonLayer = fake.ribbon("ribbon")

  -- Actions --------------------------------------------------------------------------------------------------
  local function candidates(filter)
    local list = {}
    local function visit(c)
      local d = dataOf[c]
      if d.hidden or d.destroyed then return end
      if next(d.hooks) and (d.enabled ~= false) and filter(c, d) then
        local at = c.xyGlobal
        list[#list + 1] = { c = c, key = string.format("%s %s %s %s %s %s %s", num(at.x), num(at.y), num(d.width), num(d.height), hookNames(d), d.kind, tostring(d.label or d.content or "")) }
      end
      for _, child in ipairs(d.children) do visit(child) end
    end
    visit(fake.root); visit(fake.top); visit(ribbonLayer)
    table.sort(list, function(a, b) return a.key < b.key end)
    return list
  end
  local function call(c, hook, ...)
    if not fake.shown(c) then return end
    for _, ref in ipairs(fake.sortedKeys(dataOf[c].hooks[hook] or {})) do
      fake.runCallback(c, dataOf[c].hooks[hook][ref], ...)
    end
  end
  -- The root layer c is on, or nil for one on the ribbon's, which the mouse does not know.
  local function rootOf(c)
    while dataOf[c].parent do c = dataOf[c].parent end
    return c ~= ribbonLayer and c or nil
  end
  local TEXTS = { "12", "", "abc", "-5", "over", "1000", "ff8800", "sun", "3", "bow", "40", "Necro" }
  local function moveTo(label, x, y)
    try(label .. " move", fake.moveTo, clamp(x, 0, SCREEN_W - 1) // 1, clamp(y, 0, SCREEN_H - 1) // 1)
  end
  local function frame()
    try("frame draw", fake.fire, "Draw", FRAME)
    try("frame logic", fake.fire, "Logic", { logicTick = 1 })
    try("frame hover", fake.hover)
  end
  local function key(name)
    try("key " .. name, fake.fire, "KeyDown", { gameKey = GameKey[name] })
    try("key " .. name, fake.fire, "KeyUp", { gameKey = GameKey[name] })
  end
  local tickNo = 0
  -- A cast of name, an ability, which starts its cooldown of so many ticks and the global one.
  local function cast(name, ticks)
    fake.varChange("VarPlayer", "COMBATV2_COOLDOWN_" .. name .. "_START", 0, tickNo + 1000)
    fake.varChange("VarPlayer", "COMBATV2_COOLDOWN_" .. name .. "_END", 0, tickNo + 1000 + ticks)
    fake.varChange("VarPlayer", "COMBATV2_GLOBAL_COOLDOWN_START", 0, tickNo + 1000)
    fake.varChange("VarPlayer", "COMBATV2_GLOBAL_COOLDOWN_END", 0, tickNo + 1003)
  end
  local function change()
    tickNo = tickNo + 1
    local k = rnd(14)
    if k == 1 then
      local styles = { 37, 5, 1, 8 }
      fake.varChange("VarPlayer", "COMBATV2_MAINHAND_STYLE", 0, styles[rnd(4)])
    elseif k == 2 then
      fake.var("VarPlayer", "COMBATV2_PLAYER_IS_IN_COMBAT", rnd(2) - 1)
    elseif k == 3 then
      fake.varChange("VarPlayer", "SA_ENERGY", 0, rnd(1000))
    elseif k == 4 then
      fake.var("VarPlayer", "LIFEPOINTS", rnd(10000))
    elseif k == 5 then
      local t = rnd(2) == 1 and 77 or -1
      fake.varChange("VarPlayer", "NPCTARGET", 0, t)
    elseif k == 6 then
      fake.varChange("VarClient", "WORLDMAP_FOCUS", -1, rnd(2) == 1 and 5 or -1)
    elseif k == 7 then
      world.boss(rnd(3) > 1 and 30000 + rnd(4) or nil)
    elseif k == 8 then
      fake.described[world.damage] = nil
      dataOf[world.damage].content = tostring(tonumber(dataOf[world.damage].content) + rnd(9000))
    elseif k == 9 then
      fake.varChange("VarPlayer", "COMBATV2_BUFF_NECROMANCY_NECROSIS_STACKS", 0, rnd(12))
    elseif k == 10 then
      local buffBar, first = I.BUFF_BAR, st(C.BUFF_BAR__BUFF_1)
      local slot = rnd(4)
      local sprites = { 20184, 14766, 30078, 23877 }
      fake.component({ buffBar, first + slot - 1, 0, 0 }, { spriteID = sprites[slot], visibleGlobal = true })
      fake.component({ buffBar, first + slot - 1, 0, 1 }, { content = tostring(rnd(40)), visibleGlobal = true })
    elseif k == 11 then
      local keyNames = { "NECROMANCY_DEATH_SKULLS", "NECROMANCY_LIVING_DEATH", "MAGIC_SUNSHINE", "STRENGTH_BERSERK" }
      cast(keyNames[rnd(4)], rnd(100))
    elseif k == 12 then
      world.character(rnd(2) == 1 and "Oakhelm" or "Ariane")
    elseif k == 13 then
      world.crowd(rnd(2) == 1)
    else
      late = true
    end
  end

  -- What can come in the middle of a drag.
  local BETWEEN = {
    { "another button", function() fake.down("middle") end },
    { "right click", function() fake.down("right") end },
    { "Esc", function() key("ESCAPE") end },
    { "wheel", function() fake.wheel(rnd(20) - 10) end },
    { "game change", change },
  }
  local function drag(label)
    local fromX, fromY, dx, dy = fake.mouse.x, fake.mouse.y, rnd(400) - 200, rnd(300) - 150
    local between = rnd(2) == 1 and BETWEEN[rnd(#BETWEEN)]
    for i = 1, 3 do
      moveTo(label .. " drag", fromX + dx * i // 3, fromY + dy * i // 3)
      frame()
      if i == 2 and between then
        try(label .. " " .. between[1], between[2])
        frame()
        fake.mouse.menu = false
      end
    end
  end
  -- Moves the mouse to a random place on c and does what a player can with what is on top there, which c or its hover
  -- may have put over it.
  local function act(c, label)
    local d, at = dataOf[c], c.xyGlobal
    local function within(size) return rnd(math.max(1, (tonumber(size) or 1) // 1)) - 1 end
    local onRibbon = rootOf(c) == nil
    if not onRibbon then
      moveTo(label, at.x + within(d.width), at.y + within(d.height))
      c = fake.reached()
      if c == nil then return end
      d = dataOf[c]
    end
    if d.hooks.ONSELECTIONCHANGED then
      local n = d.calls and d.calls.SetEntries and #d.calls.SetEntries[1] or d.ops and #d.ops or 1
      local k = rnd(n)
      if d.kind == "List" then k = k - 1 end
      try(label .. " unpick", call, c, "ONSELECTIONCHANGED", 0, 0)
      try(label .. " pick", call, c, "ONSELECTIONCHANGED", k, 1)
    elseif d.hooks.ONCONTENTCHANGED then
      local text = TEXTS[rnd(#TEXTS)]
      d.content = text
      fake.described[c] = nil
      try(label .. " type", call, c, "ONCONTENTCHANGED", ui.InputFieldActionResult.CONTENT_CHANGE, text)
      if rnd(2) == 1 then try(label .. " enter", call, c, "ONCONTENTCHANGED", ui.InputFieldActionResult.ENTER, text) end
    elseif onRibbon then
      try(label .. " button", call, c, "ONBUTTONPRESSED", 0, 1)
      try(label .. " click", call, c, "ONCLICK", 0, 0)
    elseif d.hooks.ONSCROLLWHEEL and (not d.hooks.ONCLICK or rnd(4) == 1) then
      try(label .. " wheel", fake.wheel, rnd(20) - 10)
    else
      try(label .. " press", fake.down)
      if d.hooks.ONRELEASE then drag(label) end
      try(label .. " let go", fake.up)
    end
  end
  -- Clicks the middle of c, on whatever is on top there.
  local function click(c, label)
    local at, d = c.xyGlobal, dataOf[c]
    moveTo(label, at.x + d.width / 2, at.y + d.height / 2)
    try(label .. " press", fake.down)
    try(label .. " let go", fake.up)
  end
  -- Presses what reads label, on the ribbon or the plugin's layers. Returns whether that is there.
  local function pressLabel(label)
    for _, e in ipairs(candidates(function(_, d) return d.hooks.ONBUTTONPRESSED and d.label == label end)) do
      try("press " .. label, call, e.c, "ONBUTTONPRESSED", 0, 1)
      return true
    end
    local text = fake.find(function(_, d) return d.content == label end)
    if text then click(text, "press " .. label) end
    return text ~= nil
  end
  -- The ith shown hit area that one of files built, with what it reads and how many there are, or nil.
  local function built(files, i)
    local list = candidates(function(_, d)
      for _, file in ipairs(files) do
        if d.hooks.ONCLICK and (d.source or ""):match(file) then return true end
      end
      return false
    end)
    local c = list[i] and list[i].c
    if c == nil then return nil end
    local at, d = c.xyGlobal, dataOf[c]
    local text = fake.find(function(o, od)
      if od.parent ~= d.parent or (od.content or "") == "" then return false end
      local p = o.xyGlobal
      return p.x >= at.x and p.x < at.x + d.width and p.y >= at.y and p.y < at.y + d.height
    end)
    return c, text and dataOf[text].content or files[1] .. " " .. i, #list
  end

  -- Averages of 20 rounds, with full collection first, for each handler. Nothing changes between two rounds, but for
  -- what between(round) does after the server tick, before the frame that draws it.
  local function budget(label, between)
    logic(label, 60)
    fake.fire("ServerLogic"); fake.fire("Draw", FRAME); fake.fire("Logic", {})
    local sums = {}
    for round = 1, 20 do
      for _, h in ipairs({ { "tick", "ServerLogic" }, { "redraw", "Draw", FRAME }, { "logic", "Logic" }, { "frame", "Draw", FRAME } }) do
        if between and h[1] == "redraw" then between(round) end
        collectgarbage(); collectgarbage("stop")
        local kb = collectgarbage("count")
        local m = fake.measure(h[1], function() fake.fire(h[2], h[3] or {}) end)
        kb = collectgarbage("count") - kb
        collectgarbage("restart")
        local t = sums[h[1]] or { 0, 0, 0 }; sums[h[1]] = t
        t[1], t[2], t[3] = t[1] + m.writes, t[2] + m.reads, t[3] + kb
      end
    end
    for _, k in ipairs({ "tick", "redraw", "frame", "logic" }) do
      local t = sums[k]
      print(string.format("BUDGET %-8s %-7s writes %.1f reads %.1f KB %.1f", label, k, t[1] / 20, t[2] / 20, t[3] / 20))
    end
  end
  local CASTS = { "NECROMANCY_DEATH_SKULLS", "NECROMANCY_LIVING_DEATH", "NECROMANCY_BLOAT", "NECROMANCY_FINGER_OF_DEATH" }
  -- A tick's cast, then the logic tick the client runs before the frame.
  local function castThenLogic(round)
    tickNo = tickNo + 1
    cast(CASTS[round % #CASTS + 1], 20)
    fake.fire("Logic", { logicTick = 1 })
  end
  -- How often a tick with a cast builds the cooldown bars.
  local function builds()
    local calls = fake.calls(function()
      fake.fire("ServerLogic")
      castThenLogic(1)
      fake.fire("Draw", FRAME)
      fake.fire("Logic", { logicTick = 2 })
    end)
    for _, f in ipairs(calls) do
      if f.source:match(BARS) and f.line:match("[.:]update%(") then
        print("BUDGET cast     times the bars were built: " .. f.calls)
      end
    end
  end
  -- The KB held before the options open and after they close, with every page opened for as long as the reading of the
  -- game's items takes.
  local function held()
    local before = fake.heap()
    pressLabel("Options"); settle("options")
    for p = 1, select(3, built(ROWS, 1)) or 0 do
      local row = built(ROWS, p)
      if row then click(row, "page " .. p) end
      for _ = 1, 400 do fake.fire("Draw", FRAME) end
    end
    key("ESCAPE"); settle("closed")
    print(string.format("BUDGET held     %.0f KB before the options opened, %.0f KB after they closed", before, fake.heap()))
  end
  if MODE == "budget" then
    budget("idle")
    for _ = 1, 40 do change() end
    world.crowd(false)
    -- The map would hide the HUD.
    fake.varChange("VarClient", "WORLDMAP_FOCUS", 5, -1)
    for _ = 1, 10 do settle("w") end
    budget("busy")
    budget("cast", castThenLogic)
    builds()
    -- Ten ticks, as the names of those who came are drawn over the first few.
    world.crowd(true)
    for _ = 1, 10 do settle("crowd") end
    budget("crowd")
    world.crowd(false)
    for _ = 1, 10 do settle("alone") end
    held()
    try("shutdown", fake.shutdown)
    return
  end

  -- Every page and tab once, or random clicks -----------------------------------------------------------
  pressLabel("Options"); settle("options")
  steady("options")
  local _, _, pages = built(ROWS, 1)
  if pages == nil then
    errors = errors + 1
    print("ERROR no page to open: nothing shown is built by " .. table.concat(ROWS, " or ") ..
      ". Last log: " .. (fake.logs[#fake.logs] or "none"))
    pages = 0
  end
  if MODE == "sweep" then
    for p = 1, pages do
      local row, page = built(ROWS, p)
      if row == nil then break end
      click(row, "page " .. page); settle("page " .. page); steady("page " .. page)
      for t = 1, 20 do
        local tab, name = built(TABS, t)
        if tab == nil then break end
        click(tab, page .. " > " .. name); settle(page .. " > " .. name)
      end
      for _, style in ipairs({ 5, 1, 8, 37 }) do
        fake.varChange("VarPlayer", "COMBATV2_MAINHAND_STYLE", 0, style); settle(page .. " style " .. style)
      end
    end
    -- Out of combat the guided setup draws a sample fight, which stands still.
    fake.var("VarPlayer", "COMBATV2_PLAYER_IS_IN_COMBAT", 0)
    if not pressLabel("Guided setup") then print("ERROR no guided setup to open") end
    settle("guided setup"); steady("guided setup")
    key("ESCAPE"); settle("setup closed")
    fake.var("VarPlayer", "COMBATV2_PLAYER_IS_IN_COMBAT", 1)
    for i = 1, 3 do
      world.boss(30000 + i)
      late = i > 1
      settle("boss icon " .. i)
    end
    world.boss(nil); settle("boss gone")
    pressLabel("Edit mode"); settle("edit mode"); steady("edit mode")
    for i = 1, 30 do
      local list = candidates(function(_, d) return d.hooks.ONCLICK end)
      if #list > 0 then act(list[rnd(#list)].c, "edit " .. i); settle("edit " .. i) end
    end
    key("ESCAPE"); settle("esc"); key("ESCAPE"); settle("esc 2"); key("ESCAPE"); settle("esc 3")
  else
    local row, page = built(ROWS, pages > 0 and (seed - 1) % pages + 1 or 1)
    if row then click(row, "start " .. page) end
    settle("start " .. tostring(page))
    if seed % 5 == 0 then pressLabel("Edit mode"); settle("start edit") end
    for i = 1, STEPS do
      local list = candidates(function() return true end)
      if rnd(3) == 1 then change() end
      if rnd(25) == 1 then key("ESCAPE") end
      if rnd(30) == 1 then key("SHIFT") end
      -- Mostly the options window, so its rows get worked through; anything under the ribbon rarely.
      local pick = {}
      for _, e in ipairs(list) do
        if rootOf(e.c) == fake.top then pick[#pick + 1] = e end
      end
      if #pick < 8 then pressLabel(rnd(2) == 1 and "Options" or "Edit mode") end
      list = (#pick > 0 and rnd(6) > 1) and pick or list
      if #list > 0 then
        local e = list[rnd(#list)]
        act(e.c, "step " .. i .. " " .. e.key:gsub("|", "/"))
      end
      settle("step " .. i)
      if i % 20 == 0 then steady("step " .. i) end
    end
  end
  if os.getenv("WALK_SAVE") then
    local f = io.open(os.getenv("WALK_SAVE"), "w")
    f:write("return ", literal(fake.db), "\n")
    f:close()
  end
  fake.quiet = false
  try("shutdown", fake.shutdown)
  for _, layer in ipairs({ fake.top, fake.bottom }) do
    local left = 0
    for _, child in ipairs(dataOf[layer].children) do if not dataOf[child].destroyed then left = left + 1 end end
    print("left on layer: " .. left .. " of " .. #dataOf[layer].children)
  end
  print("errors " .. errors)
end
