local map = vim.keymap.set
local silent = { silent = true }

vim.g.mapleader = " "
vim.g.maplocalleader = " "

-- Leave the IME in English before <Esc> so normal-mode keys work.
-- Only ibus is handled; other input methods fall through to a plain <Esc>.
map("n", "<C-[>", function()
    if vim.fn.executable("ibus") == 1 then
        print("Using Ibus, switching to English")
        vim.fn.system("ibus engine xkb:us::eng")
    end
    vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("<Esc>", true, true, true), "n", true)
end, silent)

-- Just for sanity
map("", "<Space>", "<Nop>", silent)
map("n", "Q", "<nop>", silent)

map("t", "<Esc><Esc>", "<C-\\><C-n>", silent)

-- Unhighlight search
map("n", "<leader>chl", ":nohl<CR>", silent)

-- Center navigation
map("n", "<C-d>", "<C-d>zz", silent)
map("n", "<C-u>", "<C-u>zz", silent)
map("n", "n", "nzzzv", silent)
map("n", "N", "Nzzzv", silent)

-- Move line up/down
map("n", "<leader>j", "ddp", silent)
map("n", "<leader>k", "ddkP", silent)

-- Register for yank and paste
map("x", "<leader>p", '"_dP', silent)

map({ "n", "v" }, "<leader>y", '"+y', silent)
map("n", "<leader>Y", '"+Y', silent)

map({ "n", "v" }, "<leader>d", '"_d', silent)

-- Substitute the word under the cursor (not silent: the command line must show)
map("n", "<leader>s", [[:%s/\<<C-r><C-w>\>/<C-r><C-w>/gI<Left><Left><Left>]])

-- Screen split
map("n", "<C-w>-", ":vsplit<CR>", silent)
map("n", "<C-w>_", ":split<CR>", silent)

-- Toggle line wrapping
map("n", "<leader>lw", function()
    vim.wo.wrap = not vim.wo.wrap
end, silent)

-- Move around error/warnings
map("n", "[g", function()
    vim.diagnostic.jump({ count = -1, float = true })
end, silent)
map("n", "]g", function()
    vim.diagnostic.jump({ count = 1, float = true })
end, silent)

-- Disable <C-o>
map("n", "<C-o>", "<nop>", silent)

-- :Format [range] via conform
vim.api.nvim_create_user_command("Format", function(args)
    local range = nil
    local has_range = args.count ~= -1
    if has_range then
        local end_line = vim.api.nvim_buf_get_lines(0, args.line2 - 1, args.line2, true)[1]
        range = {
            start = { args.line1, 0 },
            ["end"] = { args.line2, end_line:len() },
        }
    end
    require("conform").format({ async = true, lsp_format = "fallback", range = range })
end, { range = true })

-- Filter only the visually selected text (works great in visual block mode too)
-- Usage: Select text with Ctrl-V (block), v, or V → press <leader>! → type command (e.g. xxd) → Enter
map("x", "<leader>!", function()
    local cmd = vim.fn.input("Filter through command: ", "", "shellcmd")
    if cmd == "" then
        return
    end

    -- Register z round-trips the selection so block mode is preserved
    vim.cmd('normal! "zy')
    local selected_text = vim.fn.getreg("z")
    if selected_text == "" then
        vim.notify("No text selected", vim.log.levels.WARN)
        return
    end

    local output = vim.fn.system(cmd, selected_text)
    if vim.v.shell_error ~= 0 then
        vim.notify("Command failed:\n" .. output, vim.log.levels.ERROR)
        return
    end

    vim.fn.setreg("z", output)
    vim.cmd('normal! gv"zp')
end, { desc = "Filter visual selection (block/char/line) through external command" })
