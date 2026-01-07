-- Override key binding APIs for the Cogine framework

local bindingOwnerFrame = CreateFrame("Frame")
local macroButtons = {}
local buttonIndex = 1

local function tostringOrNil(value)
    local valueType = type(value)
    if valueType == "string" or valueType == "number" then
        return tostring(value)
    end
    return nil
end

local function normalizeKey(key)
    local keyStr = tostringOrNil(key)
    if keyStr and keyStr ~= "" and not keyStr:match("^%s*$") then
        return keyStr
    end
    return nil
end

local function normalizeValue(value)
    local valueStr = tostringOrNil(value)
    if valueStr and valueStr ~= "" then
        return valueStr
    end
    return nil
end

local function validateBindingArgs(key, value)
    local keyStr = normalizeKey(key)
    if not keyStr then
        Cogine_RaiseEvent("COGINE_ERROR", "Invalid binding key: expected a non-empty, non-whitespace string or number.")
        return nil, nil
    end

    local valueStr = normalizeValue(value)
    if not valueStr then
        Cogine_RaiseEvent("COGINE_ERROR", "Invalid binding value: expected a non-empty string or number.")
        return nil, nil
    end

    if InCombatLockdown() then
        Cogine_RaiseEvent("COGINE_ERROR", "Cannot change override bindings during combat lockdown; retry after combat.")
        return nil, nil
    end

    return keyStr, valueStr
end

local function reportWoWError(context, keyStr, err)
    Cogine_RaiseEvent("COGINE_ERROR", context .. " failed for key '%s': %s", keyStr, tostring(err))
end

CogineBind_SetActionBinding = function(key, action)
    local keyStr, actionStr = validateBindingArgs(key, action)
    if not keyStr then
        return false
    end

    local ok, err = pcall(SetOverrideBinding, bindingOwnerFrame, true, keyStr, actionStr)
    if not ok then
        reportWoWError("Override binding", keyStr, err)
        return false
    end
    return true
end

CogineBind_SetSpellBinding = function(key, spell)
    local keyStr, spellStr = validateBindingArgs(key, spell)
    if not keyStr then
        return false
    end

    local ok, err = pcall(SetOverrideBindingSpell, bindingOwnerFrame, true, keyStr, spellStr)
    if not ok then
        reportWoWError("Spell binding", keyStr, err)
        return false
    end
    return true
end

CogineBind_SetItemBinding = function(key, item)
    local keyStr, itemStr = validateBindingArgs(key, item)
    if not keyStr then
        return false
    end

    local ok, err = pcall(SetOverrideBindingItem, bindingOwnerFrame, true, keyStr, itemStr)
    if not ok then
        reportWoWError("Item binding", keyStr, err)
        return false
    end
    return true
end

CogineBind_SetMacroTextBinding = function(key, macrotext)
    local keyStr, macroText = validateBindingArgs(key, macrotext)
    if not keyStr then
        return false
    end

    local buttonName = macroButtons[macroText]
    if not buttonName then
        buttonName = "CogineBind_MacroButton" .. buttonIndex
        buttonIndex = buttonIndex + 1

        local ok, err = pcall(function()
            local button = CreateFrame("Button", buttonName, UIParent, "SecureActionButtonTemplate")
            button:RegisterForClicks("AnyDown", "AnyUp")
            button:SetAttribute("type", "macro")
            button:SetAttribute("macrotext", macroText)
        end)
        if not ok then
            reportWoWError("Macro button creation", keyStr, err)
            return false
        end

        macroButtons[macroText] = buttonName
    end

    local ok, err = pcall(SetOverrideBindingClick, bindingOwnerFrame, true, keyStr, buttonName)
    if not ok then
        reportWoWError("Macro binding click", keyStr, err)
        return false
    end
    return true
end
