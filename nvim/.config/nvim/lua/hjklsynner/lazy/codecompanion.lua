local secrets = require("hjklsynner.secrets")

return {
  "olimorris/codecompanion.nvim",
  dependencies = {
    "nvim-lua/plenary.nvim",
    "nvim-treesitter/nvim-treesitter",
    { "MeanderingProgrammer/render-markdown.nvim", ft = { "markdown", "codecompanion" } },
  },
  config  = function()
    require("codecompanion").setup({
  		extensions = {
    		mcphub = {
      			callback = "mcphub.extensions.codecompanion",
      			opts = {
        -- MCP Tools 
        			make_tools = true,              -- Make individual tools (@server__tool) and server groups (@server) from MCP servers
        			show_server_tools_in_chat = true, -- Show individual tools in chat completion (when make_tools=true)
        			add_mcp_prefix_to_tool_names = false, -- Add mcp__ prefix (e.g `@mcp__github`, `@mcp__neovim__list_issues`)
        			show_result_in_chat = true,      -- Show tool results directly in chat buffer
        			format_tool = nil,               -- function(tool_name:string, tool: CodeCompanion.Agent.Tool) : string Function to format tool names to show in the chat buffer
        -- MCP Resources
        			make_vars = false,               -- off: mcphub still targets codecompanion's old chat.variables table (renamed editor_context)
        -- MCP Prompts 
        			make_slash_commands = true,      -- Add MCP prompts as /slash commands
      			}
    		}
  		},
		strategies = {
			chat = {
				adapter = "claude_code", -- ACP agent via claude-agent-acp (mise npm:@agentclientprotocol/claude-agent-acp); uses your `claude` login
				system_prompt = [[
        			You are a helpful coding assistant integrated into Neovim.
        			You can automatically use available MCP tools (e.g., code search, file edit)
        			when appropriate, without waiting for explicit user commands like @mcp.
      			]],
				tools = {
					default_tools = { "mcp" },
				},
			},
			inline = {
				adapter = "copilot",
			}
		},

		prompt_library = {
    		["MCP Chat"] = {
      			strategy = "chat",
      			description = "Start a chat with all MCP tools available",
      			opts = { is_slash_cmd = false, auto_submit = false, short_name = "mcp" },
      			prompts = {
        			{ role = "user", content = [[@{mcp} ]] }, -- injects the universal MCP group
      			},
    		},
  		},
		
      adapters = {
		http =  {
        	anthropic = function()
				return require("codecompanion.adapters").extend("anthropic", {
          			env = {
            			api_key = secrets.anthropic_api_key,
          			},
        			})
				end,
		}
	}
    })

	vim.keymap.set({ "n", "v" }, "<leader>cc", "<cmd>CodeCompanionChat Toggle<cr>", { desc = "CodeCompanion: toggle chat" })

	vim.keymap.set("n", "<leader>am", function()
  require("codecompanion").prompt("mcp")
end, { desc = "CodeCompanion: MCP chat" })

	-- nvim-treesitter's main branch dropped nvim-treesitter.configs; blade/php_only/odin now ship built in
	local ts_langs = { "php", "html", "blade", "php_only", "odin" }
	require("nvim-treesitter").install(ts_langs)
	vim.api.nvim_create_autocmd("FileType", {
		pattern = { "php", "html", "blade", "odin" },
		callback = function() pcall(vim.treesitter.start) end,
	})

	vim.filetype.add({
		pattern = {
			[".*%.blade%.php"] = "blade",
		},
	})
	end,
}
