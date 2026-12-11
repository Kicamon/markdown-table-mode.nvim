# markdown-table-mode.nvim
Formats markdown table under cursor when you leave insert mode or input `|`.

### Screenshot
![Screenshot](https://i1.hdslb.com/bfs/new_dyn/cebdabd87fed06332bad9c89c3c13968389928486.gif@1052w_!web-dynamic.avif)

### Features

- Formats the table under the cursor when you leave insert mode or type `|`
- Column alignment is taken from the separator row — `---` / `:---` (left),
  `:-:` (center), `---:` (right) — so a right-aligned table stays right-aligned
  after formatting
- Only the cells actually present in a row are formatted: an unfinished row is
  not padded with empty cells, so you can keep filling it cell by cell
- `\|` escapes a literal pipe inside a cell
- The table's leading indentation is preserved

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
- `:Mtm all` — format all markdown tables in the current buffer (uses Treesitter `markdown` parser when available, with a line-scan fallback; fenced code blocks are skipped)

With `auto_start = true` the mode is enabled on its own for every buffer
matching `filetype`, so you don't have to run `:Mtm on` manually. It defaults to
`false`. `:Mtm off` still turns it off until `:Mtm on` (or `setup()`) is called
again.

`auto_start` lives under `options` and can also be passed at the top level for
convenience:

```lua
require('markdown-table-mode').setup({ auto_start = true })
```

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
    auto_start = false, -- start the plugin automatically in markdown buffers
    insert = true, -- when typing "|"
    insert_leave = true, -- when leaving insert
    pad_separator_line = false, -- add space in separator line
    align_style = 'default', -- alignment of new/unnamed columns: default, left, center, right
  },
})
```

`align_style` only applies to columns that have no separator marker yet — for
lazily added columns and for columns missing from the separator row. Columns
that already have a `:` marker in the separator row keep their alignment.
