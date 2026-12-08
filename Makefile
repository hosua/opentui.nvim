.PHONY: build build-slim build-debug test spec ts-test integration smoke fmt check docs docs-check

# Every target runs against a throwaway XDG tree: no user config or plugins on
# the runtimepath (so CI and local runs see the same thing), and a bug can
# never touch real user data.
XDG_TMP = tmp=$$(mktemp -d) && \
  XDG_CONFIG_HOME=$$tmp/config XDG_DATA_HOME=$$tmp/data XDG_STATE_HOME=$$tmp/state XDG_CACHE_HOME=$$tmp/cache

# The compiled host binary (bin/opentui-nvim). Needs bun (https://bun.sh).
build:
	@command -v bun >/dev/null 2>&1 || { echo "build: bun is not installed (https://bun.sh)"; exit 1; }
	cd ts && bun install --frozen-lockfile >/dev/null && bun run build.ts

# Without Solid, three.js, WebGPU, QR codes and SSH (no owned plugin imports them): ~35 MB smaller on
# disk and ~9 MB less memory per window process. Test it with `OPENTUI_NVIM_SLIM=1 make test`.
build-slim:
	@OPENTUI_NVIM_SLIM=1 $(MAKE) --no-print-directory build

# Readable source and no bytecode in the binary, for debugging the host itself.
build-debug:
	@OPENTUI_NVIM_DEBUG=1 $(MAKE) --no-print-directory build

test: spec ts-test

spec:
	@$(XDG_TMP) nvim --headless -u NONE -l tests/run.lua spec; rc=$$?; rm -rf $$tmp; exit $$rc

# bun test, tsc and biome over ts/, run against the freshly built binary. Without bun it
# says why it skipped and passes.
ts-test:
	@if ! command -v bun >/dev/null 2>&1; then echo "ts-test: bun is not installed, skipping (https://bun.sh)"; exit 0; fi; \
	$(MAKE) --no-print-directory build >/dev/null && cd ts && bun test && bunx tsc --noEmit && bunx biome check . && echo "ts-test: ok"

# Under a hard time limit (NVIM_TEST_TIMEOUT seconds, default 300): a spec that spins fails the run.
integration:
	@bash scripts/run-nvim-tests.sh integration

smoke:
	@for t in tests/smoke/*_smoke.sh; do [ -e "$$t" ] || continue; echo "== $$t"; bash "$$t" || exit 1; done

fmt:
	stylua .
	cd ts && bunx biome check --write .

# The API docs (docs/api): every example runs against the real code and the built binary, and its
# `output` block is written (docs) or compared (check). index.json is rebuilt from the pages.
docs: build
	@$(XDG_TMP) nvim --headless -u NONE -l scripts/gen_docs.lua write; rc=$$?; rm -rf $$tmp; exit $$rc

docs-check: build
	@$(XDG_TMP) nvim --headless -u NONE -l scripts/gen_docs.lua check; rc=$$?; rm -rf $$tmp; exit $$rc

check: docs-check
	stylua --check .
