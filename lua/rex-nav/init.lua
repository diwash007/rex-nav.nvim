-- The Neovim side of rex-nav.nvim. Rex passes the navigation keys through to
-- Neovim (see rex/rex-nav.lua). Neovim moves between its own windows and, at
-- its edge, asks Rex to focus the next pane over.

local M = {}

local WINCMD = { left = 'h', down = 'j', up = 'k', right = 'l' }

---@class rex-nav.Config
---@field keys? table<'left'|'down'|'up'|'right', string|false>|false Normal-mode keys to map; false maps none
---@field wrap? boolean Continue from the opposite edge when no Rex pane lies that way
---@field rex_cmd? string The Rex CLI; defaults to $REX_BIN_DIR/rex, then rex on PATH

---@type rex-nav.Config
local defaults = {
  keys = { left = '<C-h>', down = '<C-j>', up = '<C-k>', right = '<C-l>' },
  wrap = false,
  rex_cmd = nil,
}

local config = vim.deepcopy(defaults)

-- The keys setup() mapped, so calling it again can remove them.
local mapped = {}

---Whether Neovim runs directly in a Rex pane, as a terminal UI. Rex sets
---REX_BLOCK for the programs it starts, but a GUI started from a Rex pane
---inherits it too. Inside tmux the variable may come from whichever shell
---started the tmux server, so it doesn't say which pane Neovim is in.
---@return boolean
function M.in_rex()
  return (vim.env.REX_BLOCK or '') ~= '' and (vim.env.TMUX or '') == '' and vim.fn.has('gui_running') == 0
end

---@private
---@return string
function M.executable()
  if config.rex_cmd then
    return config.rex_cmd
  end
  if (vim.env.REX_BIN_DIR or '') ~= '' then
    return vim.env.REX_BIN_DIR .. '/rex'
  end
  return 'rex'
end

local function warn(message)
  vim.schedule(function()
    vim.notify('rex-nav: ' .. message, vim.log.levels.WARN)
  end)
end

-- Rex starts its search from the focused block, which is this pane. Neovim
-- doesn't wait for the command, so a slow Rex can't freeze the editor, and
-- --autostart=false keeps a key press from starting a Rex server.
local function focus_rex(direction)
  local command = { M.executable(), '--autostart=false', 'focus', direction }
  if config.wrap then
    table.insert(command, '--wrap')
  end
  local ok, err = pcall(vim.system, command, { text = true }, function(result)
    if result.code ~= 0 then
      warn(vim.trim(result.stderr or '') ~= '' and vim.trim(result.stderr) or ('rex exited with ' .. result.code))
    end
  end)
  if not ok then
    warn(tostring(err))
  end
end

---Move to the Neovim window in `direction`. At Neovim's edge, move to the Rex
---pane in that direction instead.
---@param direction 'left'|'down'|'up'|'right'
---@return boolean moved Whether focus moved between Neovim windows
function M.navigate(direction)
  local key = WINCMD[direction]
  if not key then
    error(('rex-nav: unknown direction %q'):format(tostring(direction)), 2)
  end
  if vim.fn.getcmdwintype() ~= '' then
    return false
  end

  local window = vim.api.nvim_get_current_win()
  vim.cmd.wincmd(key)
  if vim.api.nvim_get_current_win() ~= window then
    return true
  end
  if M.in_rex() then
    focus_rex(direction)
  end
  return false
end

for direction in pairs(WINCMD) do
  M[direction] = function()
    return M.navigate(direction)
  end
end

local function validate(opts)
  if type(opts) ~= 'table' then
    error(('rex-nav: setup() expects a table, got %s'):format(type(opts)), 3)
  end
  local types = { keys = { 'table', 'boolean' }, wrap = { 'boolean' }, rex_cmd = { 'string' } }
  for name, value in pairs(opts) do
    local expected = types[name]
    if not expected then
      error(('rex-nav: unknown option %q'):format(tostring(name)), 3)
    elseif not vim.tbl_contains(expected, type(value)) then
      error(('rex-nav: option %q must be a %s'):format(name, table.concat(expected, ' or ')), 3)
    end
  end
  if opts.keys == true then
    error('rex-nav: option "keys" must be a table or false', 3)
  end
  for direction, lhs in pairs(type(opts.keys) == 'table' and opts.keys or {}) do
    if not WINCMD[direction] then
      error(('rex-nav: unknown direction %q in "keys"'):format(tostring(direction)), 3)
    elseif lhs ~= false and (type(lhs) ~= 'string' or lhs == '') then
      error(('rex-nav: keys.%s must be a key such as "<C-h>", or false'):format(direction), 3)
    end
  end
  if opts.rex_cmd == '' then
    error('rex-nav: option "rex_cmd" must not be empty', 3)
  end
end

---@param opts? rex-nav.Config
function M.setup(opts)
  opts = opts or {}
  validate(opts)
  config = vim.tbl_deep_extend('force', vim.deepcopy(defaults), opts)
  if config.rex_cmd then
    config.rex_cmd = vim.fs.normalize(config.rex_cmd)
  end

  for _, lhs in ipairs(mapped) do
    pcall(vim.keymap.del, 'n', lhs)
  end
  mapped = {}
  if not config.keys then
    return
  end
  for direction, lhs in pairs(config.keys) do
    if lhs then
      vim.keymap.set('n', lhs, M[direction], {
        silent = true,
        desc = 'Move to the window or Rex pane '
          .. (direction == 'up' and 'above' or direction == 'down' and 'below' or 'on the ' .. direction),
      })
      table.insert(mapped, lhs)
    end
  end
end

return M
