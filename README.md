# rex-nav.nvim

Move between Neovim windows and [Rex](https://www.superlogical.com/rex) panes
with the same keys, `ctrl+h/j/k/l` by default. It is
[vim-tmux-navigator](https://github.com/christoomey/vim-tmux-navigator) for Rex.

![alt+h/j/k/l moving between a shell, Neovim's windows and more Rex panes](https://raw.githubusercontent.com/diwash007/rex-nav.nvim/assets/demo.gif)

The demo uses [alt+h/j/k/l](#althjkl) with `wrap = true`.

## How it works

The plugin has two halves, and both are required:

- **Rex side** (`rex/rex-nav.lua`): binds the keys in Rex. When the focused
  pane runs Neovim, Rex sends Neovim the key. Otherwise Rex moves focus to the
  next pane.
- **Neovim side**: the keys move between Neovim windows. At Neovim's edge, it
  runs `rex focus <direction>` to move on to the next Rex pane.

Rex asks its server for the pane's foreground program, so pressing a key never
starts a process. Neovim starts `rex` only at its edge, and doesn't wait for it.

Rex sends Neovim the key itself, without the text the key typed. On a Mac,
Option+h may type `˙` rather than send alt+h, depending on Rex's Option key
setting; Neovim gets alt+h either way.

## Requirements

- Neovim 0.10 or later
- Rex, with its CLI. Rex puts the CLI in `$REX_BIN_DIR` for programs started in
  its panes, and the plugin looks there first.

## Installation

### 1. Neovim

With Neovim 0.12's built-in `vim.pack`:

```lua
vim.pack.add({ 'https://github.com/diwash007/rex-nav.nvim' })
require('rex-nav').setup()
```

With [lazy.nvim](https://github.com/folke/lazy.nvim):

```lua
{ 'diwash007/rex-nav.nvim', lazy = false, opts = {} }
```

`setup()` only creates four mappings, so lazy-loading the plugin saves nothing.

### 2. Rex

Rex has no plugin manager, but its config can load Lua modules from any folder
on `package.path`. Add the plugin's `rex` folder in your Rex config
(`~/.config/rex/init.lua`, or under `$XDG_CONFIG_HOME` or at `$REX_CONFIG` when
those are set):

```lua
-- vim.pack
package.path = package.path .. ';' .. os.getenv('HOME') .. '/.local/share/nvim/site/pack/core/opt/rex-nav.nvim/rex/?.lua'
-- lazy.nvim
package.path = package.path .. ';' .. os.getenv('HOME') .. '/.local/share/nvim/lazy/rex-nav.nvim/rex/?.lua'

require('rex-nav').setup()
```

If Neovim keeps its data somewhere else, this prints where the file is:

```vim
:lua print(vim.api.nvim_get_runtime_file('rex/rex-nav.lua', false)[1])
```

Check the config with `rex config check`, then apply it with
`rex config reload`. Rex keeps the code it loaded, so run `rex config reload`
again after updating the plugin.

## Configuration

Both halves must use the same keys. The defaults:

```lua
-- Neovim
require('rex-nav').setup({
  -- normal-mode keys; false maps none
  keys = { left = '<C-h>', down = '<C-j>', up = '<C-k>', right = '<C-l>' },
  -- continue from the opposite edge when no Rex pane lies that way
  wrap = false,
  -- the Rex CLI; defaults to $REX_BIN_DIR/rex, then rex on PATH
  rex_cmd = nil,
})
```

```lua
-- Rex
require('rex-nav').setup({
  -- Rex key names: a letter or digit with modifiers
  keys = { left = 'ctrl+h', down = 'ctrl+j', up = 'ctrl+k', right = 'ctrl+l' },
  -- Lua patterns for the programs that get the keys
  programs = { '^nvim$' },
  -- continue from the opposite edge when no pane lies that way
  wrap = false,
})
```

In both halves, setting some keys keeps the defaults for the rest, and a key set
to `false` stays unmapped.

`programs` is matched against the pane's foreground program: its name, the path
it was started as, and its path with links resolved, so a `vim` link to `nvim`
counts as Neovim. For a script run by an interpreter such as Python or Node, the
script's name is matched too. Only list programs that hand focus back to Rex at
their edge, as the Neovim side does. Vim isn't in the list: Vim would get the
keys and keep them.

### alt+h/j/k/l

`ctrl+h/j/k/l` takes those keys away from the shell, where `ctrl+l` clears the
screen. To use alt instead:

```lua
-- Neovim
require('rex-nav').setup({
  keys = { left = '<M-h>', down = '<M-j>', up = '<M-k>', right = '<M-l>' },
})
```

```lua
-- Rex
require('rex-nav').setup({
  keys = { left = 'alt+h', down = 'alt+j', up = 'alt+k', right = 'alt+l' },
})
```

### Mapping the keys yourself

With `keys = false`, map the functions yourself:

```lua
local nav = require('rex-nav')
vim.keymap.set('n', '<C-h>', nav.left)
vim.keymap.set('n', '<C-j>', nav.down)
vim.keymap.set('n', '<C-k>', nav.up)
vim.keymap.set('n', '<C-l>', nav.right)
```

To move out of `:terminal` buffers too:

```lua
vim.keymap.set('t', '<C-h>', [[<C-\><C-n><Cmd>lua require('rex-nav').left()<CR>]])
```

`navigate(direction)` takes `'left'`, `'down'`, `'up'` or `'right'`, and returns
`true` when focus moved between Neovim windows.

### tmux and ssh

Rex sends the keys only to Neovim running directly in a pane. In a pane running
tmux or ssh, Rex sees `tmux` or `ssh` as the foreground program and moves
between Rex panes, so use tmux's own keys there.

If you also use tmux in another terminal, the Neovim side stops at Neovim's
edge inside tmux. To hand off to tmux there, for example with
[nvim-tmux-navigation](https://github.com/alexghergh/nvim-tmux-navigation):

```lua
require('rex-nav').setup({ keys = false })

local tmux = {
  left = 'NvimTmuxNavigateLeft',
  down = 'NvimTmuxNavigateDown',
  up = 'NvimTmuxNavigateUp',
  right = 'NvimTmuxNavigateRight',
}
for key, direction in pairs({ h = 'left', j = 'down', k = 'up', l = 'right' }) do
  vim.keymap.set('n', '<C-' .. key .. '>', function()
    if vim.env.TMUX then
      vim.cmd(tmux[direction])
    else
      require('rex-nav').navigate(direction)
    end
  end)
end
```

## Troubleshooting

Run `:checkhealth rex-nav`.

- **The keys never reach Neovim:** the Rex side isn't loaded, or its keys differ
  from Neovim's. `rex keymap` shows what each key does in Rex.
- **Neovim doesn't move on to Rex panes:** Neovim isn't running directly in a
  Rex pane as a terminal UI. It stops at its edge when `$REX_BLOCK` is unset,
  inside tmux, and in GUIs such as Neovide.
- **Rex moves away from Neovim instead of sending it the key:** Neovim
  isn't the pane's foreground program. If a shell script starts Neovim, Rex sees
  the shell: start Neovim with `exec nvim` in the script.

Moving focus out of a zoomed pane ends the zoom.

## Development

```sh
nvim -l tests/run.lua    # run the tests
stylua --check .         # check formatting
```

## License

MIT
