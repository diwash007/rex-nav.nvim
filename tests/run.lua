-- Run from the repository root: nvim -l tests/run.lua
vim.opt.rtp:prepend(vim.fn.getcwd())

local passed, failed = 0, 0

local function eq(expected, actual, what)
  if not vim.deep_equal(expected, actual) then
    error(
      ('%s\n     expected: %s\n     actual:   %s'):format(
        what or 'values differ',
        vim.inspect(expected),
        vim.inspect(actual)
      ),
      2
    )
  end
end

-- Neovim side ---------------------------------------------------------------

local real_system = vim.system
local spawned

local function reset_nvim()
  vim.cmd('silent! only')
  for _, lhs in ipairs({ '<C-h>', '<C-j>', '<C-k>', '<C-l>', '<M-h>' }) do
    pcall(vim.keymap.del, 'n', lhs)
  end
  vim.env.REX_BLOCK = nil
  vim.env.REX_BIN_DIR = nil
  vim.env.TMUX = nil
  spawned = {}
  vim.system = function(command, _, on_exit)
    table.insert(spawned, command)
    on_exit({ code = 0, stdout = '', stderr = '' })
    return {}
  end
  package.loaded['rex-nav'] = nil
  return require('rex-nav')
end

-- Rex side ------------------------------------------------------------------

local function load_rex_side(process)
  local rex_side = { bindings = {}, focused = {}, process_args = {}, sent = {}, call_result = {} }
  _G.rex = {
    bind = function(key, fn)
      rex_side.bindings[key] = fn
    end,
    block = {
      call = function(creator, method, args)
        assert(creator == 'com.superlogical.terminal' and method == 'process', 'unexpected block call')
        table.insert(rex_side.process_args, args)
        if type(process) == 'function' then
          return process()
        end
        return process
      end,
    },
    call = function(method, args)
      assert(method == 'block.event', 'unexpected call ' .. method)
      table.insert(rex_side.sent, args)
      if type(rex_side.call_result) == 'function' then
        return rex_side.call_result()
      end
      return rex_side.call_result
    end,
    session = {
      focus_direction = function(args)
        table.insert(rex_side.focused, args)
        return { revision = 1 }
      end,
    },
  }
  rex_side.module = dofile('rex/rex-nav.lua')
  return rex_side
end

local function press(rex_side, key)
  local handler = assert(rex_side.bindings[key], 'nothing bound to ' .. key)
  return handler({ session_id = 'session:1', block_id = 'block:1', origin = 'key' })
end

local nvim_foreground = { foreground = { name = 'nvim', argv0 = 'nvim', path = '/opt/homebrew/bin/nvim' } }
local shell_foreground = { foreground = { name = 'zsh', argv0 = '-zsh', path = '/bin/zsh' } }

