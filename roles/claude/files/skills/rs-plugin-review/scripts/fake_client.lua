-- Fake RS3 client that loads a plugin's main.lua and measures what each event costs: component writes,
-- client reads, Lua allocation, log lines and PersistentDB writes. After PluginShutdown it lists plugin
-- components left on the plugin layer and game component properties left changed. A PrettyUI stand-in
-- covers plugins that depend on it.
--
-- Usage: lua5.4 fake_client.lua <plugin dir> [scenario.lua]
--
-- Without a scenario the plugin runs three server ticks, a logic tick and a frame against an empty game.
-- A scenario file returns function(fake) and drives the run itself. Set saved data in fake.db and game
-- state before fake.load(); fake.tick loads main.lua if needed.
--
--   return function(fake)
--     fake.var("VarPlayer", "LIFEPOINTS", 9900)
--     fake.component({ 1430, 9, 0, 8 }, { content = "9,900/9,900" })
--     fake.load()
--     fake.varChange("VarPlayer", "COMBATV2_COOLDOWN_MAGIC_SUNSHINE_START", 0, 1000)
--     fake.tick("first")             -- draws everything once
--     fake.tick("steady")            -- nothing changed, so this should report 0 writes
--     fake.hook(fake.find(function(c, d) return d.hooks.ONMOUSEOVER end), "ONMOUSEOVER", 0, 0, "hover")
--     fake.logic("Logic, idle")
--     fake.ribbon()                  -- the client builds the ribbon's content layer
--     fake.button("Options")         -- presses a PrettyUI button, such as the one the ribbon shows
--     fake.press("Done")             -- clicks the plugin's own hit area under a label
--     fake.checkbox("hideCastBar")   -- toggles a choice on the shown PrettyUI checkbox
--     fake.confirm("cancel")         -- answers an open PrettyUI confirm
--     fake.key("ESCAPE")
--     print((fake.hooksOnDestroyed())) -- callbacks on destroyed components that still hold something
--     fake.moveTo(620, 380)          -- a drag by the mouse, which finds hit areas as the client does
--     fake.down()                    -- fake.down("right") opens the game's menu
--     fake.moveTo(700, 380)
--     fake.fire("Draw", { timeDeltaSecs = 0.03 })
--     fake.hover()                   -- after a frame or tick that can move something under the mouse
--     fake.up()
--     print(fake.calls(function() fake.fire("ServerLogic") end)[1].source) -- what one tick called most
--     print(fake.heap())             -- the KB still held, such as after a window closed
--     fake.shutdown()
--   end
--
-- What it models and what it does not:
-- - Writes are property assignments and Set*, Add*, Clear, Move*, Align*, Destroy, UpdateLayout and Remove*
--   calls on any component. Client reads are game component property reads and method calls, var reads,
--   GetComponent, Inventory.Find and config FromID. Reads inside scenario-supplied proxies, such as an
--   inventory's GetSlots, count only where the scenario wraps the proxy in fake.counted.
-- - Allocation is everything Lua allocates inside a measurement, the scenario's own code included, so build
--   payloads and tables before calling fake.measure. The helpers below reuse prebuilt payloads.
-- - xyGlobal adds up each parent's SetPos, with the share of the size its parent has then. Text layout and rendering
--   are not modelled.
-- - fake.moveTo, fake.down, fake.up and fake.wheel work the top hit area under the mouse, on what the layers it is in
--   leave of it. It hears ONRELEASE with the button, or with it still down as the mouse leaves it, and not once it is
--   hidden or after a right click. The game's own interfaces take no press. fake.hook and fake.press run a hook
--   wherever the mouse is.
-- - id.Sprite, id.Interface, id.Inv and id.Component names resolve to the client's numbers from the
--   runescape-plugin-api skill's name dumps. A name they lack gives -1, as the client gives it, so to try one missing
--   set id.Component.<NAME> = nil before fake.load(). Without a dump every name of its kind gives nil.
-- - Config and param values are auto tables: any config.<Type>.<Name> or other id path is a cached table whose
--   tostring is its path, so equality works. Put structs in fake.configs.Struct[id] for FromID.

