local servers = {
    "lua_ls", "ts_ls", "eslint", "tailwindcss", "yamlls",
    "rust_analyzer", "jsonls", "html", "dockerls", "vue_ls",
}

-- Static path per Mason v2 docs
local vue_language_server_path = vim.fn.stdpath("data")
    .. "/mason/packages/vue-language-server/node_modules/@vue/language-server"

local cmp_kinds = {
    Text = "  ",
    Method = "  ",
    Function = "  ",
    Constructor = "  ",
    Field = "  ",
    Variable = "  ",
    Class = "  ",
    Interface = "  ",
    Module = "  ",
    Property = "  ",
    Unit = "  ",
    Value = "  ",
    Enum = "  ",
    Keyword = "  ",
    Snippet = "  ",
    Color = "  ",
    File = "  ",
    Reference = "  ",
    Folder = "  ",
    EnumMember = "  ",
    Constant = "  ",
    Struct = "  ",
    Event = "  ",
    Operator = "  ",
    TypeParameter = "  ",
}

local function configure_servers()
    vim.lsp.config("*", {
        capabilities = require("cmp_nvim_lsp").default_capabilities(),
    })

    vim.lsp.config("ts_ls", {
        init_options = {
            plugins = {
                {
                    name = "@vue/typescript-plugin",
                    location = vue_language_server_path,
                    languages = { "vue" },
                },
            },
        },
        filetypes = { "typescript", "javascript", "javascriptreact", "typescriptreact", "vue" },
        on_attach = function(client)
            if vim.bo.filetype == "vue" then
                client.server_capabilities.semanticTokensProvider.full = false
            end
        end,
    })

    vim.lsp.config("lua_ls", {
        settings = {
            Lua = {
                runtime = { version = "LuaJIT" },
                diagnostics = { globals = { "vim" } },
                workspace = {
                    library = vim.api.nvim_get_runtime_file("", true),
                    checkThirdParty = false,
                },
                telemetry = { enable = false },
            },
        },
    })

    vim.lsp.enable(servers)
end

local function configure_diagnostics()
    vim.diagnostic.config({
        signs = {
            text = {
                [vim.diagnostic.severity.ERROR] = "E",
                [vim.diagnostic.severity.WARN] = "W",
                [vim.diagnostic.severity.HINT] = "H",
                [vim.diagnostic.severity.INFO] = "I",
            },
        },
    })
end

-- Servers may return locations in virtual documents (e.g. jar:// for
-- library sources) and serve their text via workspace/textDocumentContent.
-- Neovim doesn't fetch it, so jumping there hits an empty buffer.
local content_timeout_ms = 10000
local content_schemes = {}
local function serve_document_content(client, scheme)
    if content_schemes[scheme] then
        return
    end
    content_schemes[scheme] = true
    vim.api.nvim_create_autocmd("BufReadCmd", {
        group = vim.api.nvim_create_augroup("LspTextDocumentContent", { clear = false }),
        pattern = scheme .. "://*",
        callback = function(args)
            local uri = args.match
            local response = client:request_sync(
                "workspace/textDocumentContent", { uri = uri }, content_timeout_ms, args.buf)
            local text = response and response.result and response.result.text
            if not text then
                vim.notify("LSP returned no content for " .. uri, vim.log.levels.WARN)
                return
            end
            vim.bo[args.buf].modifiable = true
            vim.api.nvim_buf_set_lines(args.buf, 0, -1, false, vim.split(text, "\r?\n"))
            vim.bo[args.buf].modifiable = false
            vim.bo[args.buf].modified = false
            vim.bo[args.buf].buftype = "nofile"
            vim.bo[args.buf].filetype = (client.config.filetypes or {})[1] or ""
        end,
    })
end

local function serve_advertised_document_content(client)
    local content = client and vim.tbl_get(client.server_capabilities, "workspace", "textDocumentContent")
    for _, scheme in ipairs(content and content.schemes or {}) do
        serve_document_content(client, scheme)
    end
end

