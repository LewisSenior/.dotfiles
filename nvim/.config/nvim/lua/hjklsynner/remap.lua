vim.keymap.set("n", "<leader>gs", "<cmd>G<cr>")
vim.keymap.set("n", "<leader>ga", "<cmd>w!<cr><cmd>Git add %<cr>")
vim.keymap.set("n", "<leader>gc", "<cmd>Git commit<cr>")
vim.keymap.set("n", "<leader>gp", "<cmd>Git push<cr>")
vim.keymap.set("n", "<leader>q", "<cmd>q<cr>")
-- Project picker: a new tmux window under tmux. herdr can't open a popup from
-- its CLI, so under herdr the picker runs in a floating terminal that closes
-- itself once a workspace is chosen.
vim.keymap.set("n", "<C-f>", function()
	if vim.env.HERDR_ENV == "1" then
		local w = math.floor(vim.o.columns * 0.8)
		local h = math.floor(vim.o.lines * 0.8)
		local win = vim.api.nvim_open_win(vim.api.nvim_create_buf(false, true), true, {
			relative = "editor", style = "minimal", border = "rounded",
			width = w, height = h,
			row = math.floor((vim.o.lines - h) / 2), col = math.floor((vim.o.columns - w) / 2),
		})
		vim.fn.jobstart({ "herdr-sessionizer" }, {
			term = true,
			on_exit = function()
				if vim.api.nvim_win_is_valid(win) then vim.api.nvim_win_close(win, true) end
			end,
		})
		vim.cmd.startinsert()
	else
		vim.cmd("silent !tmux neww tmux-sessionizer")
	end
end, { desc = "Project sessionizer (tmux/herdr)" })
vim.keymap.set("n", "<leader>n", "<cmd>NERDTreeFocus<cr>")
vim.keymap.set("n", "<leader>t", "<cmd>NERDTreeToggle<cr>")
vim.keymap.set("n", "<leader>fu", "<cmd>Telescope lsp_references<cr>")
vim.keymap.set("n", "<leader>gd", "<cmd>Telescope lsp_definitions<cr>")
vim.keymap.set("n", "<leader>gi", "<cmd>Telescope lsp_implementations<cr>")
vim.keymap.set("n", "<leader>rn", "<cmd>lua vim.lsp.buf.rename()<cr>")
vim.keymap.set("n", "<leader>dn", "<cmd>lua vim.lsp.diagnostic.goto_next()<cr>")
vim.keymap.set("n", "<leader>dN", "<cmd>lua vim.lsp.diagnostic.goto_prev()<cr>")
vim.keymap.set("n", "<leader>dd", "<cmd>Telescope lsp_document_diagnostics<cr>")
vim.keymap.set("n", "<leader>dD", "<cmd>Telescope lsp_workspace_diagnostics<cr>")
vim.keymap.set("n", "<leader>xx", "<cmd>Telescope lsp_code_actions<cr>")
vim.keymap.set("n", "<leader>xd", "<cmd>%Telescope lsp_range_code_actions<cr>")
vim.keymap.set("n", "zz", ":bd<CR>", { noremap = true, silent = true })
