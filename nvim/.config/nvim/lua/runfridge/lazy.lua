local lazypath = vim.fn.stdpath("data") .. "/lazy/lazy.nvim"
if not vim.uv.fs_stat(lazypath) then
    local lazyrepo = "https://github.com/folke/lazy.nvim.git"
    local out = vim.fn.system({
        "git",
        "clone",
        "--filter=blob:none",
        "--branch=stable",
        lazyrepo,
        lazypath,
    })
    if vim.v.shell_error ~= 0 then
        vim.api.nvim_echo({
            { "Failed to clone lazy.nvim:\n", "ErrorMsg" },
            { out, "WarningMsg" },
            { "\nPress any key to exit..." },
        }, true, {})
        vim.fn.getchar()
        os.exit(1)
    end
end
vim.opt.rtp:prepend(lazypath)

-- Each directory under lua/runfridge/plugins/ holds one spec file per plugin
local plugin_specs = {
    { import = "runfridge.plugins.utility" },
    { import = "runfridge.plugins.git" },
    { import = "runfridge.plugins.theme" },
    { import = "runfridge.plugins.interface" },
    { import = "runfridge.plugins.lsp" },
    { import = "runfridge.plugins.misc" },
}

require("lazy").setup(plugin_specs, {
    rocks = { enabled = false },
    checker = { enabled = false },
    install = { colorscheme = { "rose-pine", "habamax" } },
})
