return {
	"hwhang0917/nvim-rosella",
	build = "npm install",
	init = function()
		vim.g.rosella = { mode = "fallback" }
	end,
}
