local M = {}

local local_defaults = {
    theme = "rose-pine",
    transparent = true,
}

local cached_local_config
function M.local_config()
    if not cached_local_config then
        local ok, cfg = pcall(require, "runfridge.local")
        cached_local_config = vim.tbl_extend("force", local_defaults, ok and cfg or {})
    end
    return cached_local_config
end

function M.is_git_repo()
    return vim.fn.finddir(".git", ".;") ~= ""
end

local transparent = false

function M.apply_transparency(color)
    vim.cmd.colorscheme(color or vim.g.colors_name)
    local groups = { "Normal", "NormalFloat", "NormalNC", "NvimTreeNormal", "NvimTreeNormalFloat", "NvimTreeNormalNC" }
    for _, group in ipairs(groups) do
        vim.api.nvim_set_hl(0, group, { bg = "none" })
    end
    vim.api.nvim_set_hl(0, "LineNr", { fg = "gray" })
    transparent = true
end

function M.toggle_transparency(color)
    if transparent then
        vim.cmd.colorscheme(color or vim.g.colors_name)
        transparent = false
    else
        M.apply_transparency(color)
    end
end

return M
