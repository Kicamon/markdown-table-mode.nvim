# markdown-table-mode.nvim
Formats markdown table under cursor when you leave insert mode or input `|`.

### Screenshot
![Screenshot](./Screenshot.gif)

### Install

**vim.pack (Neovim >= 0.12)**

```lua
vim.pack.add({ 'https://github.com/Kicamon/markdown-table-mode.nvim' })
require('markdown-table-mode').setup()
```

**lazy.nvim**

```lua
{
  'Kicamon/markdown-table-mode.nvim',
  config = function()
    require('markdown-table-mode').setup()
  end
}
```

**vim-plug**

```vim
Plug 'Kicamon/markdown-table-mode.nvim'
lua require('markdown-table-mode').setup()
```

### Usage

- `:Mtm` — toggle markdown table mode
- `:Mtm on` / `:Mtm off` — enable / disable markdown table mode
- `:Mtm all` — format all markdown tables in the current buffer (uses Treesitter `markdown` parser when available, with line-scan fallback)

Lua API:

- `require('markdown-table-mode').format_markdown_table(line?)` — format the table at `line` (defaults to cursor line)
- `require('markdown-table-mode').format_markdown_table_all()` — format all tables in the current buffer

### Configuration

Default config:

```lua
require('markdown-table-mode').setup({
  filetype = {
    '*.md',
  },
  options = {
    insert = true, -- when typing "|"
    insert_leave = true, -- when leaving insert
    pad_separator_line = false, -- add space in separator line
    align_style = 'default', -- default, left, center, right
  },
})
```
