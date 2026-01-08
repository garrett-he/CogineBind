-- Register the bind command through Cogine's command dispatcher

Cogine_RegisterCommand("bind", "Bind a key to an action, spell, item, or macro", function(args)
    if type(args) ~= "table" then
        args = {}
    end

    local key = args["key"]
    if key == nil then
        Cogine_PrintWarning("Missing required argument 'key'.")
        return
    end

    local keyType = type(key)
    if keyType ~= "string" and keyType ~= "number" then
        Cogine_PrintWarning("Argument 'key' must be a non-empty string or number.")
        return
    end

    local keyText = tostring(key)
    if keyText == "" or keyText:match("^%s*$") then
        Cogine_PrintWarning("Argument 'key' must be a non-empty string or number.")
        return
    end

    if args["action"] ~= nil then
        CogineBind_SetActionBinding(key, args["action"])
        return
    end

    if args["spell"] ~= nil then
        CogineBind_SetSpellBinding(key, args["spell"])
        return
    end

    if args["item"] ~= nil then
        CogineBind_SetItemBinding(key, args["item"])
        return
    end

    if args["macrotext"] ~= nil then
        CogineBind_SetMacroTextBinding(key, args["macrotext"])
        return
    end

    Cogine_PrintWarning("Specify one of 'action', 'spell', 'item', or 'macrotext'.")
end)
