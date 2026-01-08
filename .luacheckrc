std = "lua51"
max_line_length = 120

globals = {
    "CogineBind_SetActionBinding",
    "CogineBind_SetSpellBinding",
    "CogineBind_SetItemBinding",
    "CogineBind_SetMacroTextBinding",
}

read_globals = {
    -- Cogine API
    "Cogine_RegisterCommand",
    "Cogine_GetAllRegisteredCommands",
    "Cogine_ExecuteString",
    "Cogine_RaiseEvent",
    "Cogine_GetLastError",
    "Cogine_PrintWarning",
    "Cogine_PrintInfo",
    "Cogine_GetConfig",
    -- WoW API and slash globals
    "CreateFrame",
    "UIParent",
    "InCombatLockdown",
    "SetOverrideBinding",
    "SetOverrideBindingSpell",
    "SetOverrideBindingItem",
    "SetOverrideBindingClick",
    "SlashCmdList",
    "SLASH_COGINE1",
    "GetAddOnMetadata",
    -- Busted
    "describe",
    "it",
    "before_each",
    "after_each",
}
