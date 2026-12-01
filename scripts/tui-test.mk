# Shared Makefile fragment for a plugin that has a TypeScript app (an OpenTUI UI).
#
#   OPENTUI_DIR ?= $(HOME)/dev/hosua/nvim/submodules/opentui.nvim
#   TUI_DIR     := tui
#   include $(OPENTUI_DIR)/scripts/tui-test.mk
#   test: tui-test
#
# `tui-test` runs bun test, tsc and biome in $(TUI_DIR). Without bun it says why it skipped
# and passes, so `make test` still works on a box that only has nvim.
TUI_DIR ?= tui

.PHONY: tui-test
tui-test:
	@if ! command -v bun >/dev/null 2>&1; then echo "tui-test: bun is not installed, skipping the terminal UI tests (https://bun.sh)"; exit 0; fi; \
	cd $(TUI_DIR) && bun install --frozen-lockfile >/dev/null && bun test && bunx tsc --noEmit && bunx biome check . && echo "tui-test: ok"
