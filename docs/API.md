# CogineBind API Reference

CogineBind is an extension for [Cogine](https://github.com/garrett-he/Cogine).
It registers one Cogine command (`bind` on `/cogine`) and four global Lua
functions for override key bindings.

## 1. Dependencies and load order

- CogineBind's own `CogineBind.toc` declares `## Dependencies: Cogine` and does
  not declare `SavedVariables` or `SavedVariablesPerCharacter`.
- `CogineBind.toc` loads `lib\bind.lua` and then `etc\commands.lua`. Because
  `etc/commands.lua` calls `Cogine_RegisterCommand` at file load time, Cogine's
  libraries (`lib/` and `etc/` plus `main.lua` from `Cogine.toc`) must already
  be loaded. The `## Dependencies: Cogine` directive guarantees that order.
- If your add-on calls CogineBind's Lua functions, declare in your own TOC:

  ```text
  ## Dependencies: Cogine, CogineBind
  ```

## 2. Lua binding functions

Four flat global functions are exported (there is no `CogineBind` table
namespace):

```lua
CogineBind_SetActionBinding(key, action)      -- returns boolean
CogineBind_SetSpellBinding(key, spell)        -- returns boolean
CogineBind_SetItemBinding(key, item)          -- returns boolean
CogineBind_SetMacroTextBinding(key, macrotext) -- returns boolean
```

### Parameters and normalization

- `key` (`string | number`): converted with `tostring`. Must not be `""` and
  must not consist only of whitespace characters (`^%s*$`).
- `action` / `spell` / `item` / `macrotext` (`string | number`): converted with
  `tostring`. Must not be the empty string `""` (whitespace-only strings other
  than empty are non-empty strings and are accepted by the Lua layer).
- Values are passed through as strings without stripping quotes, parsing macro
  syntax, or altering `=` characters. For example, `action` receives
  `SetOverrideBinding(owner, true, keyStr, actionStr)`, and `item` accepts a
  numeric item ID or an item link string supported by WoW's API.

### Return value and `COGINE_ERROR`

Every function returns a strict boolean: `true` on success and `false` on
failure. On every `false` return, the function raises
`Cogine_RaiseEvent("COGINE_ERROR", message, ...)`. Cogine's built-in
`COGINE_ERROR` listener prints a formatted error line and records the message
so `Cogine_GetLastError()` returns it. `Cogine_GetLastError()` is not cleared
by later successes.

`COGINE_ERROR` (and a `false` return) is triggered in exactly these cases:

1. Invalid `key` (wrong type, empty, or whitespace-only).
2. Invalid target value (wrong type or empty string).
3. Combat lockdown: `InCombatLockdown()` returns `true` during the pre-check.
   No WoW binding API or macro button method is called in this case. The error
   message states that bindings cannot change during combat lockdown.
4. Outside combat, a WoW or frame operation throws an error caught by `pcall`:
   - `SetOverrideBinding` (action bindings)
   - `SetOverrideBindingSpell` (spell bindings)
   - `SetOverrideBindingItem` (item bindings)
   - For macro text bindings: `CreateFrame`, `button:RegisterForClicks`,
     `button:SetAttribute("type", ...)`, `button:SetAttribute("macrotext", ...)`,
     or `SetOverrideBindingClick`.

In addition to `pcall` around the WoW calls, every function checks
`InCombatLockdown()` before touching protected APIs so combat rejections do not
depend on whether a specific client treats the call as a protected error.

### Owner frame and priority

`lib/bind.lua` creates a single unnamed owner frame once at load time:
`local bindingOwnerFrame = CreateFrame("Frame")`. All four override binding
calls pass this same frame as the binding owner and `true` as the second
argument (`priority`).

- `priority = true` gives the binding high priority over ordinary character or
  default key bindings.
- The owner frame and all override bindings belong to the current UI session.
  They are not saved to disk and are cleared on `/reload` or game restart.

### Macro button cache and Forever click-edge contract

`CogineBind_SetMacroTextBinding` implements macro text bindings without a native
`SetMacroTextBinding` client function (WoW has no such native API):

- Buttons are cached by the exact macro text string in a session-local table
  mapping `macrotext -> buttonName`. Binding the same macro text to several keys
  creates one button and reuses it; different macro texts always get separate
  buttons, and setting a binding never overwrites another button's `macrotext`.
- New button names are sequential: `CogineBind_MacroButton1`,
  `CogineBind_MacroButton2`, and so on, using a monotonically increasing counter.
- A new button is created as
  `CreateFrame("Button", buttonName, UIParent, "SecureActionButtonTemplate")`,
  then configured in one `pcall` with:
  - `button:RegisterForClicks("AnyDown", "AnyUp")`
  - `button:SetAttribute("type", "macro")`
  - `button:SetAttribute("macrotext", macroText)` (the attribute key is
    `macrotext` with a lowercase `t`, matching `SecureActionButtonTemplate`)
- The binding itself is applied with
  `SetOverrideBindingClick(bindingOwnerFrame, true, keyStr, buttonName)` inside
  `pcall`.
- If button creation or attribute setup fails, the macro text is **not** added
  to the cache, and the counter is not rolled back. A later retry builds a fresh
  button with a new, non-colliding name. (Any partially created frame from the
  failed attempt is left unbound and harmless.)

#### Why `AnyDown` + `AnyUp` and no `useOnKeyDown` attribute

On WoW Forever, `SecureActionButtonTemplate` does not register click edges by
itself beyond the default `LeftButtonUp`, and it has no built-in
`useOnKeyDown` attribute value (`nil`). With the default client CVar
`ActionButtonUseKeyDown = 1` (cast on key down), Blizzard's
`SecureActionButton_OnClick` handler expects `down = true` clicks, while a
button registered only for `LeftButtonUp` delivers `down = false` (or key-down
clicks are not registered at all). That mismatch made legacy macro button
implementations silently fail to run macros in Forever.

Registering `AnyDown` and `AnyUp` ensures both key-down and key-up click events
reach the secure button. Leaving `useOnKeyDown` unset (`nil`) lets Blizzard's
secure handler consult `ActionButtonUseKeyDown` on every click and ignore the
opposite edge itself, so the macro executes exactly once per key press whether
the CVar is `1` or `0`. CogineBind never reads or changes this CVar for you.

## 3. `/cogine bind` command

Registered with help text
`Bind a key to an action, spell, item, or macro`, listed by `/cogine help`.
CogineBind registers no slash command of its own.

### Dispatch and priority

`key` is required. Target priority is `action > spell > item > macrotext`,
decided by testing `args[name] ~= nil` in order:

- `action` -> `CogineBind_SetActionBinding(key, args.action)`
- `spell` -> `CogineBind_SetSpellBinding(key, args.spell)`
- `item` -> `CogineBind_SetItemBinding(key, args.item)`
- `macrotext` -> `CogineBind_SetMacroTextBinding(key, args.macrotext)`

The command passes the original (un-normalized) `key` value and target value to
the Lua function; `lib/bind.lua` performs string normalization and validation.
Only one target is ever called per command, with no fallback when the chosen
target fails validation.

### Exact warning texts (never modify last error)

The command handler validates input locally and calls `Cogine_PrintWarning`
with one of these exact messages, then returns immediately without calling any
binding function:

1. Missing `key` (`key == nil`, including `key=nil` or non-table `args`):
   `Missing required argument 'key'.`
2. Invalid `key` type (`boolean`, table, etc., such as `key=false`) or empty /
   whitespace-only key text (`key=""`, `key="  "`):
   `Argument 'key' must be a non-empty string or number.`
3. All four targets absent (`bind key=E`):
   `Specify one of 'action', 'spell', 'item', or 'macrotext'.`

Invariants for all three warning branches:

- Zero WoW binding calls and zero button creations occur.
- `Cogine_RaiseEvent("COGINE_ERROR", ...)` is **not** called.
- `Cogine_GetLastError()` is left completely unchanged.
- `Cogine_PrintWarning` adds Cogine's colored `[Cogine][WARNING]:` prefix and
  `|r` reset code when printing.

### Handler return vs `Cogine_ExecuteString` return

Cogine's command executor wraps `spec.handler` in `pcall` and returns `true` as
long as the handler runs without throwing and the pre-execution event gate
(`COGINE_COMMAND_EXECUTE`) was not vetoed. It discards the handler's return
values.

Therefore:

- A `bind` warning returns from the handler early -> `Cogine_ExecuteString`
  returns `true`.
- A `CogineBind_Set*Binding` call returns `false` and raises `COGINE_ERROR`
  (for invalid target type, combat lockdown, or WoW API error) -> handler
  returns normally -> `Cogine_ExecuteString` still returns `true`.
- `Cogine_ExecuteString` returns `false` only when command dispatch, argument
  parsing, or event registration fails, when the handler throws an uncaught
  Lua error, or when `if=` / `COGINE_COMMAND_EXECUTE` vetoes execution (a veto
  does **not** raise `COGINE_ERROR`).

## 4. Cogine parsing, `if=`, and `on=` rules

### `key=value` parsing and bare type conversion

- Parameter names match `[%w%-]+` (letters, digits, hyphens) followed by `=`.
  Underscores in parameter names cause a parse error.
- Bare tokens run to the next whitespace. A bare value that is empty (`key=`
  at end or before whitespace) or contains a quote character is rejected as a
  parse error (returns `false` from `Cogine_ExecuteString` and raises
  `COGINE_ERROR`). Bare `=` inside a value (`action=FOO=BAR`) is allowed.
- Quoted values (`'...'` or `"..."`) may contain spaces and `=`. Backslash
  escapes are not interpreted; the matching closing quote cannot appear inside
  the value, and the character after the closing quote must be whitespace or
  end of input. Quoted empty strings (`key=""`) parse to `""`.
- Bare `true` / `false` become booleans, bare `nil` becomes Lua `nil` (the key
  is assigned `nil`, which removes it from the `args` table), and integers or
  decimals become numbers (`key=1` -> numeric `1`, converted to `"1"` by the
  Lua API). Quoting prevents conversion (`key="nil"` is the string `"nil"`).

### `if=` conditions

- Evaluated by Cogine's `COGINE_COMMAND_EXECUTE` listener before the handler.
- `nil` passes; boolean `true`/`false` passes or vetoes directly; other
  non-string values print a warning and veto (`false`).
- String conditions are evaluated by Cogine's expression evaluator
  (`if='1 == 1'`). Invalid expressions print a warning and return false.

### `on=` event queues

- When `args.on` is a non-empty string, it is removed from `args` and the
  remaining arguments are stored in Cogine's per-event trigger queue. Queuing
  returns `true` and does **not** run the handler or evaluate `if=` immediately.
- Cogine's internal trigger frame dispatches each event by calling
  `executeCommand` with the stored `args` plus `(event, ...)`, evaluating
  `if=` at that moment and passing `(args, event, ...)` to the handler.
- Queued commands remain subscribed and fire on **every** matching event for
  the rest of the session. Queues live in Lua memory and are wiped on `/reload`.

## 5. Non-persistence and client limitations

- Override bindings (`SetOverrideBinding*` / `SetOverrideBindingClick`) are
  session-only WoW state. CogineBind stores no SavedVariables and does not
  replay bindings after `/reload`.
- Protected bindings cannot be applied during combat lockdown. Out-of-combat
  queues such as `on=PLAYER_REGEN_ENABLED` can retry after combat, provided the
  queue itself has not been cleared by a UI reload.
- Native macro restrictions still apply: secure/protected commands inside a
  macro are subject to Blizzard's combat and secure-execution rules, and a
  macro that invokes another macro is discarded by the client's macro parser
  rather than expanded.
