# CogineBind

**Bind shortcut keys to spells, items and macros through Cogine.**

[![CI](https://github.com/garrett-he/CogineBind/actions/workflows/ci.yml/badge.svg)](https://github.com/garrett-he/CogineBind/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](./LICENSE)
[![Lua 5.1](https://img.shields.io/badge/Lua-5.1-2C2D72.svg)](https://www.lua.org/manual/5.1/)
[![Interface](https://badgen.net/badge/Interface/WoW/orange)](./CogineBind.toc)

English · [简体中文](./README_zhCN.md)

CogineBind is an extension for [Cogine](https://github.com/garrett-he/Cogine),
the command and automation framework for World of Warcraft add-ons. It adds a
`bind` subcommand to `/cogine` and four Lua APIs for temporary override bindings
to actions, spells, items, and macro text.

- **Dependencies**: requires Cogine (`## Dependencies: Cogine` in
  `CogineBind.toc`). No saved variables are used.
- **Interface IDs**: `120107`, `50504`, `20506`, `11509`, `16001`.

## Installation

1. Install [Cogine](https://github.com/garrett-he/Cogine) first.
2. Place both the `Cogine` and `CogineBind` folders into the game's
   `Interface/AddOns` directory, keeping the folder names `Cogine` and
   `CogineBind` (not a `-main` download suffix).
3. Restart the game, or run `/reload` if both were added before login.

## Usage

Run bindings through Cogine's slash command `/cogine`:

```text
/cogine bind key=E spell="Fireball"
/cogine bind key=F action="CLICK PlayerFrame:LeftButton"
/cogine bind key=1 item=12345
/cogine bind key=M macrotext="/cast [@mouseover] Flash Heal"
```

### Target priority

Each `bind` call needs a non-empty `key` and at least one target argument.
If you supply more than one target, CogineBind uses them in this fixed order:

`action > spell > item > macrotext`

Priority uses argument presence (`~= nil`), not truthiness: for example,
`action=false spell=Fireball` selects `action` and is rejected by the Lua API
rather than falling back to `spell`.

### Quoting and bare values

Cogine parses arguments as `key=value` pairs:

- Values containing spaces or quotes must be wrapped in single or double
  quotes (`macrotext="/cast [@mouseover] Flash Heal"`). Backslash escapes are
  not supported inside quotes; the closing quote must be followed by a space
  or the end of the command.
- Values containing `=` should also be quoted for readability, although bare
  `action=FOO=BAR` is accepted by the parser.
- Parameter names may contain letters, digits, and hyphens (no underscores),
  which is why the macro argument is named `macrotext`.
- Unquoted values are converted: `true` and `false` become booleans, `nil`
  becomes Lua `nil` (so `key=nil` is treated as a missing key and `action=nil`
  as an omitted target), and integers or decimals become numbers (`key=1`
  reaches the Lua API as number `1` and is normalized to `"1"`). Quote a value
  such as `"true"` if you want to keep it as text.

Invalid command arguments print a warning and do nothing. For the exact
warning texts, see [docs/API.md](./docs/API.md).

### Conditions (`if=`) and event queues (`on=`)

Cogine supports `if=` and `on=` on any command, including `bind`:

```text
/cogine bind key=E spell=Fireball if=true
/cogine bind key=Q spell=Frostbolt if='1 == 1'
/cogine bind key=E macrotext="/cast Fireball" on=PLAYER_REGEN_ENABLED
```

- `if=` accepts booleans (`if=true`, `if=false`) or quoted expressions
  (`if='1 == 1'`). If the condition is false, execution is vetoed.
- `on=EVENT_NAME` queues the command for a game event and runs it **every**
  time the event fires during the current session.
- When `on=` and `if=` are combined, `if=` is evaluated **when each event
  fires**, not when the command is queued.
- Both the event queue and the override bindings live only in memory: `/reload`
  or restarting the game clears them. Use an external script or another
  add-on to re-issue bindings after a reload.

### Override bindings, combat lockdown, and reloads

- Bindings use WoW's override binding system with `priority=true`, temporarily
  overriding normal key bindings without changing default key settings.
- CogineBind does not persist bindings. `/reload` clears all override
  bindings, macro buttons, and queued commands.
- Protected bindings cannot be changed during combat. While `InCombatLockdown()`
  is true, binding calls return `false` and raise `COGINE_ERROR` (which prints
  an error and updates `Cogine_GetLastError()`). Queue a retry for when combat
  ends with `on=PLAYER_REGEN_ENABLED`, or re-run the command after combat.
- The Lua functions return `false` and raise `COGINE_ERROR` on any failure.
  Note that `Cogine_ExecuteString` still returns `true` for these failures
  because the command handler itself did not throw an exception.

### Macro bindings in WoW Forever and Midnight

`macrotext` bindings do not rely on a native macro-text binding API. Instead,
CogineBind creates secure buttons with `SecureActionButtonTemplate`, sets
`type="macro"` and the `macrotext` attribute, and binds keys to click them via
`SetOverrideBindingClick`.

For WoW Forever compatibility, each macro button explicitly registers both
click edges with `RegisterForClicks("AnyDown", "AnyUp")` and leaves the
`useOnKeyDown` attribute unset. This lets Blizzard's secure click handler follow
the `ActionButtonUseKeyDown` CVar automatically, so macros fire exactly once
whether cast-on-press is enabled or disabled — **you do not need to change any
CVar yourself**. It also fixes silent macro failures in legacy macro button
implementations that only registered `LeftButtonUp` and were filtered out when
`ActionButtonUseKeyDown=1`.

Client-side macro restrictions still apply and cannot be bypassed by an add-on:

- Protected commands inside a macro (such as casting protected spells or using
  protected items) remain subject to Blizzard's secure execution rules and can
  be blocked by the client.
- Nesting a macro inside another macro (calling one macro from another) is
  discarded by the client's macro parser rather than expanded.

## Lua API

CogineBind exposes four flat global functions, each returning a strict boolean:

```lua
CogineBind_SetActionBinding(key, action)   -- boolean
CogineBind_SetSpellBinding(key, spell)     -- boolean
CogineBind_SetItemBinding(key, item)       -- boolean
CogineBind_SetMacroTextBinding(key, text)  -- boolean
```

`key` and the value must be strings or numbers. Numbers are converted with
`tostring`. `key` must not be empty or whitespace-only, and the value must not
be an empty string. On failure, each function returns `false` and raises
`Cogine_RaiseEvent("COGINE_ERROR", ...)`. Full error conditions and button
lifecycle rules are documented in [docs/API.md](./docs/API.md).

Example:

```lua
local ok = CogineBind_SetMacroTextBinding("SHIFT-E", "/cast [@mouseover] Heal")
if not ok then
    -- Error was raised on COGINE_ERROR and recorded by Cogine
end
```

If your add-on calls these functions, declare the load dependency in its TOC so
Cogine and CogineBind load first:

```text
## Dependencies: Cogine, CogineBind
```

## Development

- Runtime and tests target **Lua 5.1** (`5.1.5`). With `luaver` installed:

  ```text
  luaver use 5.1.5
  luaver use-luarocks 3.11.1
  ```

- Tests locate Cogine in this order: the `COGINE_ROOT` environment variable,
  then `../Cogine`, then `Cogine/` relative to this repository.
- Task runner (`just`):

  | Command     | Action                                      |
  | ----------- | ------------------------------------------- |
  | `just`      | List available recipes                      |
  | `just lint` | Run `luacheck lib etc spec`                  |
  | `just test` | Run the `busted` test suite                 |
  | `just check`| Run `lint` and `test`                       |
  | `just build`| Package with `wowpack` (optional tool)      |

- Packaging uses `wowpack` and `.pkgmeta` to produce a `CogineBind` release
  folder and zip; development and test files are excluded from the package.
- Licensed under MIT; see [LICENSE](./LICENSE).
