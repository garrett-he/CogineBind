# AGENTS.md

CogineBind is a World of Warcraft add-on extension for Cogine that binds keys to
actions, spells, items, and macro text via override bindings.

## Layout and load order

- `CogineBind.toc` declares `## Dependencies: Cogine` and loads, in order:
  `lib\bind.lua` then `etc\commands.lua`.
- `lib/bind.lua`: defines the four `CogineBind_Set*Binding` globals and creates
  the shared owner frame at load time.
- `etc/commands.lua`: registers `bind` through `Cogine_RegisterCommand`; it
  requires `Cogine_RegisterCommand` to exist at file load time.
- `spec/`: Busted specs run under Lua 5.1 with WoW API mocks.
- Public globals are flat `CogineBind_*` names. Never create a `CogineBind`
  table namespace, and do not add compatibility shims for legacy addon or
  command names.

## Lua 5.1 and WoW TOC rules

- Target Lua 5.1 (`5.1.5`). Forbidden: `goto`, integer division `//`, bitwise
  operators (`&`, `|`, `~`), `_ENV`, native `table.pack` / `table.unpack`
  (use `unpack`), and passing string chunks to `load` (5.1 `loadstring` is
  the string loader; avoid dynamic code loading unless strictly required).
- `.toc` file entries must use backslashes (`lib\bind.lua`), never forward
  slashes. Global functions must be defined in an earlier loaded file before
  another TOC file references them at load time.
- Do not change `## Interface` (5 values: `120107, 50504, 20506, 11509, 16001`)
  or `## Dependencies: Cogine` unless the user explicitly asks.
- Do not add SavedVariables to `CogineBind.toc`.
- `.luacheckrc`: declared exported `CogineBind_*` globals go in `globals`;
  WoW, Cogine, and Busted globals that are only read go in `read_globals`.
  Keep `std = "lua51"`, 4-space indentation, and lines <= 120 characters.

## API and error contracts

- All four `CogineBind_Set*Binding(key, value)` functions return a strict
  boolean and raise `Cogine_RaiseEvent("COGINE_ERROR", ...)` on every failure.
- Error vs warning split:
  - Invalid API args, combat lockdown, and caught WoW API/button errors raise
    `COGINE_ERROR` and return `false`.
  - `/cogine bind` input mistakes (missing/invalid `key`, no target) call
    `Cogine_PrintWarning` with the exact documented strings and must never
    modify `Cogine_GetLastError()`.
- Protected API calls must do an explicit `InCombatLockdown()` pre-check and
  return `false` (raising `COGINE_ERROR`) before calling WoW. `pcall` alone is
  not a substitute for the pre-check because protected calls may silently no-op
  instead of throwing. Wrap the WoW API calls and macro button setup in `pcall`.
- Read global functions (`Cogine_RaiseEvent`, `InCombatLockdown`,
  `SetOverrideBinding*`, `CreateFrame`, etc.) dynamically at call time; do not
  cache them in file-local variables (tests and Cogine reload hooks rely on
  dynamic lookup).

## Macro button contract (WoW Forever / Midnight)

- `macrotext` bindings click a `SecureActionButtonTemplate` button via
  `SetOverrideBindingClick` with `priority = true`.
- Cache buttons by exact macro text string (`macrotext -> buttonName`) with
  sequential names `CogineBind_MacroButton1`, `...2`, etc. Never mutate a
  cached button's `macrotext` to serve a different macro.
- Always call `button:RegisterForClicks("AnyDown", "AnyUp")` so both click
  edges reach Blizzard's handler under `ActionButtonUseKeyDown` 0 or 1.
- Never set the `useOnKeyDown` attribute (leave it `nil`) so the secure handler
  follows the CVar and runs the macro once per press or release.
- Only write to `macroButtons[macroText]` after button creation and attribute
  setup succeed inside `pcall`; failed attempts must not poison the cache or
  cause name collisions on retry.

## Override binding and reload boundaries

- All bindings use `priority = true` and are not persisted. `/reload` clears
  override bindings, macro buttons, command registry closures, and `on=`
  queues. Never claim bindings persist across reloads.

## Commands and tests

- Switch Lua and LuaRocks versions generically with `luaver use 5.1.5` and
  `luaver use-luarocks 3.11.1` when luaver is installed.
- Tests find Cogine in order: `COGINE_ROOT`, then `../Cogine`, then `Cogine/`.
- `just lint` runs `luacheck lib etc spec` (must be 0 warnings).
- `just test` runs `busted`; `just check` runs lint plus tests.
- `just build` runs `wowpack` (optional local packaging tool).
- Run a single spec with `busted spec/bind_spec.lua` (run from repo root).
- Every spec must snapshot watched globals (include `CogineBind_*` names
  explicitly) in `before_each` and restore all of them in `after_each`. Never
  replace Lua's global `error`. Keep test stdout free of stray prints.
- Simulate `/reload` by creating a completely fresh set of global mocks,
  frame/line/binding recorders, and clearing all `Cogine_`, `_Cogine`, and
  `CogineBind_` globals before reloading both TOCs. Do not manually fire old
  environment frames expecting the new registry to react.

## Keeping docs and checks in sync

When public behavior changes, update all of these together:

- `docs/API.md`, `README.md`, and `README_zhCN.md` (bilingual README structure
  and inline badges must stay in sync).
- `.luacheckrc` (if adding new public globals or reading new externals).
- `CogineBind.toc` (when adding a runtime `.lua` file; keep backslash paths).
- Relevant specs under `spec/`, plus `spec/toc_spec.lua` invariants.