local function set_buffer_keymaps(bufnr)
    local keymaps = {
        { "n", "gr", function() require("telescope.builtin").lsp_references() end, "LSP Goto Reference" },
        { "n", "gd", vim.lsp.buf.definition, "LSP Goto Definition" },
        { "n", "K", vim.lsp.buf.hover, "LSP Hover" },
        { "n", "<leader>vws", vim.lsp.buf.workspace_symbol, "LSP Workspace Symbol" },
        { "n", "<leader>vd", vim.diagnostic.setloclist, "LSP Show Diagnostics" },
        { "n", "[d", function() vim.diagnostic.jump({ count = -1, float = true }) end, "Previous Diagnostic" },
        { "n", "]d", function() vim.diagnostic.jump({ count = 1, float = true }) end, "Next Diagnostic" },
        { "n", "<leader>vca", vim.lsp.buf.code_action, "LSP Code Action" },
        { "n", "<leader>vrn", vim.lsp.buf.rename, "LSP Rename" },
        { "n", "<F2>", vim.lsp.buf.rename, "LSP Rename" },
        { "i", "<C-h>", vim.lsp.buf.signature_help, "LSP Signature Help" },
    }
    for _, keymap in ipairs(keymaps) do
        local mode, lhs, rhs, desc = unpack(keymap)
        vim.keymap.set(mode, lhs, rhs, { buffer = bufnr, desc = desc })
    end
end

local function configure_completion()
    local cmp = require("cmp")
    local luasnip = require("luasnip")

    require("luasnip.loaders.from_vscode").lazy_load()

    local cmp_select = { behavior = cmp.SelectBehavior.Select }
    ---@diagnostic disable-next-line: redundant-parameter
    cmp.setup({
        snippet = {
            expand = function(args)
                luasnip.lsp_expand(args.body)
            end,
        },
        sources = {
            { name = "nvim_lsp" },
            { name = "luasnip", keyword_length = 2 },
            { name = "buffer",  keyword_length = 3 },
            { name = "path" },
        },
        mapping = cmp.mapping.preset.insert({
            ["<C-p>"] = cmp.mapping.select_prev_item(cmp_select),
            ["<C-n>"] = cmp.mapping.select_next_item(cmp_select),
            ["<C-y>"] = cmp.mapping.confirm({ select = true }),
            ["<CR>"] = cmp.mapping.confirm({ select = true }),
            ["<C-Space>"] = cmp.mapping.complete(),
            ["<C-f>"] = cmp.mapping(function(fallback)
                if luasnip.jumpable(1) then
                    luasnip.jump(1)
                else
                    fallback()
                end
            end, { "i", "s" }),
            ["<C-b>"] = cmp.mapping(function(fallback)
                if luasnip.jumpable(-1) then
                    luasnip.jump(-1)
                else
                    fallback()
                end
            end, { "i", "s" }),
            ["<Tab>"] = cmp.mapping(function(fallback)
                if cmp.visible() then
                    cmp.select_next_item()
                elseif luasnip.expand_or_jumpable() then
                    luasnip.expand_or_jump()
                else
                    fallback()
                end
            end, { "i", "s" }),
            ["<S-Tab>"] = cmp.mapping(function(fallback)
                if cmp.visible() then
                    cmp.select_prev_item()
                elseif luasnip.jumpable(-1) then
                    luasnip.jump(-1)
                else
                    fallback()
                end
            end, { "i", "s" }),
        }),
        formatting = {
            format = function(_, vim_item)
                vim_item.kind = cmp_kinds[vim_item.kind] or ""
                return vim_item
            end,
        },
    })

    cmp.setup.cmdline("/", {
        mapping = cmp.mapping.preset.cmdline(),
        sources = {
            { name = "buffer" },
        },
    })

    cmp.setup.cmdline(":", {
        mapping = cmp.mapping.preset.cmdline(),
        sources = cmp.config.sources({
            { name = "path" },
        }, {
            {
                name = "cmdline",
                option = {
                    ignore_cmds = { "Man", "!" },
                },
            },
        }),
    })
end

return {
    "neovim/nvim-lspconfig",
    event = { "BufReadPre", "BufNewFile" },
    cmd = { "Mason", "MasonInstall", "MasonUpdate" },
    dependencies = {
        {
            "williamboman/mason.nvim",
            build = function()
                pcall(vim.cmd, "MasonUpdate")
            end,
        },
        { "williamboman/mason-lspconfig.nvim" },
        { "hrsh7th/nvim-cmp" },
        { "hrsh7th/cmp-nvim-lsp" },
        { "L3MON4D3/LuaSnip" },
        { "rafamadriz/friendly-snippets" },
        { "hrsh7th/cmp-buffer" },
        { "hrsh7th/cmp-path" },
        { "hrsh7th/cmp-cmdline" },
        { "saadparwaiz1/cmp_luasnip" },
    },
    config = function()
        require("mason").setup()
        require("mason-lspconfig").setup()

        configure_servers()
        configure_diagnostics()
        vim.api.nvim_create_autocmd("LspAttach", {
            callback = function(ev)
                serve_advertised_document_content(vim.lsp.get_client_by_id(ev.data.client_id))
                set_buffer_keymaps(ev.buf)
            end,
        })
        configure_completion()
    end,
}
