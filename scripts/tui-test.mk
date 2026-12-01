# Shared Makefile fragment for a plugin that has a TypeScript app (an OpenTUI UI).
#
#   TUI_DIR := tui
#   include <opentui.nvim>/scripts/tui-test.mk
#   test: tui-test
#
# A plugin installs nothing. `tui-link` points two git-ignored symlinks in $(TUI_DIR) at this
# checkout, so React and @opentui/* exist once, in <opentui.nvim>/ts/node_modules:
#   $(TUI_DIR)/.opentui     -> <opentui.nvim>/ts   (tsconfig.json extends ./.opentui/tsconfig.plugin.json)
#   $(TUI_DIR)/node_modules -> <opentui.nvim>/ts/node_modules
# `tui-test` runs bun test, tsc and biome in $(TUI_DIR). Without bun it says why it skipped
# and passes, so `make test` still works on a box that only has nvim.
TUI_DIR ?= tui
OPENTUI_TS := $(abspath $(dir $(lastword $(MAKEFILE_LIST)))../ts)

.PHONY: tui-link tui-test

tui-link:
	@ln -sfn "$(OPENTUI_TS)" "$(TUI_DIR)/.opentui"
	@if command -v bun >/dev/null 2>&1 && [ ! -d "$(OPENTUI_TS)/node_modules" ]; then \
	  (cd "$(OPENTUI_TS)" && bun install --frozen-lockfile >/dev/null) || exit 1; fi
	@ln -sfn "$(OPENTUI_TS)/node_modules" "$(TUI_DIR)/node_modules"

tui-test: tui-link
	@if ! command -v bun >/dev/null 2>&1; then echo "tui-test: bun is not installed, skipping the terminal UI tests (https://bun.sh)"; exit 0; fi; \
	cd $(TUI_DIR) && bun test && ./node_modules/.bin/tsc --noEmit && ./node_modules/.bin/biome check . && echo "tui-test: ok"