local tests = {
  -- Neovim side
  ['nvim: moves between Neovim windows without calling Rex'] = function()
    local nav = reset_nvim()
    vim.env.REX_BLOCK = 'block:1'
    vim.cmd.vsplit()
    local left = vim.api.nvim_get_current_win()
    eq(true, nav.navigate('right'), 'navigate() return')
    eq(false, vim.api.nvim_get_current_win() == left, 'moved to the right window')
    eq({}, spawned, 'rex calls')
  end,

  ['nvim: asks Rex for the next pane at the edge'] = function()
    local nav = reset_nvim()
    vim.env.REX_BLOCK = 'block:1'
    eq(false, nav.navigate('left'), 'navigate() return')
    eq({ { 'rex', '--autostart=false', 'focus', 'left' } }, spawned, 'rex calls')
  end,

  ['nvim: passes --wrap when wrap is on'] = function()
    local nav = reset_nvim()
    vim.env.REX_BLOCK = 'block:1'
    nav.setup({ keys = false, wrap = true })
    nav.down()
    eq({ { 'rex', '--autostart=false', 'focus', 'down', '--wrap' } }, spawned, 'rex calls')
  end,

  ['nvim: uses REX_BIN_DIR, and rex_cmd over it with ~ expanded'] = function()
    local nav = reset_nvim()
    vim.env.REX_BLOCK = 'block:1'
    vim.env.REX_BIN_DIR = '/opt/rex/bin'
    nav.up()
    nav.setup({ keys = false, rex_cmd = '/custom/rex' })
    nav.up()
    nav.setup({ keys = false, rex_cmd = '~/bin/rex' })
    nav.up()
    eq({
      { '/opt/rex/bin/rex', '--autostart=false', 'focus', 'up' },
      { '/custom/rex', '--autostart=false', 'focus', 'up' },
      { vim.env.HOME .. '/bin/rex', '--autostart=false', 'focus', 'up' },
    }, spawned, 'rex calls')
  end,

  ['nvim: stays in Neovim outside Rex and inside tmux'] = function()
    local nav = reset_nvim()
    nav.left()
    vim.env.REX_BLOCK = 'block:1'
    vim.env.TMUX = '/tmp/tmux-501/default,1,0'
    nav.left()
    eq({}, spawned, 'rex calls')
  end,

  ['nvim: stays in Neovim in a GUI'] = function()
    local nav = reset_nvim()
    vim.env.REX_BLOCK = 'block:1'
    local real_has = vim.fn.has
    vim.fn.has = function(feature)
      return feature == 'gui_running' and 1 or real_has(feature)
    end
    local ok, err = pcall(nav.left)
    vim.fn.has = real_has
    assert(ok, err)
    eq({}, spawned, 'rex calls')
  end,

  ['nvim: warns when Rex fails'] = function()
    local nav = reset_nvim()
    vim.env.REX_BLOCK = 'block:1'
    vim.system = function(_, _, on_exit)
      on_exit({ code = 1, stdout = '', stderr = 'no such session\n' })
      return {}
    end
    local real_notify, message = vim.notify, nil
    vim.notify = function(msg)
      message = msg
    end
    nav.left()
    vim.wait(200, function()
      return message ~= nil
    end)
    vim.notify = real_notify
    eq('rex-nav: no such session', message, 'warning')
  end,

  ['nvim: setup maps the default keys'] = function()
    local nav = reset_nvim()
    nav.setup()
    for _, lhs in ipairs({ '<C-h>', '<C-j>', '<C-k>', '<C-l>' }) do
      eq(true, vim.fn.maparg(lhs, 'n', false, true).callback ~= nil, lhs .. ' mapped')
    end
  end,

  ['nvim: setup merges keys and keys = false maps none'] = function()
    local nav = reset_nvim()
    nav.setup({ keys = { left = '<M-h>' } })
    eq(true, vim.fn.maparg('<M-h>', 'n', false, true).callback ~= nil, '<M-h> mapped')
    eq(true, vim.fn.maparg('<C-j>', 'n', false, true).callback ~= nil, '<C-j> mapped')
    eq('', vim.fn.maparg('<C-h>', 'n'), '<C-h> unmapped')

    nav = reset_nvim()
    nav.setup({ keys = false })
    eq('', vim.fn.maparg('<C-h>', 'n'), '<C-h> unmapped')
  end,

  ['nvim: setup again removes the earlier mappings'] = function()
    local nav = reset_nvim()
    nav.setup()
    nav.setup({ keys = { left = '<M-h>' } })
    eq('', vim.fn.maparg('<C-h>', 'n'), '<C-h> unmapped')
    eq(true, vim.fn.maparg('<M-h>', 'n', false, true).callback ~= nil, '<M-h> mapped')
    eq(true, vim.fn.maparg('<C-j>', 'n', false, true).callback ~= nil, '<C-j> mapped')
  end,

  ['nvim: rejects bad options and directions'] = function()
    local nav = reset_nvim()
    eq(false, (pcall(nav.setup, { wrapp = true })), 'unknown option')
    eq(false, (pcall(nav.setup, { wrap = 'yes' })), 'wrong type')
    eq(false, (pcall(nav.setup, { keys = true })), 'keys = true')
    eq(false, (pcall(nav.setup, { keys = { west = '<C-h>' } })), 'unknown direction in keys')
    eq(false, (pcall(nav.setup, { keys = { left = true } })), 'key = true')
    eq(false, (pcall(nav.setup, { keys = { left = 123 } })), 'key = number')
    eq(false, (pcall(nav.setup, { keys = { left = '' } })), 'empty key')
    eq(false, (pcall(nav.setup, { rex_cmd = '' })), 'empty rex_cmd')
    eq(false, (pcall(nav.navigate, 'west')), 'unknown direction')
  end,

  -- Rex side
  ['rex: binds ctrl+h/j/k/l by default'] = function()
    local rex_side = load_rex_side(shell_foreground)
    rex_side.module.setup()
    local keys = vim.tbl_keys(rex_side.bindings)
    table.sort(keys)
    eq({ 'ctrl+h', 'ctrl+j', 'ctrl+k', 'ctrl+l' }, keys, 'bound keys')
  end,

  ['rex: sends Neovim the key itself'] = function()
    local rex_side = load_rex_side(nvim_foreground)
    rex_side.module.setup()
    eq(true, press(rex_side, 'ctrl+l'), 'handled')
    eq({}, rex_side.focused, 'focus moves')
    eq({ { block_id = 'block:1' } }, rex_side.process_args, 'process call args')
    eq({
      {
        session_id = 'session:1',
        block_id = 'block:1',
        event = {
          type = 'key',
          payload = {
            key = 'key_l',
            mods = 'ctrl',
            consumed_mods = '',
            text = '',
            unshifted_codepoint = 108,
            composing = false,
            action = 'press',
          },
        },
      },
    }, rex_side.sent, 'block.event calls')
  end,

  ['rex: builds key events from modifier names and physical keys'] = function()
    local rex_side = load_rex_side(nvim_foreground)
    rex_side.module.setup({
      keys = { left = 'alt+h', down = 'Option+Control+[KeyJ]', up = 'cmd+shift+k', right = 'ctrl+[Digit1]' },
    })
    local got = {}
    for _, key in ipairs({ 'alt+h', 'Option+Control+[KeyJ]', 'cmd+shift+k', 'ctrl+[Digit1]' }) do
      press(rex_side, key)
      local payload = rex_side.sent[#rex_side.sent].event.payload
      got[#got + 1] = { payload.key, payload.mods, payload.unshifted_codepoint }
    end
    eq({
      { 'key_h', 'alt', 104 },
      { 'key_j', 'ctrl+alt', 106 },
      { 'key_k', 'shift+super', 107 },
      { 'digit_1', 'ctrl', 49 },
    }, got, 'key, mods, codepoint')
  end,

  ['rex: passes the pressed key on when sending fails'] = function()
    for _, failure in ipairs({
      function()
        return nil, 'not_found'
      end,
      function()
        error('session_not_found')
      end,
    }) do
      local rex_side = load_rex_side(nvim_foreground)
      rex_side.call_result = failure
      rex_side.module.setup()
      eq(false, press(rex_side, 'ctrl+l'), 'handled')
      eq({}, rex_side.focused, 'focus moves')
    end
  end,

  ['rex: moves focus from other programs'] = function()
    local rex_side = load_rex_side(shell_foreground)
    rex_side.module.setup({ wrap = true })
    eq(true, press(rex_side, 'ctrl+h'), 'handled')
    eq({ { direction = 'left', wrap = true } }, rex_side.focused, 'focus moves')
  end,

  ['rex: moves focus when the process lookup fails'] = function()
    for _, failure in ipairs({
      function()
        return nil, 'block_id is required'
      end,
      function()
        error('not a terminal block')
      end,
    }) do
      local rex_side = load_rex_side(failure)
      rex_side.module.setup()
      eq(true, press(rex_side, 'ctrl+j'), 'handled')
      eq({ { direction = 'down', wrap = false } }, rex_side.focused, 'focus moves')
    end
  end,

  ['rex: keeps the keys from Vim, which has no Rex side'] = function()
    local rex_side = load_rex_side({ foreground = { name = 'vim', argv0 = 'vim', path = '/usr/bin/vim' } })
    rex_side.module.setup()
    eq(true, press(rex_side, 'ctrl+k'), 'handled')
  end,

  ['rex: matches the resolved path of a link to nvim'] = function()
    local rex_side =
      load_rex_side({ foreground = { argv0 = 'vim', path = '/opt/homebrew/Cellar/neovim/0.12.5/bin/nvim' } })
    rex_side.module.setup()
    press(rex_side, 'ctrl+k')
    eq(1, #rex_side.sent, 'key sent to the program')
    eq({}, rex_side.focused, 'focus moves')
  end,

  ['rex: matches the script an interpreter runs'] = function()
    local rex_side = load_rex_side({
      foreground = { name = 'node', argv0 = 'node', path = '/opt/homebrew/bin/node', script = '/home/me/bin/edit' },
    })
    rex_side.module.setup({ programs = { '^nvim$', '^edit$' } })
    press(rex_side, 'ctrl+k')
    eq(1, #rex_side.sent, 'key sent to the program')
  end,

  ['rex: merges keys and skips keys set to false'] = function()
    local rex_side = load_rex_side(shell_foreground)
    rex_side.module.setup({ keys = { left = 'alt+h', down = false } })
    local keys = vim.tbl_keys(rex_side.bindings)
    table.sort(keys)
    eq({ 'alt+h', 'ctrl+k', 'ctrl+l' }, keys, 'bound keys')
  end,

  ['rex: programs replaces the default list'] = function()
    local rex_side = load_rex_side({ foreground = { name = 'hx' } })
    rex_side.module.setup({ programs = { '^hx$' } })
    press(rex_side, 'ctrl+l')
    eq(1, #rex_side.sent, 'key sent to hx')

    rex_side = load_rex_side(nvim_foreground)
    rex_side.module.setup({ programs = { '^hx$' } })
    eq(true, press(rex_side, 'ctrl+l'), 'nvim handled')
  end,

  ['rex: rejects bad options'] = function()
    local rex_side = load_rex_side(shell_foreground)
    eq(false, (pcall(rex_side.module.setup, { wrapp = true })), 'unknown option')
    eq(false, (pcall(rex_side.module.setup, { wrap = 'yes' })), 'wrong type')
    eq(false, (pcall(rex_side.module.setup, { keys = { west = 'ctrl+h' } })), 'unknown direction')
    eq(false, (pcall(rex_side.module.setup, { keys = false })), 'keys = false')
    eq(false, (pcall(rex_side.module.setup, { keys = { left = true } })), 'key = true')
    eq(false, (pcall(rex_side.module.setup, { keys = { left = '' } })), 'empty key')
    eq(false, (pcall(rex_side.module.setup, { keys = { left = 'ctrl+b>h' } })), 'key sequence')
    eq(false, (pcall(rex_side.module.setup, { keys = { left = 'ctrl+left' } })), 'not a letter or digit')
    eq(false, (pcall(rex_side.module.setup, { keys = { left = 'hyper+h' } })), 'unknown modifier')
    eq(false, (pcall(rex_side.module.setup, { programs = { '[' } })), 'malformed pattern')
    eq(false, (pcall(rex_side.module.setup, { programs = { true } })), 'pattern not a string')
    eq({}, rex_side.bindings, 'nothing bound after errors')
  end,
}

local names = vim.tbl_keys(tests)
table.sort(names)
for _, name in ipairs(names) do
  local ok, err = pcall(tests[name])
  if ok then
    passed = passed + 1
    print('ok    ' .. name)
  else
    failed = failed + 1
    print('FAIL  ' .. name .. '\n     ' .. tostring(err))
  end
end
vim.system = real_system

print(('\n%d passed, %d failed'):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
