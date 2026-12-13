local api, fn, ffi = vim.api, vim.fn, require('ffi')
local group = api.nvim_create_augroup('MTMgroup', { clear = true })
local active_group = api.nvim_create_augroup('MTMactive', { clear = true })
local mtm_startup = false
local active_bufs = {}
local align_pos = {}
local subcommands = { 'on', 'off', 'all' }

ffi.cdef([[
  typedef int32_t linenr_T;
  char *ml_get(linenr_T lnum);
]])

local alignment = {
  ['default'] = '--',
  ['left'] = ':-',
  ['center'] = '::',
  ['right'] = '-:',
}

local opt = {
  filetype = {
    '*.md',
  },
  options = {
    auto_start = false, -- start the plugin automatically in markdown buffers
    insert = true, -- when typing "|"
    insert_leave = true, -- when leaving insert
    pad_separator_line = false, -- add space in separator line
    align_style = 'default', -- default, left, center, right
  },
}

---check the given line is a row of a markdown table, e.g. `| a | b |`
---@param line_number integer line number of the current buffer
---@return boolean
local function check_line_in_table(line_number)
  local line = ffi.string(ffi.C.ml_get(line_number))
  return string.match(line, '^%s*|.*|%s*$')
end

---check the cells come from a separator line, e.g. `|---|:--:|---:|`
---@param cells table cells of the line
---@return boolean
local function is_separator(cells)
  if not cells or #cells == 0 then
    return false
  end
  for _, c in ipairs(cells) do
    if c == '' or not (c:match('^:?%-*:?$') or c == '::') then
      return false
    end
  end
  return true
end

