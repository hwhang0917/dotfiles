local SLOT_COUNT = 9

local keys = {
	{ "<leader>a", function() require("harpoon"):list():add() end, desc = "Harpoon Add" },
	{ "<C-e>", function()
		local harpoon = require("harpoon")
		harpoon.ui:toggle_quick_menu(harpoon:list())
	end, desc = "Harpoon Menu" },
	{ "<C-S-P>", function() require("harpoon"):list():prev() end, desc = "Harpoon Prev" },
	{ "<C-S-N>", function() require("harpoon"):list():next() end, desc = "Harpoon Next" },
}
for slot = 1, SLOT_COUNT do
	table.insert(keys, {
		"<leader>" .. slot, function() require("harpoon"):list():select(slot) end, desc = "Harpoon " .. slot,
	})
end

return {
	"ThePrimeagen/harpoon",
	branch = "harpoon2",
	dependencies = { "nvim-lua/plenary.nvim" },
	keys = keys,
	config = function()
		require("harpoon"):setup({})
	end,
}
