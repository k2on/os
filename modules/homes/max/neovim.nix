{ self, ... }:
{
  den.aspects.max.homeManager =
    { pkgs, ... }:
    {
      imports = [
        self.inputs.nixvim.homeModules.nixvim
      ];

      programs.nixvim = {
        enable = true;
        # EDITOR, for whoever uses this home.
        defaultEditor = true;

        # Reuse the home's pkgs (which permit transparent.nvim, cale/home.nix)
        # rather than letting nixvim import its own nixpkgs off the flake
        # `follows`.
        nixpkgs.pkgs = pkgs;

        colorschemes.tokyonight.enable = true;

        globals = {
          mapleader = " ";
          maplocalleader = " ";
        };

        clipboard = {
          providers.wl-copy.enable = true;
          register = "unnamedplus";
        };

        opts = {
          background = "dark";
          relativenumber = true;
          cursorline = true;
          number = true;

          tabstop = 2;
          expandtab = true;

          signcolumn = "yes";

          updatetime = 250;

          list = true;
          listchars.__raw = "{ tab = '» ', trail = '·', nbsp = '␣' }";

        };

        extraConfigLua = ''
          vim.g.transparent_enabled = true
          require('transparent').setup({ exclude_groups = { "CursorLine" } })
          require('stay-centered').setup({ enable = true })
          require('mini.ai').setup()
        '';

        keymaps = [
          {
            mode = "n";
            key = "<Esc>";
            action = "<cmd>nohlsearch<CR>";
          }
          {
            mode = "n";
            key = "<leader>a";
            action.__raw = "function() require'harpoon':list():add() end";
          }
          {
            mode = "n";
            key = "<C-e>";
            action.__raw = "function() require'harpoon'.ui:toggle_quick_menu(require'harpoon':list()) end";
          }
          {
            mode = "n";
            key = "<C-j>";
            action.__raw = "function() require'harpoon':list():select(1) end";
          }
          {
            mode = "n";
            key = "<C-k>";
            action.__raw = "function() require'harpoon':list():select(2) end";
          }
          {
            mode = "n";
            key = "<C-l>";
            action.__raw = "function() require'harpoon':list():select(3) end";
          }
          {
            mode = "n";
            key = "<C-;>";
            action.__raw = "function() require'harpoon':list():select(4) end";
          }

          {
            mode = "n";
            key = "<leader>b";
            action = "<cmd>Neotree<CR>";
          }
          {
            mode = "n";
            key = "<leader>l";
            action = "<cmd>Neotree reveal<CR>";
          }
        ];

        autoCmd = [
          {
            event = [ "BufWritePre" ];
            pattern = "*";
            command = "lua vim.lsp.buf.format()";
          }
        ];

        diagnostic.settings.virtual_text = true;

        userCommands.W.command = "w";

        plugins = {

          web-devicons.enable = true;
          sleuth.enable = true;
          lastplace.enable = true;

          gitsigns.enable = true;
          highlight-colors.enable = true;
          todo-comments.enable = true;
          goyo.enable = true;

          treesitter = {
            enable = true;
            settings = {
              ensureInstalled = [
                "typescript"
                "rust"
                "php"
                "blade"
                "python"
                "nix"
                "nim"
              ];

              highlight = {
                enable = true;
              };

              indent = {
                enable = true;
              };
            };
          };

          lsp = {
            enable = true;

            servers = {
              tsgo.enable = true;
              tailwindcss.enable = false;
              biome.enable = false;
              rust_analyzer = {
                enable = true;
                installCargo = true;
                installRustc = true;
              };
              clangd.enable = true;
              phpactor.enable = true;
              pylsp.enable = true;
              pyright.enable = true;
              nixd.enable = true;
              # Checks as you type (nimls only checks on save). Needs nim and
              # nimble on PATH, see extraPackages.
              nim_langserver = {
                enable = true;
                settings.nim = {
                  autoCheckFile = true;
                  # Info messages ("Opening file ...") each need ENTER.
                  notificationVerbosity = "warning";
                };
                # The server only reads notificationVerbosity once it has the
                # settings, which is after the first file opens, so drop
                # info messages here too.
                extraOptions.handlers."window/showMessage".__raw = ''
                  function(err, result, ctx)
                    if result.type <= vim.lsp.protocol.MessageType.Warning then
                      return vim.lsp.handlers["window/showMessage"](err, result, ctx)
                    end
                  end
                '';
              };
            };

            keymaps = {
              extra = [
                {
                  mode = "n";
                  key = "gd";
                  action.__raw = "require('telescope.builtin').lsp_definitions";
                  options = {
                    desc = "LSP: [G]oto [D]efinition";
                  };
                }
                {
                  mode = "n";
                  key = "gr";
                  action.__raw = "require('telescope.builtin').lsp_references";
                  options = {
                    desc = "LSP: [G]oto [R]eferences";
                  };
                }
              ];

              lspBuf = {
                "<leader>." = {
                  mode = [
                    "n"
                    "x"
                  ];
                  action = "code_action";
                  desc = "Code action";
                };
              };
            };
          };

          lazydev.enable = true;
          luasnip.enable = true;

          telescope = {
            enable = true;

            extensions = {
              fzf-native.enable = true;
              ui-select.enable = true;
            };

            keymaps = {
              "<leader>sf" = {
                mode = "n";
                action = "find_files";
                options = {
                  desc = "[S]earch [F]iles";
                };
              };
              "<leader>sk" = {
                mode = "n";
                action = "live_grep";
                options = {
                  desc = "[S]earch [S]tring";
                };
              };
            };
            settings = {
              extensions.__raw = "{ ['ui-select'] = { require('telescope.themes').get_dropdown() } }";
            };
          };

          cmp = {
            enable = true;
            settings = {
              snippet = {
                expand = ''
                  function(args)
                    require('luasnip').lsp_expand(args.body)
                  end
                '';
              };

              completion = {
                completeopt = "menu,menuone,noinsert";
              };
              formatting = {
                format = ''require("nvim-highlight-colors").format'';
              };
              mapping = {
                "<CR>" = "cmp.mapping.confirm { select = true }";
                "<Tab>" = "cmp.mapping.select_next_item()";
                "<S-Tab>" = "cmp.mapping.select_prev_item()";
                "<Down>" = "cmp.mapping.select_next_item()";
                "<Up>" = "cmp.mapping.select_prev_item()";
                "<C-j>" = "cmp.mapping.select_next_item()";
                "<C-k>" = "cmp.mapping.select_prev_item()";
              };
              sources = [
                {
                  name = "lazydev";

                  group_index = 0;
                }
                { name = "nvim_lsp"; }
                { name = "luasnip"; }
                { name = "path"; }
                { name = "nvim_lsp_signature_help"; }
              ];
            };
          };

          harpoon = {
            enable = true;
            settings.settings = {
              save_on_toggle = true;
            };
          };
          neo-tree = {
            enable = true;
            settings = {
              window.width = 25;
              filesystem = {
                filtered_items = {
                  visible = true;
                };
              };
            };
          };
          wakatime.enable = true;
          autoclose.enable = true;
          ts-autotag.enable = true;
          bullets.enable = true;
          spider = {
            enable = true;
            settings = {
              subwordMovement = true;
              skipInsignificantPunctuation = false;
            };
            keymaps = {
              motions = {
                "w" = "w";
                "e" = "e";
                "b" = "b";
              };
            };
          };

          transparent.enable = true;
        };

        # nimlangserver runs nimsuggest, and `nimble dump` on every open file;
        # without nimble it segfaults (nil process in shutdownChildProcess).
        extraPackages = with pkgs; [
          nim
          nimble
        ];

        extraPlugins = with pkgs.vimPlugins; [
          stay-centered-nvim
          mini-ai
        ];

      };
    };
}