---split a table line into trimmed cells, `\|` keeps a pipe inside a cell
---@param line string raw line of the table
---@return table
local function line_to_cells(line)
  local body = line:match('^%s*|(.*)|%s*$') or line
  local cells, start, i = {}, 1, 1

  while i <= #body do
    local char = body:sub(i, i)
    if char == '\\' then
      i = i + 2
    elseif char == '|' then
      cells[#cells + 1] = body:sub(start, i - 1):match('^%s*(.-)%s*$')
      start, i = i + 1, i + 1
    else
      i = i + 1
    end
  end

  cells[#cells + 1] = body:sub(start):match('^%s*(.-)%s*$')

  return cells
end

---pad one cell to the column width, the padding side follows its alignment
---@param cell string content of the cell
---@param width integer display width of the column
---@param index integer column index, used to look up the alignment
---@return string
local function format_cell(cell, width, index)
  width = width - fn.strdisplaywidth(cell)
  cell = ' ' .. cell .. ' '
  local pos = align_pos and align_pos[index] or 0
  if pos <= 1 then
    cell = cell .. string.rep(' ', width)
  elseif pos == 2 then
    cell = string.rep(' ', width) .. cell
  else
    cell = string.rep(' ', math.floor(width / 2)) .. cell .. string.rep(' ', math.ceil(width / 2))
  end
  return cell
end

---find the first and the last line number of the table around the cursor line
---@param cursor_pos integer[] cursor position, { line, col }
---@param range integer -1 to search upward, 1 to search downward
---@return integer
local function find_table_range(cursor_pos, range)
  local start_line_number, end_line_number = cursor_pos[1], range == -1 and 1 or fn.line('$')

  for i = start_line_number, end_line_number, range do
    if not check_line_in_table(i) then
      return i - range
    end
    if i == end_line_number then
      return i
    end
  end

  return -1
end

---convert a list of table lines to a list of cell lists
---@param tab string[] raw markdown table lines
---@return table
local function table_to_cells(tab)
  local cells = {}
  for i = 1, #tab do
    table.insert(cells, line_to_cells(tab[i]))
  end
  return cells
end

---calculate the display width of every column, the separator line is skipped
---@param cells table cells of the table
---@return integer[]
local function get_max_cells_width(cells)
  local width = {}
  for _ = 1, #cells[1] do
    table.insert(width, 0)
  end

  for i = 1, #cells do
    if i == 2 then
      goto continue
    end

    if #cells[i] > #width then
      for _ = 1, #cells[i] - #width do
        table.insert(width, 0)
      end
    end
    for _, cell in ipairs(cells[i]) do
      width[_] = math.max(width[_], cell and fn.strdisplaywidth(cell) or 0)
    end

    ::continue::
  end
  return width
end

---collect everything needed to format the table at `line`, or at the cursor line
---@param line integer|nil line number inside the table
---@return table|nil nil when the whole table cannot be found
local function get_table_infos(line)
  local table_infos = {}
  local cursor_pos = line and { line, 0 } or api.nvim_win_get_cursor(0)
  table_infos.table_start_line_number, table_infos.table_end_line_number =
    find_table_range(cursor_pos, -1), find_table_range(cursor_pos, 1)
  if table_infos.table_start_line_number > table_infos.table_end_line_number then
    return nil
  end
  table_infos.current_table = api.nvim_buf_get_lines(
    0,
    table_infos.table_start_line_number - 1,
    table_infos.table_end_line_number,
    true
  )
  if not table_infos.current_table[1] then
    return nil
  end
  table_infos.indent = table_infos.current_table[1]:match('^(%s*)') or ''
  table_infos.cells = table_to_cells(table_infos.current_table)
  table_infos.max_cells_width = get_max_cells_width(table_infos.cells)
  return table_infos
end

---render the separator line, keeping the `:` alignment markers of every cell
---@param cells string[] cells of the separator line
---@param width integer[] display width of every column
---@param indent string leading whitespace of the table
---@return string
local function format_separator_line(cells, width, indent)
  local line, bias = indent .. '|', opt.options.pad_separator_line
  for i = 1, #width do
    local cell = cells[i] or alignment[opt.options.align_style]
    local left_char, right_char = cell:sub(1, 1), cell:sub(#cell)
    local num = width[i] or 0
    if bias then
      num = num - 2
      left_char = ' ' .. left_char
      right_char = right_char .. ' '
    end
    line = line .. left_char .. string.rep('-', num) .. right_char .. '|'
  end
  return line
end

---read the alignment of every column from the separator line, 0 means default
---or left, 1 left, 2 right, 3 center; missing columns use `align_style`
---@param cells string[] cells of the separator line
---@param width integer column count of the table
local function align_init(cells, width)
  align_pos = {}
  for i = 1, width do
    local cell = cells[i] or alignment[opt.options.align_style]
    local left_char, right_char = cell:sub(1, 1), cell:sub(#cell)

    align_pos[i] = (left_char == ':' and 1 or 0) + (right_char == ':' and 2 or 0)
  end
end

---render the cells back to formatted markdown table lines
---@param cells table cells of the table
---@param max_cells_width integer[] display width of every column
---@param indent string leading whitespace of the table
---@return string[]
local function cells_to_table(cells, max_cells_width, indent)
  local lines = {}
  align_init(cells[2] or {}, #max_cells_width)
  for i = 1, #cells do
    local line = indent .. '|'
    if i == 2 then
      line = format_separator_line(cells[i], max_cells_width, indent)
    else
      for j = 1, #max_cells_width do
        line = line .. format_cell(cells[i][j] or '', max_cells_width[j] or 0, j) .. '|'
      end
    end
    table.insert(lines, line)
  end
  align_pos = nil
  return lines
end

---append an empty column to the separator and to the body rows, then write the
---whole table back to the buffer
---@param table_infos table table infos returned by `get_table_infos`
local function add_new_col(table_infos)
  if #table_infos.current_table == 1 then
    table.insert(table_infos.current_table, table_infos.indent .. '|')
  end

  if #table_infos.cells == 1 or #table_infos.cells[2] < #table_infos.cells[1] then
    table_infos.current_table[2] = table_infos.current_table[2]:gsub('%s+$', '')
      .. alignment[opt.options.align_style]
      .. '|'
    for i = 3, #table_infos.current_table do
      table_infos.current_table[i] = table_infos.current_table[i]:gsub('%s+$', '') .. '  |'
    end
  end

  api.nvim_buf_set_lines(
    0,
    table_infos.table_start_line_number - 1,
    table_infos.table_end_line_number,
    true,
    table_infos.current_table
  )
end

---format the table at `line`, `line` defaults to the cursor line
---@param line integer|nil line number inside the table
---@return integer|nil line number of the last line of the formatted table
local function format_markdown_table(line)
  line = line or fn.line('.')
  if not check_line_in_table(line) then
    return
  end
  local table_infos = get_table_infos(line)
  if not table_infos or not is_separator(table_infos.cells[2]) then
    return
  end
  local lines = cells_to_table(table_infos.cells, table_infos.max_cells_width, table_infos.indent)
  api.nvim_buf_set_lines(
    0,
    table_infos.table_start_line_number - 1,
    table_infos.table_end_line_number,
    true,
    lines
  )
  return table_infos.table_end_line_number
end

---handle the `|` typed in insert mode: align the whole table and move the cursor
---past the inserted pipe, an escaped pipe (`\|`) is only moved over
local function format_markdown_table_lines()
  local current_line = api.nvim_get_current_line()
  local cursor_pos = api.nvim_win_get_cursor(0)

  if current_line:sub(cursor_pos[2] - 1, cursor_pos[2] - 1) == '\\' then
    api.nvim_win_set_cursor(0, { cursor_pos[1], cursor_pos[2] + 1 })
    return
  end

  if check_line_in_table(fn.line('.')) then
    local table_infos = get_table_infos()
    if not table_infos then
      return
    end
    if
      cursor_pos[1] == table_infos.table_start_line_number and is_separator(table_infos.cells[2])
    then
      add_new_col(table_infos)
    end
    format_markdown_table()
    local length = string.len(api.nvim_get_current_line())
    api.nvim_win_set_cursor(0, { cursor_pos[1], length })
  else
    api.nvim_win_set_cursor(0, { cursor_pos[1], cursor_pos[2] + 1 })
  end
end

---check a raw line looks like a markdown separator line, e.g. `|---|:--:|---:|`
---@param line string raw line of the buffer
---@return boolean
local function is_separator_line(line)
  return line:match('^%s*|[%s:%-|]+|%s*$') ~= nil and line:find('%-') ~= nil
end

---format every table of the buffer line by line, fenced code blocks are skipped
local function format_markdown_table_all_fallback()
  local last_line = fn.line('$')
  local i = 1
  local fence = nil

  while i <= last_line do
    local line = ffi.string(ffi.C.ml_get(i))
    local open_fence = not fence and (line:match('^%s*(```+)') or line:match('^%s*(~~~+)'))

    if open_fence then
      fence = open_fence
      i = i + 1
    elseif fence then
      local close_fence = line:match('^%s*(' .. fence:sub(1, 1) .. '+)%s*$')
      if close_fence and #close_fence >= #fence then
        fence = nil
      end
      i = i + 1
    elseif
      check_line_in_table(i)
      and i < last_line
      and is_separator_line(ffi.string(ffi.C.ml_get(i + 1)))
    then
      local end_line = format_markdown_table(i)
      i = (end_line or i) + 1
    else
      i = i + 1
    end
  end
end

---format every table of the buffer, prefer the Treesitter `pipe_table` node and
---fall back to the line scanner when the parser or the query is not available
local format_markdown_table_all = coroutine.create(function()
  while true do
    local ok, parser = pcall(vim.treesitter.get_parser, 0, 'markdown')
    local qok, query = false, nil
    if ok and parser then
      qok, query = pcall(vim.treesitter.query.parse, 'markdown', '(pipe_table) @table')
    end

    if ok and parser and qok and query then
      for _, tree in ipairs(parser:parse() or {}) do
        for _, node in query:iter_captures(tree:root(), 0) do
          format_markdown_table(node:start() + 1)
        end
      end
    else
      format_markdown_table_all_fallback()
    end

    coroutine.yield()
  end
end)

---enable the plugin for one buffer, it creates the InsertLeave autocmd and the
---`|` keymap; attaching an already active buffer does nothing
---@param bufnr integer|nil buffer number, defaults to the current buffer
local function attach(bufnr)
  bufnr = bufnr or api.nvim_get_current_buf()
  if not api.nvim_buf_is_valid(bufnr) or active_bufs[bufnr] then
    return
  end

  local acid = nil
  if opt.options.insert_leave then
    acid = api.nvim_create_autocmd('InsertLeave', {
      group = active_group,
      buffer = bufnr,
      -- format the table every time insert mode is left
      callback = function()
        format_markdown_table()
      end,
    })
  end
  if opt.options.insert then
    -- insert the pipe first, format the table once the text reached the buffer
    vim.keymap.set('i', '|', function()
      vim.schedule(function()
        vim.defer_fn(function()
          format_markdown_table_lines()
        end, 5)
      end)
      return '|'
    end, { buffer = bufnr, expr = true })
  end
  active_bufs[bufnr] = acid or true
end

---disable the plugin for one buffer and drop what `attach` created
---@param bufnr integer|nil buffer number, defaults to the current buffer
local function detach(bufnr)
  bufnr = bufnr or api.nvim_get_current_buf()
  local state = active_bufs[bufnr]
  if not state then
    return
  end

  if type(state) == 'number' then
    pcall(api.nvim_del_autocmd, state)
  end
  if opt.options.insert and api.nvim_buf_is_valid(bufnr) then
    pcall(vim.keymap.del, 'i', '|', { buffer = bufnr })
  end
  active_bufs[bufnr] = nil
end

---disable the plugin for every active buffer
local function detach_all()
  for _, bufnr in ipairs(vim.tbl_keys(active_bufs)) do
    detach(bufnr)
  end
  api.nvim_clear_autocmds({ group = active_group })
end

---check the buffer name matches one of the `filetype` patterns
---@param bufnr integer buffer number
---@return boolean
local function buf_is_markdown(bufnr)
  local name = fn.fnamemodify(api.nvim_buf_get_name(bufnr), ':t')
  if name == '' then
    return false
  end
  for _, pattern in ipairs(opt.filetype) do
    if fn.match(name, fn.glob2regpat(pattern)) >= 0 then
      return true
    end
  end
  return false
end

---(re)initialize the plugin: reset the state, merge the user options, register
---the `:Mtm` command and the buffer autocmds, then attach the current buffer
---when `auto_start` is enabled
---@param opts table|nil user options
local function setup(opts)
  detach_all()
  api.nvim_clear_autocmds({ group = group })
  opt = vim.tbl_deep_extend('force', opt, opts or {})
  mtm_startup = opt.options.auto_start

  -- :Mtm [on|off|all], an empty argument toggles the mode
  api.nvim_create_user_command('Mtm', function(args)
    if args.args == 'all' then
      coroutine.resume(format_markdown_table_all)
      return
    end
    if args.args == 'on' then
      mtm_startup = true
      vim.notify('Markdown table mode on')
    elseif args.args == 'off' then
      mtm_startup = false
      vim.notify('Markdown table mode off')
    elseif args.args == '' then
      mtm_startup = not mtm_startup
      vim.notify('Markdown table mode ' .. (mtm_startup and 'on' or 'off'))
    else
      vim.notify('Unknown Mtm subcommand: ' .. args.args, vim.log.levels.WARN)
      return
    end
    if mtm_startup then
      attach(api.nvim_get_current_buf())
    else
      detach_all()
    end
  end, {
    desc = 'Markdown table mode',
    nargs = '?',
    -- only the first argument is completed
    complete = function(arg_lead, cmd_line)
      local parts = vim.split(cmd_line, '%s+', { trimempty = true })
      if #parts > 2 or (#parts == 2 and cmd_line:sub(-1) == ' ') then
        return {}
      end
      return vim.tbl_filter(function(item)
        return vim.startswith(item, arg_lead)
      end, subcommands)
    end,
  })
  api.nvim_create_autocmd('BufEnter', {
    group = group,
    pattern = opt.filetype,
    -- attach automatically while the mode is on
    callback = function(ev)
      if mtm_startup then
        attach(ev.buf)
      end
    end,
  })
  api.nvim_create_autocmd({ 'BufDelete', 'BufWipeout' }, {
    group = group,
    -- forget buffers that are gone, their autocmds die with them
    callback = function(ev)
      active_bufs[ev.buf] = nil
    end,
  })

  if mtm_startup then
    local bufnr = api.nvim_get_current_buf()
    if buf_is_markdown(bufnr) then
      attach(bufnr)
    end
  end
end

return {
  setup = setup,
  format_markdown_table = format_markdown_table,
  -- public entry point of the coroutine above
  format_markdown_table_all = function()
    coroutine.resume(format_markdown_table_all)
  end,
}
