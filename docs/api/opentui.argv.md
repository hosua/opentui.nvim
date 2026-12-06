# opentui.argv
<!-- type: function -->
`require("opentui").argv(subcmd, flags)` builds the argument list for the binary. It is pure: it starts nothing.

## Fields

- `subcmd`: `"md view"`, `"run"`, or a list such as `{ "md", "view" }`.
- `flags`: a table. A string or number becomes `--name=value`. `true` becomes `--name`. `false` and `nil` are dropped. A list repeats the flag.
- `flags._`: positionals placed right after the subcommand.
- `flags["--"]`: a list handed to the app after `--`.
- Flags are sorted by name, so the result is stable.
- Returns a list of strings.

## Examples

```lua value
return require("opentui").argv("md view", { file = "notes.md", title = "Notes", ["no-legend"] = true })
```

```output
{ "md", "view", "--file=notes.md", "--no-legend", "--title=Notes" }
```

```lua value
return require("opentui").argv("run", { _ = { "app.tsx" }, ["--"] = { "--flag", 3 } })
```

```output
{ "run", "app.tsx", "--", "--flag", "3" }
```

```lua value
return require("opentui").argv("html2md", { select = { "article", "h1" }, main = true, clean = false })
```

```output
{ "html2md", "--main", "--select=article", "--select=h1" }
```

## Errors

- None. A value that is a table of tables or a function is dropped.

## Feature flag

- None.