-- The keys of t in one order every run: numbers, strings, booleans, then the rest as pairs gives them.
local rawpairs = pairs
local ORDER = { number = 1, string = 2, boolean = 3 }
local function sortedKeys(t)
  local keys, odd, n, inOrder, last = {}, {}, 0, true, nil
  for k in rawpairs(t) do
    if ORDER[type(k)] then
      n = n + 1
      keys[n] = k
      if type(k) ~= "number" or last ~= nil and k < last then inOrder = false end
      last = k
    else
      odd[#odd + 1] = k
      inOrder = false
    end
  end
  if inOrder or n + #odd < 2 then
    for _, k in ipairs(odd) do keys[#keys + 1] = k end
    return keys
  end
  table.sort(keys, function(a, b)
    local ta, tb = ORDER[type(a)], ORDER[type(b)]
    if ta ~= tb then return ta < tb end
    if ta == 3 then return tostring(a) < tostring(b) end
    return a < b
  end)
  for _, k in ipairs(odd) do keys[#keys + 1] = k end
  return keys
end
-- pairs in that order, which fake.repeatable() puts in place of the client's.
local function sortedPairs(t)
  if type(t) ~= "table" or (getmetatable(t) or {}).__pairs or (getmetatable(t) or {}).__mode then return rawpairs(t) end
  local keys, i = sortedKeys(t), 0
  return function()
    while true do
      i = i + 1
      local k = keys[i]
      if k == nil then return nil end
      if t[k] ~= nil then return k, t[k] end
    end
  end, t, nil
end
local pluginDir, scenarioPath = arg[1], arg[2]
assert(pluginDir, "usage: lua5.4 fake_client.lua <plugin dir> [scenario.lua]")

local stats
local function resetStats()
  stats = { writes = 0, reads = 0, logs = 0, db = 0, byField = {} }
end
resetStats()

local perComponent = setmetatable({}, { __mode = "k" })
-- Each component's description as a scenario last built it, dropped by any write to it.
local described = setmetatable({}, { __mode = "k" })
local function wrote(field, c)
  if c ~= nil then described[c] = nil end
  stats.writes = stats.writes + 1
  stats.byField[field] = (stats.byField[field] or 0) + 1
  if c ~= nil then
    local counts = perComponent[c]
    if counts == nil then
      counts = {}
      perComponent[c] = counts
    end
    counts[field] = (counts[field] or 0) + 1
  end
end

-- Values for any enum or id path, such as id.Font.MUSEO_SANS_13PT_BOLD or GameKey.ESCAPE: one cached
-- table per path, callable as a no-op, so equality and table keys behave. It holds nothing by number, so a loop
-- over a list the scenario did not set, such as an ability book, ends at once.
local autoCache = {}
local function auto(path)
  local cached = autoCache[path]
  if cached then return cached end
  cached = setmetatable({}, {
    __index = function(_, k) return type(k) ~= "number" and auto(path .. "." .. tostring(k)) or nil end,
    __call = function() return nil end,
    __tostring = function() return path end,
  })
  autoCache[path] = cached
  return cached
end

-- Components -------------------------------------------------------------------------------------------

local dataOf = setmetatable({}, { __mode = "k" })
local created, gameComponents = {}, {}
local WRITE_METHOD = { "^Set", "^Add", "^Clear$", "^Move", "^Align", "^Destroy$", "^UpdateLayout$", "^Remove" }

local function isWrite(name)
  for _, pattern in ipairs(WRITE_METHOD) do
    if name:match(pattern) then return true end
  end
  return false
end

-- Game components keep each property's value from before the plugin first wrote it, boxed so nil counts.
local function remember(data, field)
  if data.before ~= nil and data.before[field] == nil then data.before[field] = { value = data[field] } end
end

-- The plugin lines that led to a constructor or Subscribe call, innermost first, such as
-- "src/draw.lua:88 < src/view.lua:155", for finding a component or a callback by the code that made it.
local function callerSource()
  local frames = {}
  for level = 3, 12 do
    local info = debug.getinfo(level, "Sl")
    if info == nil or #frames == 3 then break end
    local file = info.source:sub(2)
    if info.currentline > 0 and not file:match("fake_client%.lua$") then
      if file:sub(1, #pluginDir + 1) == pluginDir .. "/" then file = file:sub(#pluginDir + 2) end
      frames[#frames + 1] = file .. ":" .. info.currentline
    end
  end
  return table.concat(frames, " < ")
end

-- Where each callback was subscribed, by the listeners table that holds it and then by its id there.
local hookSources = setmetatable({}, { __mode = "k" })

-- How many callbacks of each component are running.
local running = setmetatable({}, { __mode = "k" })

local function runCallback(c, fn, a, b)
  running[c] = (running[c] or 0) + 1
  fn(c, a, b)
  running[c] = running[c] - 1
end

local methods = {}
local function method(name)
  if methods[name] then return methods[name] end
  local m
  if name == "Subscribe" then
    -- Subscribe(hook, fn) or Subscribe(hook, id, fn); every listener for a hook is kept.
    m = function(self, hook, a, b)
      local hookName = tostring(hook):match("[^.]+$")
      local listeners = dataOf[self].hooks[hookName] or {}
      if b ~= nil then listeners[a] = b else listeners[""] = a end
      dataOf[self].hooks[hookName] = listeners
      hookSources[listeners] = hookSources[listeners] or {}
      hookSources[listeners][b ~= nil and a or ""] = callerSource()
      described[self] = nil
    end
  elseif name == "Unsubscribe" or name == "UnsubscribeAll" then
    -- Unsubscribe(hook) or Unsubscribe(hook, id) drops one listener, UnsubscribeAll(hook) every one. Both raise on a
    -- component without any, as the client does.
    m = function(self, hook, ref)
      local hooks, hookName = dataOf[self].hooks, tostring(hook):match("[^.]+$")
      if next(hooks) == nil then error("Component doesn't have any active hooks", 2) end
      -- A plugin component's own callback that did this, and then destroyed the component, closed the game.
      if ref == nil and (running[self] or 0) > 0 then
        error("the game closes: a component's own callback unsubscribed it", 2)
      end
      if hooks[hookName] ~= nil and name == "Unsubscribe" then hooks[hookName][ref or ""] = nil end
      if name == "UnsubscribeAll" or next(hooks[hookName] or {}) == nil then hooks[hookName] = nil end
      described[self] = nil
    end
  elseif name == "SetPos" then
    m = function(self, x, y, anchorX, anchorY, sx, sy)
      wrote(name, self)
      local data = dataOf[self]
      data.posArgs = { x, y, anchorX or 0, anchorY or 0, sx or 0, sy or 0 }
      remember(data, "x")
      remember(data, "y")
      data.x, data.y, data.anchorX, data.anchorY = x, y, anchorX, anchorY
    end
  elseif name == "SetSize" then
    -- pw and ph are shares of the parent's size, added to w and h.
    m = function(self, w, h, pw, ph)
      wrote(name, self)
      local data = dataOf[self]
      local parent = dataOf[data.parent] or {}
      local function whole(own, share, of) return share and share ~= 0 and type(of) == "number" and own + share * of or own end
      remember(data, "width")
      remember(data, "height")
      data.width, data.height = whole(w, pw, parent.width), whole(h, ph, parent.height)
      data.sizeArgs = { w, h, pw or 0, ph or 0 }
    end
  elseif name == "SetWidth" then
    m = function(self, w) wrote(name, self); dataOf[self].width = w end
  elseif name == "SetHeight" then
    m = function(self, h) wrote(name, self); dataOf[self].height = h end
  elseif name == "MoveToFront" then
    -- The client stops drawing a component moved to the front while it or a parent is hidden.
    m = function(self)
      wrote(name, self)
      local c = self
      while c ~= nil and dataOf[c] ~= nil do
        if dataOf[c].hidden then
          dataOf[self].undrawn = true
          print("WARNING MoveToFront while hidden, the client will never draw it: " .. tostring(dataOf[self].source))
          return
        end
        c = dataOf[c].parent
      end
      local siblings = (dataOf[dataOf[self].parent] or {}).children or {}
      for i, sibling in ipairs(siblings) do
        if sibling == self then
          table.remove(siblings, i)
          siblings[#siblings + 1] = self
          break
        end
      end
    end
  elseif name == "Destroy" then
    m = function(self)
      wrote(name, self)
      local function destroy(c)
        dataOf[c].destroyed = true
        for _, child in ipairs(dataOf[c].children) do destroy(child) end
      end
      destroy(self)
    end
  elseif name == "IterateDynamicComponents" then
    m = function(self, fn)
      stats.reads = stats.reads + 1
      for _, child in ipairs(dataOf[self].children) do
        if fn(child) then break end
      end
    end
  elseif isWrite(name) then
    m = function(self, ...)
      wrote(name, self)
      local data = dataOf[self]
      if name == "Clear" then
        data.ops, data.calls = nil, nil
      elseif name:match("^Add") then
        data.ops = data.ops or {}
        data.ops[#data.ops + 1] = { name, ... }
      else
        data.calls = data.calls or {}
        data.calls[name] = { ... }
      end
    end
  elseif name == "Setup" then
    m = function(self, ...)
      wrote(name, self)
      dataOf[self].calls = dataOf[self].calls or {}
      dataOf[self].calls[name] = { ... }
    end
  else
    m = function() stats.reads = stats.reads + 1 end
  end
  methods[name] = m
  return m
end

-- How far right and down of its parent's corner a component with data d is.
local function offset(d)
  local at, parent = d.posArgs, dataOf[d.parent] or {}
  if at == nil then return 0, 0 end
  local function axis(own, share, of)
    return type(own) == "number" and own + (type(of) == "number" and share * of or 0) or 0
  end
  return axis(at[1], at[3], parent.width), axis(at[2], at[4], parent.height)
end

-- The place of a plugin component: in its parent for x and y, on the screen for xyGlobal.
local function resolved(c, k)
  local d = dataOf[c]
  if k ~= "xyGlobal" then
    if d.posArgs == nil then return d[k] end
    local x, y = offset(d)
    return k == "x" and x or y
  end
  local x, y = 0, 0
  while d ~= nil do
    local dx, dy = offset(d)
    x, y, d = x + dx, y + dy, dataOf[d.parent]
  end
  return { x = x, y = y }
end

local componentMeta = {
  -- PascalCase keys are methods; lowercase keys are properties, nil when never set.
  __index = function(c, k)
    local data = dataOf[c]
    if type(k) == "string" and k:match("^%u") then return method(k) end
    if data.before ~= nil then
      stats.reads = stats.reads + 1
      return data[k]
    end
    if k == "x" or k == "y" or k == "xyGlobal" then return resolved(c, k) end
    if k == "width" or k == "height" then return data[k] end
    if k == "entrySprite" then
      if data.entry == nil then data.entry = setmetatable({}, { __newindex = function(_, f, v) wrote(f); data["entry." .. f] = v end }) end
      return data.entry
    end
    return data[k]
  end,
  __newindex = function(c, k, v)
    wrote(k, c)
    local data = dataOf[c]
    remember(data, k)
    data[k] = v
  end,
}

local function newComponent(kind, parent, fields)
  local c = setmetatable({}, componentMeta)
  local data = { kind = kind, parent = parent, hooks = {}, children = {}, x = 0, y = 0, width = 0, height = 0,
    alpha = 1, hidden = false }
  for k, v in pairs(fields or {}) do data[k] = v end
  dataOf[c] = data
  if parent ~= nil and dataOf[parent] then table.insert(dataOf[parent].children, c) end
  return c
end

local root = newComponent("pluginLayer")
dataOf[root].width, dataOf[root].height = 1710, 1041

-- Globals ----------------------------------------------------------------------------------------------

local handlers, vars, db, logs = {}, {}, {}, {}
local fake = {
  described = described,
  dataOf = dataOf,
  gameComponents = gameComponents,
  sortedKeys = sortedKeys,
  runCallback = runCallback,
  -- Makes pairs give one order every run, so two runs compare. It allocates, so leave it out when measuring KB.
  repeatable = function() pairs = sortedPairs end,
  handlers = handlers,
  auto = auto,
  player = { available = true, entity = { displayName = "Player" } },
  mouse = { x = 0, y = 0, menu = false }, -- where it is, and whether the game's right click menu is open
  inventories = {}, -- [inventory id] = an Inventory proxy, such as { GetSlots = function() return {} end }
  configs = {},     -- [config type name][id] = what config.<Type>.FromID(id) returns
  db = db,
  logs = logs,
  root = root,
  verbose = false,  -- true prints every log line as it happens
  quiet = false,    -- true stops measurements printing, for running many ticks
}

-- The client's math globals. clamp returns a float, as the client's does.
_G.lerp = function(from, to, share) return from + (to - from) * share end
_G.clamp = function(value, low, high)
  return math.max(low, math.min(high, value)) + 0.0
end

_G.log = function(...)
  stats.logs = stats.logs + 1
  local parts = {}
  for i = 1, select("#", ...) do parts[i] = tostring(select(i, ...)) end
  logs[#logs + 1] = table.concat(parts, " ")
  if fake.verbose then print("[log]", logs[#logs]) end
end

_G.Event = setmetatable({}, { __index = function(t, name)
  local event = {
    Subscribe = function(ref, fn)
      assert(type(ref) == "string", "Event." .. name .. ".Subscribe takes a dot call: Subscribe(refName, fn)")
      handlers[name] = handlers[name] or {}
      handlers[name][ref] = fn
    end,
    Unsubscribe = function(ref)
      if handlers[name] then handlers[name][ref] = nil end
    end,
  }
  rawset(t, name, event)
  return event
end })

local function domain(name)
  vars[name] = vars[name] or {}
  return setmetatable({}, { __index = function(_, varName)
    stats.reads = stats.reads + 1
    return vars[name][varName]
  end })
end
_G.var = setmetatable({}, { __index = function(t, name)
  local d = domain(name)
  rawset(t, name, d)
  return d
end })

-- The client hands every saved number back as a float, in a table of its own.
local function copied(v)
  if type(v) == "number" then return v + 0.0 end
  if type(v) ~= "table" then return v end
  local out = {}
  for k, x in next, v do out[k] = copied(x) end
  return out
end
_G.PersistentDB = setmetatable({}, { __index = function(_, name)
  if name:match("^Set") then
    return function(_, key, value) stats.db = stats.db + 1; db[key] = copied(value); return true end
  elseif name == "Delete" then
    return function(_, key) stats.db = stats.db + 1; db[key] = nil; return true end
  elseif name:match("^CheckExists") then
    return function(_, key) return db[key] ~= nil end
  end
  return function(_, key) return copied(db[key]) end
end })

_G.Player = {
  IsAvailable = function() return fake.player.available end,
  GetEntity = function() return fake.player.available and fake.player.entity or nil end,
}
_G.Mouse = { GetX = function() return fake.mouse.x end, GetY = function() return fake.mouse.y end }
_G.MiniMenu = { IsOpen = function() return fake.mouse.menu end }
_G.Inventory = { Find = function(invID) stats.reads = stats.reads + 1; return fake.inventories[invID] end }
_G.config = setmetatable({}, { __index = function(t, typeName)
  local configType = setmetatable({
    FromID = function(configID)
      stats.reads = stats.reads + 1
      local byID = fake.configs[typeName]
      return byID and byID[configID]
    end,
  }, { __index = function(_, k) return auto("config." .. typeName .. "." .. tostring(k)) end })
  rawset(t, typeName, configType)
  return configType
end })

-- "interface:static" or "interface:static:category:dynamic", built without a table so lookups allocate
-- nothing that would count against the plugin.
local function componentKey(interfaceID, staticID, categoryID, dynamicID)
  local key = tostring(interfaceID) .. ":" .. tostring(staticID)
  if categoryID == nil then return key end
  return key .. ":" .. tostring(categoryID) .. ":" .. tostring(dynamicID)
end

-- The plugin layer and the game area both span the window, so both resolve to the one fake root.
local BOTTOM = auto("id.Component.TOPLEVEL_V2__PLUGIN_BUILD_LAYER_BOTTOM")
local PLUGIN_LAYER = auto("id.Component.TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP")
local GAME_AREA = auto("id.Component.TOPLEVEL_V2__GAME_AREA")
_G.ui = setmetatable({
  Interfaces = {
    GetComponent = function(_, interfaceID, staticID, categoryID, dynamicID)
      if interfaceID == PLUGIN_LAYER then return fake.top or root end
      if interfaceID == GAME_AREA then return root end
      if interfaceID == BOTTOM then return fake.bottom or root end
      stats.reads = stats.reads + 1
      return gameComponents[componentKey(interfaceID, staticID, categoryID, dynamicID)]
    end,
  },
}, { __index = function(t, name)
  -- ui.<Type>.new(parent) builds a component; any other ui.<Name>.<Value> is an enum.
  local entry = setmetatable({
    new = function(parent)
      local c = newComponent(name, parent)
      dataOf[c].source = callerSource()
      created[#created + 1] = c
      return c
    end,
  }, { __index = function(_, k) return auto("ui." .. name .. "." .. tostring(k)) end })
  rawset(t, name, entry)
  return entry
end })

-- id.Sprite, id.Interface, id.Inv and id.Component resolve a name to the client's number from the name dumps in the
-- runescape-plugin-api skill, and to -1 for a name the dumps lack. The two root layers stay auto values, so they
-- find the fake root. Every other id path is an auto value.
local NAME_DUMPS = (os.getenv("HOME") or "") .. "/.claude/skills/runescape-plugin-api/references/observed/names/"
local ID_COLUMNS = {
  Sprite = { "Sprite.tsv", 1, 2 },
  Interface = { "Interface.tsv", 1, 2 },
  Inv = { "Inv.tsv", 1, 2 },
  Obj = { "Obj.tsv", 1, 2 },
  Component = { "Component.tsv", 3, 4 },
}
local idTables = {}
local function idTable(kind)
  local ids = {}
  local columns = ID_COLUMNS[kind]
  local file = io.open(NAME_DUMPS .. columns[1])
  if file ~= nil then
    for line in file:lines() do
      local fields = {}
      for field in (line .. "\t"):gmatch("([^\t]*)\t") do fields[#fields + 1] = field end
      local n = tonumber(fields[columns[2]])
      if n ~= nil then ids[fields[columns[3]]] = n end
    end
    file:close()
    setmetatable(ids, { __index = function() return -1 end })
  end
  ids.TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP = kind == "Component" and PLUGIN_LAYER or nil
  ids.TOPLEVEL_V2__GAME_AREA = kind == "Component" and GAME_AREA or nil
  ids.TOPLEVEL_V2__PLUGIN_BUILD_LAYER_BOTTOM = kind == "Component" and BOTTOM or nil
  return ids
end
_G.id = setmetatable({}, { __index = function(t, kind)
  if ID_COLUMNS[kind] == nil then return auto("id." .. tostring(kind)) end
  idTables[kind] = idTables[kind] or idTable(kind)
  rawset(t, kind, idTables[kind])
  return idTables[kind]
end })

-- Every other capitalised global (GameKey, SkillType, Chat, ...) is an auto value.
setmetatable(_G, { __index = function(_, name)
  if type(name) == "string" and name:match("^%u") then return auto(name) end
end })

-- PrettyUI ---------------------------------------------------------------------------------------------

-- Stand-in for the PrettyUI dependency, built from fake layers so its writes count like the real library's.
-- Window, Tabs, FancyButton, CheckboxButton and Confirm carry the methods plugins call: a window shows,
-- closes and destroys and hosts AddTabs and AddFancyButton; tabs activate a page and hand out pages with a
-- content layer; a checkbox ticks its choices through fake.checkbox; a confirm answers through fake.confirm.
-- Each keeps its options and its root layer.
local pretty = { made = {} }
_G.prettyui = pretty

local function make(kind, parent, options)
  local c = { kind = kind, options = options or {}, root = ui.Layer.new(parent) }
  pretty.made[#pretty.made + 1] = c
  return c
end

local function host(c)
  c.content = ui.Layer.new(c.root)
  function c.AddTabs(self, values, options) return pretty.Tabs.new(self.content, values, options) end
  function c.AddFancyButton(self, text, action, options)
    return pretty.FancyButton.new(self.content, text, action, options)
  end
  return c
end

pretty.Window = {}
function pretty.Window.new(parent, options)
  local w = host(make("Window", parent, options))
  w.root:MoveToFront()
  function w.Show(self) self.root.hidden = false; self.root:MoveToFront() end
  -- PrettyUI's Close runs onClose, then destroys a window made with destroyOnClose and hides any other.
  function w.Close(self)
    if self.options.onClose then self.options.onClose(self) end
    if self.options.destroyOnClose then self:Destroy() else self.root.hidden = true end
  end
  function w.Destroy(self) self.destroyed = true; self.root:Destroy() end
  return w
end

pretty.Tabs = {}
local function activate(tabs, index, notify)
  local previous = tabs.active
  tabs.active = index
  for i, page in ipairs(tabs.pages) do page.root.hidden = i ~= index end
  if notify ~= false and previous ~= index and tabs.options.onChange then
    tabs.options.onChange(tabs, index, tabs.values[index].text, tabs.pages[index])
  end
end
function pretty.Tabs.new(parent, values, options)
  local tabs = make("Tabs", parent, options)
  tabs.values, tabs.pages = values, {}
  tabs.content = ui.Layer.new(tabs.root)
  for i = 1, #values do tabs.pages[i] = host({ root = ui.Layer.new(tabs.content) }) end
  function tabs.SetActive(self, index, notify) activate(self, index, notify) end
  function tabs.GetActiveIndex(self) return self.active end
  function tabs.GetPage(self, index) return self.pages[index] end
  activate(tabs, tabs.options.activeIndex or 1, false)
  return tabs
end

pretty.FancyButton = {}
function pretty.FancyButton.getSize(text) return math.max(100, #text * 9 + 40), 27 end
function pretty.FancyButton.new(parent, text, action, options)
  local b = make("FancyButton", parent, options)
  b.text, b.action = text, action
  function b.SetText(self, t) self.text = t end
  return b
end

pretty.CheckboxButton = {}
-- Ticks each choice in options.selectedValues or marked selected. SetSelected runs onChange(box, ticked
-- values, value, selected) on a change unless notify is false, as PrettyUI's does.
function pretty.CheckboxButton.new(parent, choices, options)
  local box = make("CheckboxButton", parent, options)
  box.choices, box.ticked = choices, {}
  for _, choice in ipairs(choices) do
    for _, value in ipairs(box.options.selectedValues or {}) do
      box.ticked[choice.value] = box.ticked[choice.value] or value == choice.value
    end
    box.ticked[choice.value] = box.ticked[choice.value] or choice.selected == true
  end
  function box.SetSelected(self, value, selected, notify)
    if self.ticked[value] == selected then return true end
    self.ticked[value] = selected
    if notify ~= false and self.options.onChange then
      local values = {}
      for _, choice in ipairs(self.choices) do
        if self.ticked[choice.value] then values[#values + 1] = choice.value end
      end
      self.options.onChange(self, values, value, selected)
    end
    return true
  end
  function box.IsSelected(self, value) return self.ticked[value] == true end
  return box
end

pretty.Confirm = {}
function pretty.Confirm.new(parent, options)
  local dialog = make("Confirm", parent, options)
  function dialog.Destroy(self) self.destroyed = true; self.root:Destroy() end
  return dialog
end

-- The first live PrettyUI component of kind, such as "Window", whose root is shown and that match accepts.
function fake.pretty(kind, match)
  for _, c in ipairs(pretty.made) do
    if c.kind == kind and not c.destroyed and fake.shown(c.root) and (match == nil or match(c)) then
      return c
    end
  end
end

-- Presses the shown FancyButton reading text, as the player would. Measured.
function fake.button(text)
  local b = fake.pretty("FancyButton", function(c) return c.text == text end)
  assert(b, "no shown PrettyUI button " .. text)
  return fake.measure("button " .. text, function() b.action(b) end)
end

-- Toggles the choice of value, or the first choice, on the shown CheckboxButton that match accepts, as the
-- player would. Measured.
function fake.checkbox(value, match)
  local box = fake.pretty("CheckboxButton", match)
  assert(box, "no shown PrettyUI checkbox")
  local choice = value or box.choices[1].value
  return fake.measure("checkbox " .. tostring(choice), function()
    box:SetSelected(choice, not box:IsSelected(choice))
  end)
end

-- Answers the open Confirm with "confirm" or "cancel". Measured.
function fake.confirm(answer)
  local dialog = fake.pretty("Confirm")
  assert(dialog, "no open PrettyUI confirm")
  local fn = answer == "cancel" and dialog.options.onCancel or dialog.options.onConfirm
  return fake.measure("confirm " .. answer, function()
    if fn == nil or fn() ~= false then dialog:Destroy() end
  end)
end

-- Scenario API -----------------------------------------------------------------------------------------

-- Sets var.<domainName>.<name>.value; nil removes the var.
function fake.var(domainName, name, value)
  local _ = var[domainName]
  vars[domainName][name] = value ~= nil and { value = value, configName = name } or nil
end

-- Adds a game component at { interface, static[, category, dynamic] } with fields such as content,
-- spriteID or alpha, and returns it. Pass parent to make it a dynamic child for IterateDynamicComponents.
-- A dynamic component reads its categoryID and dynamicID as the client's do, unless fields set them.
function fake.component(ids, fields, parent)
  local c = newComponent("game", parent, fields)
  local key = componentKey(ids[1], ids[2], ids[3], ids[4])
  gameComponents[key] = c
  local data = dataOf[c]
  data.key, data.before = key, {}
  if ids[3] ~= nil then
    if data.categoryID == nil then data.categoryID = ids[3] end
    if data.dynamicID == nil then data.dynamicID = ids[4] end
  end
  return c
end

-- Raw state of a component: x, y, anchors, width, height, hidden, hooks by name, the source line that built
-- it, and every property written.
function fake.state(c)
  return dataOf[c]
end

-- Plugin components built so far, in creation order.
function fake.created()
  return created
end

-- Writes made so far grouped by the code that built the component and the field, as a sorted list of
-- { source, field, writes, components, repeats }: repeats counts writes past the first to the same field of the
-- same component. Finds load cost and redundant writes.
function fake.writesBySource()
  local rows = {}
  for c, counts in pairs(perComponent) do
    local source = dataOf[c] and dataOf[c].source or "game"
    for field, n in pairs(counts) do
      local key = source .. "\t" .. field
      local row = rows[key]
      if row == nil then
        row = { source = source, field = field, writes = 0, components = 0, repeats = 0 }
        rows[key] = row
      end
      row.writes = row.writes + n
      row.components = row.components + 1
      row.repeats = row.repeats + n - 1
    end
  end
  local list = {}
  for _, row in pairs(rows) do list[#list + 1] = row end
  table.sort(list, function(a, b) return a.writes > b.writes end)
  return list
end

-- Whether callback fn holds a function, a component or a table with anything in it, apart from the globals.
local function holds(fn)
  for i = 1, math.huge do
    local name, value = debug.getupvalue(fn, i)
    if name == nil then return false end
    local kind = type(value)
    if kind == "function" or kind == "userdata" then return true end
    if kind == "table" and value ~= _G and (getmetatable(value) ~= nil or next(value) ~= nil) then return true end
  end
end

-- The callbacks on destroyed plugin components that still hold something, as the client keeps them: how many, then a
-- sorted list of { source, count } by the code that subscribed them.
function fake.hooksOnDestroyed()
  local total, bySource = 0, {}
  for _, c in ipairs(created) do
    if dataOf[c].destroyed then
      for _, listeners in rawpairs(dataOf[c].hooks) do
        for ref, fn in rawpairs(listeners) do
          if holds(fn) then
            local source = hookSources[listeners][ref]
            total = total + 1
            bySource[source] = (bySource[source] or 0) + 1
          end
        end
      end
    end
  end
  local list = {}
  for source, count in rawpairs(bySource) do list[#list + 1] = { source = source, count = count } end
  table.sort(list, function(a, b)
    if a.count ~= b.count then return a.count > b.count end
    return a.source < b.source
  end)
  return total, list
end

-- Whether c and every parent it has are shown and not destroyed.
function fake.shown(c)
  while c ~= nil and dataOf[c] ~= nil do
    if dataOf[c].hidden or dataOf[c].destroyed then return false end
    c = dataOf[c].parent
  end
  return true
end

-- The first shown plugin component for which predicate(c, state) is true.
function fake.find(predicate)
  for _, c in ipairs(created) do
    if fake.shown(c) and predicate(c, dataOf[c]) then return c end
  end
end

local function report(label)
  if fake.quiet then return end
  local fields = {}
  for field, n in pairs(stats.byField) do fields[#fields + 1] = field .. " " .. n end
  table.sort(fields)
  print(string.format("%-28s %4d writes  %4d client reads  %7.1f KB allocated  %d logs  %d db writes",
    label, stats.writes, stats.reads, stats.allocated, stats.logs, stats.db))
  if #fields > 0 and stats.writes > 0 then print("    writes by field: " .. table.concat(fields, ", ")) end
end

-- Runs fn and prints what it cost under label. Returns the stats.
function fake.measure(label, fn)
  collectgarbage("collect")
  collectgarbage("stop")
  resetStats()
  local before = collectgarbage("count")
  fn()
  stats.allocated = collectgarbage("count") - before
  collectgarbage("restart")
  report(label)
  return stats
end

-- t as the client would hand it over: each read of a field counts as a client read. For the players, NPCs and items a
-- scenario puts in view, and the tables inside them.
function fake.counted(t)
  return setmetatable({}, { __index = function(_, k)
    stats.reads = stats.reads + 1
    return t[k]
  end })
end

-- Runs fn and returns how often it called each of the plugin's functions, the most called first, as a list of
-- { source, line, calls }, line being the one that defines it. Finds what one tick builds more than once, which writes
-- cannot show where a plugin skips those that change nothing.
function fake.calls(fn)
  local list, byPlace, inside = {}, {}, "@" .. pluginDir .. "/"
  debug.sethook(function()
    local info = debug.getinfo(2, "S")
    if info.source:sub(1, #inside) ~= inside then return end
    local file, at = info.source:sub(2), info.linedefined
    local row = byPlace[file .. ":" .. at]
    if row == nil then
      row = { source = file:sub(#inside) .. ":" .. at, line = "", calls = 0, file = file, at = at }
      byPlace[file .. ":" .. at], list[#list + 1] = row, row
    end
    row.calls = row.calls + 1
  end, "c")
  fn()
  debug.sethook()
  for _, row in ipairs(list) do
    local n = 0
    for text in io.lines(row.file) do
      n = n + 1
      if n == row.at then row.line = text:match("^%s*(.*)") break end
    end
  end
  table.sort(list, function(a, b)
    if a.calls ~= b.calls then return a.calls > b.calls end
    return a.source < b.source
  end)
  return list
end

-- The KB held after a full collection. It first forgets the destroyed components, which only this fake lists, so one
-- still counted is held by the plugin. fake.hooksOnDestroyed knows none of those afterwards, so call that before it.
function fake.heap()
  local function keep(list)
    local kept = 0
    for i = 1, #list do
      local c = list[i]
      list[i] = nil
      if not dataOf[c].destroyed then
        kept = kept + 1
        list[kept] = c
      end
    end
  end
  keep(created)
  for _, data in rawpairs(dataOf) do keep(data.children) end
  collectgarbage()
  collectgarbage()
  return collectgarbage("count")
end

-- Calls every handler subscribed to Event.<name> with payload, unmeasured.
function fake.fire(name, payload)
  for _, ref in ipairs(sortedKeys(handlers[name] or {})) do
    local fn = handlers[name][ref]
    if fn then fn(payload) end
  end
end

local loaded = false

-- Runs main.lua, measured, and prints the subscriptions it made.
function fake.load()
  loaded = true
  package.path = pluginDir .. "/?.lua;" .. package.path
  fake.measure("load main.lua", function() dofile(pluginDir .. "/main.lua") end)
  if not fake.quiet then print("subscriptions: " .. table.concat(fake.subscriptions(), " ")) end
end

-- One server tick: Event.ServerLogic, measured.
function fake.tick(label)
  if not loaded then fake.load() end
  return fake.measure(label or "ServerLogic", function() fake.fire("ServerLogic") end)
end

-- n server ticks, unmeasured, such as to let a background scan finish.
function fake.ticks(n)
  for _ = 1, n do fake.fire("ServerLogic") end
end

local logicPayload = { logicTick = 1 }

-- One Event.Logic tick at the current fake.mouse position, measured.
function fake.logic(label)
  return fake.measure(label or "Logic", function() fake.fire("Logic", logicPayload) end)
end

-- Event.KeyDown for GameKey.<name>, measured.
function fake.key(name, label)
  local payload = { gameKey = auto("GameKey." .. name) }
  return fake.measure(label or ("KeyDown " .. name), function() fake.fire("KeyDown", payload) end)
end

-- Sets a var and fires Event.VarTransmit for the change, as the client does, unmeasured.
function fake.varChange(domainName, name, old, new)
  fake.var(domainName, name, new)
  fake.fire("VarTransmit", { var = { configName = name }, oldValue = old, newValue = new })
end

local ribbon = nil

-- Builds the ribbon's content layer as the client does each time it opens: a client-owned layer, emptied,
-- then passed to Event.ContentLayerReady. Measured; returns the layer.
function fake.ribbon(label)
  ribbon = ribbon or newComponent("contentLayer")
  dataOf[ribbon].children = {}
  local payload = { component = ribbon }
  fake.measure(label or "ContentLayerReady", function() fake.fire("ContentLayerReady", payload) end)
  return ribbon
end

-- Calls hook, such as "ONCLICK", on a shown plugin component as the client would, measured. Pass x and y,
-- relative to the component, for click hooks.
function fake.hook(c, hook, x, y, label)
  assert(fake.shown(c), "hooks only fire on shown components: " .. tostring(dataOf[c].source))
  local listeners = dataOf[c].hooks[hook]
  assert(listeners, "component has no " .. hook .. " hook: " .. tostring(dataOf[c].source))
  return fake.measure(label or hook, function()
    for _, fn in pairs(listeners) do runCallback(c, fn, x or 0, y or 0) end
  end)
end

-- Clicks the last shown ONCLICK component under the shown text reading label, as a click passes through a
-- label to the hit area below it. Measured.
function fake.press(label)
  local text = fake.find(function(_, d) return d.content == label end)
  assert(text, "no shown label " .. label)
  local t, hit = dataOf[text], nil
  for _, c in ipairs(created) do
    local d = dataOf[c]
    if c ~= text and d.parent == t.parent and d.hooks.ONCLICK and fake.shown(c)
      and t.x >= d.x and t.x < d.x + d.width and t.y >= d.y and t.y < d.y + d.height then hit = c end
  end
  assert(hit, "nothing to click under " .. label)
  return fake.hook(hit, "ONCLICK", 0, 0, "press " .. label)
end

-- Mouse ------------------------------------------------------------------------------------------------

-- What the button holds and what hears the mouse, in drawing order.
local pressed, heard = nil, {}

-- Whether c takes a press and keeps it from what is under it: a hit area, or one of the client's own controls.
local CONTROLS = { Button = true, Check = true, List = true, InputField = true, RadioGroup = true }
local function takesPress(c)
  return dataOf[c].clickthrough == false or CONTROLS[dataOf[c].kind] == true
end

-- The shown plugin components under the mouse in drawing order, the last on top. A layer cuts what it holds to its
-- own box, unless it has no size.
local function underMouse()
  local mx, my, list = fake.mouse.x, fake.mouse.y, {}
  local function visit(c, left, top)
    local d = dataOf[c]
    if d.hidden or d.destroyed then return end
    local x, y = offset(d)
    left, top = left + x, top + y
    local w, h = tonumber(d.width) or 0, tonumber(d.height) or 0
    local inside = mx >= left and mx < left + w and my >= top and my < top + h
    if inside then list[#list + 1] = c end
    if inside or w == 0 and h == 0 then
      for _, child in ipairs(d.children) do visit(child, left, top) end
    end
  end
  if fake.bottom then visit(fake.bottom, 0, 0) end
  visit(root, 0, 0)
  if fake.top then visit(fake.top, 0, 0) end
  return list
end

-- What takes a press where the mouse is, or nil, and what hears the mouse there: that and all drawn over it.
function fake.reached()
  local top, over = nil, {}
  for _, c in ipairs(underMouse()) do
    if takesPress(c) then top, over = c, {} end
    over[#over + 1] = c
  end
  return top, over
end

-- Runs hook of c with a and b, or with where the mouse is on c, as the client does only while c is shown. Returns
-- whether c has that hook.
local function hear(c, hook, a, b)
  local listeners = dataOf[c].hooks[hook]
  if listeners == nil or not fake.shown(c) then return false end
  if a == nil then
    local at = c.xyGlobal
    a, b = fake.mouse.x - at.x, fake.mouse.y - at.y
  end
  for _, ref in ipairs(sortedKeys(listeners)) do runCallback(c, listeners[ref], a, b) end
  return true
end

-- Tells what the mouse left and what it reached since the last time, until what they do about that puts nothing else
-- under it.
function fake.hover()
  for _ = 1, 30 do
    local before, _, now = heard, fake.reached()
    local had, has, changed = {}, {}, false
    for _, c in ipairs(before) do had[c] = true end
    for _, c in ipairs(now) do has[c] = true end
    heard = now
    for _, c in ipairs(before) do
      if not has[c] then changed = hear(c, "ONMOUSELEAVE") or changed end
    end
    for _, c in ipairs(now) do
      if not had[c] then changed = hear(c, "ONMOUSEOVER") or changed end
    end
    if not changed then return end
  end
  error("what is under the mouse at " .. fake.mouse.x .. "," .. fake.mouse.y .. " never settles")
end

-- Lets go of the button.
function fake.up()
  local c = pressed
  pressed = nil
  if c ~= nil then hear(c, "ONRELEASE") end
  fake.hover()
end

-- Moves the mouse to x, y at once, as between two frames. As the mouse leaves what is pressed the client lets go of
-- that, and a hit area under it that the mouse leaves hears a release too, though it was never pressed.
function fake.moveTo(x, y)
  local before = pressed and underMouse() or {}
  fake.mouse.x, fake.mouse.y = x, y
  if pressed ~= nil then
    local now = {}
    for _, c in ipairs(underMouse()) do now[c] = true end
    for _, c in ipairs(before) do
      if c ~= pressed and not now[c] and takesPress(c) then hear(c, "ONRELEASE") end
    end
    if not now[pressed] then fake.up() end
  end
  fake.hover()
end

-- Presses the "left" button, "right" or "middle" where the mouse is. No hook is told which. A right one opens the
-- game's menu until the next press, and what it pressed hears no release. A press while another is held stands for a
-- second button, which nobody has yet seen the client send.
function fake.down(button)
  local c = fake.reached()
  pressed, fake.mouse.menu = c, false
  if c ~= nil then
    local d = dataOf[c]
    hear(c, "ONCLICK")
    if d.kind == "Check" then
      d.value, described[c] = not d.value, nil
      hear(c, "ONBUTTONPRESSED", d.value and 1 or 0, d.value and 0 or 1)
    elseif d.kind == "Button" then
      hear(c, "ONBUTTONPRESSED", 0, 1)
    end
  end
  if button == "right" then pressed, fake.mouse.menu = nil, true end
  fake.hover()
end

-- Turns the wheel by delta, down when positive.
function fake.wheel(delta)
  local c = fake.reached()
  if c ~= nil then hear(c, "ONSCROLLWHEEL", delta) end
  fake.hover()
end

-- Runs PluginShutdown, then lists plugin components still on the plugin layer and every game component
-- property the plugin wrote that no longer holds its value from before the first write. First it prints what
-- fake.hooksOnDestroyed counts, since the shutdown itself destroys the rest.
function fake.shutdown()
  local total, bySource = fake.hooksOnDestroyed()
  print(string.format("before PluginShutdown: %d callbacks on destroyed components still hold something", total))
  for i = 1, math.min(10, #bySource) do
    print(string.format("    %5d  %s", bySource[i].count, bySource[i].source))
  end
  if type(rawget(_G, "PluginShutdown")) == "function" then PluginShutdown() end
  local left = 0
  for _, child in ipairs(dataOf[root].children) do
    if not dataOf[child].destroyed then left = left + 1 end
  end
  print(string.format("after PluginShutdown: %d of %d plugin layer children not destroyed", left,
    #dataOf[root].children))
  local changed = {}
  for key, c in pairs(gameComponents) do
    for field, box in pairs(dataOf[c].before) do
      if dataOf[c][field] ~= box.value then
        changed[#changed + 1] = string.format("    game component %s left with %s = %s (was %s)", key, field,
          tostring(dataOf[c][field]), tostring(box.value))
      end
    end
  end
  table.sort(changed)
  print(string.format("after PluginShutdown: %d game component properties left changed", #changed))
  for _, line in ipairs(changed) do print(line) end
end

-- Subscribed handlers by event, such as "ServerLogic[refresh]", for mapping hot paths.
function fake.subscriptions()
  local out = {}
  for name, refs in pairs(handlers) do
    local names = {}
    for ref in pairs(refs) do names[#names + 1] = ref end
    table.sort(names)
    out[#out + 1] = name .. "[" .. table.concat(names, ",") .. "]"
  end
  table.sort(out)
  return out
end

-- Run --------------------------------------------------------------------------------------------------

if scenarioPath then
  dofile(scenarioPath)(fake)
else
  fake.load()
  fake.tick("ServerLogic 1")
  fake.tick("ServerLogic 2 (steady)")
  fake.tick("ServerLogic 3 (steady)")
  if handlers.Logic then fake.logic("Logic (idle)") end
  if handlers.Draw then
    local payload = { timeDeltaSecs = 0.016 }
    fake.measure("Draw (idle)", function() fake.fire("Draw", payload) end)
  end
  fake.shutdown()
end
