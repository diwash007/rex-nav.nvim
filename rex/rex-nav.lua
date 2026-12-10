-- The Rex side of rex-nav.nvim. Load it from your Rex config:
--
--   require('rex-nav').setup()
--
-- The keys move between Rex panes, except when Neovim is the pane's foreground
-- program. Then Rex sends Neovim the key, and Neovim moves between its own
-- windows and asks Rex for the next pane at its edge.

local M = {}

M.defaults = {
  -- Rex key names: a letter or digit with modifiers. Use the same keys in Neovim.
  keys = { left = 'ctrl+h', down = 'ctrl+j', up = 'ctrl+k', right = 'ctrl+l' },
  -- Lua patterns for the programs that get the keys. Only Neovim hands focus
  -- back to Rex at its edge, so only add programs that do the same.
  programs = { '^nvim$' },
  -- continue from the opposite edge when no pane lies that way
  wrap = false,
}

local DIRECTIONS = { left = true, down = true, up = true, right = true }

local MODIFIERS = {
  shift = 'shift',
  ctrl = 'ctrl',
  control = 'ctrl',
  alt = 'alt',
  opt = 'alt',
  option = 'alt',
  cmd = 'super',
  command = 'super',
  super = 'super',
  meta = 'super',
  win = 'super',
}
local MODIFIER_ORDER = { 'shift', 'ctrl', 'alt', 'super' }

local function basename(path)
  return type(path) == 'string' and path:match('([^/]+)$') or nil
end

---The key event to send Neovim for a Rex key such as 'alt+h' or
---'ctrl+[KeyH]', or nil when the key isn't a letter or digit with modifiers.
---It has no typed text, so Neovim gets alt+h even where the Mac's Option key
---types a character such as ˙.
local function key_event(key)
  local parts = {}
  for part in key:lower():gmatch('[^+]+') do
    parts[#parts + 1] = part
  end
  local name = table.remove(parts)
  local held = {}
  for _, part in ipairs(parts) do
    if not MODIFIERS[part] then
      return nil
    end
    held[MODIFIERS[part]] = true
  end
  local char = name and (name:match('^%[key(%a)%]$') or name:match('^%[digit(%d)%]$') or name:match('^([%a%d])$'))
  if not char then
    return nil
  end
  local mods = {}
  for _, modifier in ipairs(MODIFIER_ORDER) do
    if held[modifier] then
      mods[#mods + 1] = modifier
    end
  end
  return {
    key = (char:match('%d') and 'digit_' or 'key_') .. char,
    mods = table.concat(mods, '+'),
    consumed_mods = '',
    text = '',
    unshifted_codepoint = char:byte(),
    composing = false,
    action = 'press',
  }
end

-- Errors are raised here directly: in Rex, level 4 reports the line in
-- init.lua that called setup().
local function merge(opts)
  opts = opts or {}
  if type(opts) ~= 'table' then
    error('rex-nav: setup() expects a table', 4)
  end
  local config = {}
  for name, value in pairs(M.defaults) do
    config[name] = value
  end
  for name, value in pairs(opts) do
    if M.defaults[name] == nil then
      error(("rex-nav: unknown option '%s'"):format(tostring(name)), 4)
    elseif type(value) ~= type(M.defaults[name]) then
      error(("rex-nav: option '%s' must be a %s"):format(name, type(M.defaults[name])), 4)
    end
    config[name] = value
  end

  -- Setting some keys keeps the defaults for the rest.
  config.keys = {}
  for direction, key in pairs(M.defaults.keys) do
    config.keys[direction] = key
  end
  for direction, key in pairs(opts.keys or {}) do
    if not DIRECTIONS[direction] then
      error(("rex-nav: unknown direction '%s' in keys"):format(tostring(direction)), 4)
    elseif key ~= false and (type(key) ~= 'string' or not key_event(key)) then
      error(
        ("rex-nav: keys.%s must be a letter or digit with modifiers, such as 'ctrl+h', or false"):format(direction),
        4
      )
    end
    config.keys[direction] = key
  end

  -- A bad pattern would otherwise fail on every key press.
  for i, pattern in ipairs(config.programs) do
    if type(pattern) ~= 'string' or not pcall(string.match, '', pattern) then
      error(('rex-nav: programs[%d] must be a valid Lua pattern'):format(i), 4)
    end
  end
  return config
end

---Whether the block's foreground program is one of `programs`. Matches the
---program's name and path, and for an interpreter, the script it runs.
function M.runs_program(block_id, programs)
  local ok, process = pcall(rex.block.call, 'com.superlogical.terminal', 'process', { block_id = block_id })
  local foreground = ok and type(process) == 'table' and process.foreground
  if type(foreground) ~= 'table' then
    return false
  end
  local names = {
    foreground.name,
    basename(foreground.argv0),
    basename(foreground.path),
    basename(foreground.script),
  }
  for i = 1, 4 do
    if type(names[i]) == 'string' then
      for _, pattern in ipairs(programs) do
        if names[i]:match(pattern) then
          return true
        end
      end
    end
  end
  return false
end

function M.setup(opts)
  local config = merge(opts)
  for direction, key in pairs(config.keys) do
    if key then
      local event = { type = 'key', payload = key_event(key) }
      rex.bind(key, function(ctx)
        if not M.runs_program(ctx.block_id, config.programs) then
          rex.session.focus_direction({ direction = direction, wrap = config.wrap })
          return true
        end
        -- Send the program a clean key rather than passing the pressed one on.
        -- If that fails, returning false makes Rex pass the pressed key on.
        local ok, result = pcall(rex.call, 'block.event', {
          session_id = ctx.session_id,
          block_id = ctx.block_id,
          event = event,
        })
        return ok and result ~= nil
      end)
    end
  end
end

return M
