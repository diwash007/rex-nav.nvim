local M = {}

function M.check()
  local nav = require('rex-nav')
  vim.health.start('rex-nav')

  if vim.fn.has('nvim-0.10') == 1 then
    vim.health.ok('Neovim 0.10 or later')
  else
    vim.health.error('Neovim 0.10 or later is required for vim.system()')
  end

  if (vim.env.REX_BLOCK or '') == '' then
    vim.health.warn(
      'REX_BLOCK is not set, so navigation stops at the edge of Neovim',
      { 'Rex sets REX_BLOCK for programs started in its panes. Start Neovim from a Rex pane.' }
    )
  elseif (vim.env.TMUX or '') ~= '' then
    vim.health.info('Running inside tmux, so navigation stops at the edge of Neovim')
  elseif vim.fn.has('gui_running') == 1 then
    vim.health.info('Running in a GUI, so navigation stops at the edge of Neovim')
  else
    vim.health.ok('Running in Rex pane ' .. vim.env.REX_BLOCK)
  end

  local executable = nav.executable()
  if vim.fn.executable(executable) == 1 then
    vim.health.ok('Rex CLI: ' .. vim.fn.exepath(executable))
  else
    vim.health.error(
      'Rex CLI not found: ' .. executable,
      { 'Rex puts its CLI in REX_BIN_DIR. Or set rex_cmd in setup().' }
    )
  end

  vim.health.info('Rex needs the plugin loaded in its own config too, or it keeps the keys. See :help rex-nav-rex')
end

return M
