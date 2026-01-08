local helper = dofile("spec/helper.lua")

describe("lib/bind.lua", function()
    local watchedGlobals = {
        "CreateFrame", "UIParent", "InCombatLockdown", "SetOverrideBinding",
        "SetOverrideBindingSpell", "SetOverrideBindingItem", "SetOverrideBindingClick",
        "print", "CogineConfig",
        "CogineBind_SetActionBinding", "CogineBind_SetSpellBinding",
        "CogineBind_SetItemBinding", "CogineBind_SetMacroTextBinding",
    }

    local snapshot
    local createdFrames
    local calls
    local combat
    local attributeWrites
    local failAttribute
    local failClicks

    local function totalBindingCalls()
        return #calls.action + #calls.spell + #calls.item + #calls.click
    end

    local function getButtons()
        local buttons = {}
        for _, frame in ipairs(createdFrames) do
            if frame.frameType == "Button" then
                buttons[#buttons + 1] = frame
            end
        end
        return buttons
    end

    before_each(function()
        snapshot = helper.saveGlobals(watchedGlobals)
        createdFrames = {}
        calls = { action = {}, spell = {}, item = {}, click = {} }
        combat = false
        attributeWrites = 0
        failAttribute = false
        failClicks = false

        _G.print = function() end
        _G.CogineConfig = {}
        _G.UIParent = { name = "UIParent" }
        _G.InCombatLockdown = function()
            return combat
        end
        _G.CreateFrame = function(frameType, name, parent, template)
            local frame = helper.newMockFrame(frameType, name, parent, template)
            local originalSetAttribute = frame.SetAttribute
            frame.SetAttribute = function(self, key, value)
                attributeWrites = attributeWrites + 1
                if failAttribute then
                    error("SetAttribute failure")
                end
                return originalSetAttribute(self, key, value)
            end
            if failClicks then
                frame.RegisterForClicks = function()
                    error("RegisterForClicks failure")
                end
            end
            createdFrames[#createdFrames + 1] = frame
            return frame
        end
        _G.SetOverrideBinding = function(...)
            calls.action[#calls.action + 1] = { ... }
        end
        _G.SetOverrideBindingSpell = function(...)
            calls.spell[#calls.spell + 1] = { ... }
        end
        _G.SetOverrideBindingItem = function(...)
            calls.item[#calls.item + 1] = { ... }
        end
        _G.SetOverrideBindingClick = function(...)
            calls.click[#calls.click + 1] = { ... }
        end

        helper.loadCogineLibs()
        assert(loadfile("lib/bind.lua"))()
    end)

    after_each(function()
        helper.restoreGlobals(snapshot)
    end)

    it("creates one owner frame and routes all four binding types with priority true.", function()
        assert.equals(1, #createdFrames)
        assert.equals("Frame", createdFrames[1].frameType)
        local owner = createdFrames[1]

        assert.is_true(CogineBind_SetActionBinding("E", "CLICK PlayerFrame:LeftButton"))
        assert.is_true(CogineBind_SetSpellBinding("Q", "SPELL 123 = MACRO"))
        assert.is_true(CogineBind_SetItemBinding("F1", "12345"))
        assert.is_true(CogineBind_SetMacroTextBinding("M", "/cast [@mouseover] Flash Heal"))

        assert.equals(1, #calls.action)
        assert.equals(owner, calls.action[1][1])
        assert.is_true(calls.action[1][2])
        assert.equals("E", calls.action[1][3])
        assert.equals("CLICK PlayerFrame:LeftButton", calls.action[1][4])

        assert.equals(1, #calls.spell)
        assert.equals(owner, calls.spell[1][1])
        assert.is_true(calls.spell[1][2])
        assert.equals("Q", calls.spell[1][3])
        assert.equals("SPELL 123 = MACRO", calls.spell[1][4])

        assert.equals(1, #calls.item)
        assert.equals(owner, calls.item[1][1])
        assert.is_true(calls.item[1][2])
        assert.equals("F1", calls.item[1][3])
        assert.equals("12345", calls.item[1][4])

        assert.equals(1, #calls.click)
        assert.equals(owner, calls.click[1][1])
        assert.is_true(calls.click[1][2])
        assert.equals("M", calls.click[1][3])
        assert.equals(2, #createdFrames) -- one owner frame plus one macro button
    end)

    it("converts numeric keys and values to strings.", function()
        assert.is_true(CogineBind_SetSpellBinding(1, 133))
        assert.equals("1", calls.spell[1][3])
        assert.equals("133", calls.spell[1][4])

        assert.is_true(CogineBind_SetMacroTextBinding(2, 42))
        assert.equals("2", calls.click[1][3])
        assert.equals("42", getButtons()[1].attributes.macrotext)
    end)

    it("rejects invalid keys and values without calling WoW APIs.", function()
        local cases = {
            { nil, "Fireball" },
            { true, "Fireball" },
            { false, "Fireball" },
            { {}, "Fireball" },
            { "", "Fireball" },
            { "   ", "Fireball" },
            { "\t\n", "Fireball" },
            { "E", nil },
            { "E", true },
            { "E", false },
            { "E", {} },
            { "E", "" },
        }

        local raiseCount = 0
        local originalRaise = Cogine_RaiseEvent
        _G.Cogine_RaiseEvent = function(...)
            raiseCount = raiseCount + 1
            return originalRaise(...)
        end

        local fns = {
            CogineBind_SetActionBinding,
            CogineBind_SetSpellBinding,
            CogineBind_SetItemBinding,
            CogineBind_SetMacroTextBinding,
        }
        local expectedErrors = 0

        for _, fn in ipairs(fns) do
            for _, pair in ipairs(cases) do
                local ok, result = pcall(fn, pair[1], pair[2])
                assert.is_true(ok)
                assert.is_false(result)
                expectedErrors = expectedErrors + 1
            end
        end

        _G.Cogine_RaiseEvent = originalRaise
        assert.equals(expectedErrors, raiseCount)
        assert.equals(0, totalBindingCalls())
        assert.equals(0, #getButtons())
        assert.is_string(Cogine_GetLastError())
    end)

    it("builds macro buttons with Forever click edges and caches by macro text.", function()
        assert.is_true(CogineBind_SetMacroTextBinding("E", "/cast Fireball"))
        assert.is_true(CogineBind_SetMacroTextBinding("Q", "/cast Fireball"))
        assert.is_true(CogineBind_SetMacroTextBinding("E", "/cast Frostbolt"))

        local buttons = getButtons()
        assert.equals(2, #buttons)

        local first = buttons[1]
        assert.matches("^CogineBind_MacroButton%d+$", first.name)
        assert.equals(_G.UIParent, first.parent)
        assert.equals("SecureActionButtonTemplate", first.template)
        assert.equals("macro", first.attributes.type)
        assert.equals("/cast Fireball", first.attributes.macrotext)
        assert.is_nil(first.attributes.useOnKeyDown)
        assert.same({ "AnyDown", "AnyUp" }, first.registeredClicks)

        assert.equals("/cast Frostbolt", buttons[2].attributes.macrotext)
        assert.not_equals(first.name, buttons[2].name)
        assert.equals(3, #calls.click)
        assert.equals(first.name, calls.click[1][4])
        assert.equals(first.name, calls.click[2][4])
        assert.equals(buttons[2].name, calls.click[3][4])
    end)

    it("blocks all bindings in combat lockdown and succeeds after combat ends.", function()
        combat = true
        local fns = {
            CogineBind_SetActionBinding,
            CogineBind_SetSpellBinding,
            CogineBind_SetItemBinding,
            CogineBind_SetMacroTextBinding,
        }
        for _, fn in ipairs(fns) do
            assert.is_false(fn("E", "/cast Test"))
            assert.is_string(Cogine_GetLastError())
            assert.is_truthy(string.find(Cogine_GetLastError(), "combat lockdown", 1, true))
        end

        assert.equals(0, totalBindingCalls())
        assert.equals(0, #getButtons())
        assert.equals(0, attributeWrites)
        assert.equals(1, #createdFrames)

        combat = false
        for _, fn in ipairs(fns) do
            assert.is_true(fn("E", "/cast Test"))
        end
        assert.equals(4, totalBindingCalls())
        assert.equals(1, #getButtons())
    end)

    it("captures WoW API errors and reports them through COGINE_ERROR.", function()
        _G.SetOverrideBinding = function() error("action failure") end
        _G.SetOverrideBindingSpell = function() error("api failure") end
        _G.SetOverrideBindingItem = function() error("item failure") end

        assert.is_false(CogineBind_SetActionBinding("E", "X"))
        assert.is_truthy(string.find(Cogine_GetLastError(), "action failure", 1, true))

        assert.is_false(CogineBind_SetSpellBinding("E", "Fireball"))
        assert.is_truthy(string.find(Cogine_GetLastError(), "api failure", 1, true))

        assert.is_false(CogineBind_SetItemBinding("E", "123"))
        assert.is_truthy(string.find(Cogine_GetLastError(), "item failure", 1, true))

        _G.SetOverrideBindingClick = function() error("click failure") end
        assert.is_false(CogineBind_SetMacroTextBinding("E", "/cast Test"))
        assert.is_truthy(string.find(Cogine_GetLastError(), "click failure", 1, true))
    end)

    it("does not cache failed button initialization and avoids button name collisions.", function()
        failAttribute = true
        assert.is_false(CogineBind_SetMacroTextBinding("E", "/cast Retried"))
        assert.is_truthy(string.find(Cogine_GetLastError(), "SetAttribute failure", 1, true))
        assert.equals(0, #calls.click)
        assert.equals(1, #getButtons()) -- failed frame exists in mock world, but not in cache

        failAttribute = false
        assert.is_true(CogineBind_SetMacroTextBinding("E", "/cast Retried"))
        assert.equals(2, #getButtons())
        assert.equals("CogineBind_MacroButton1", getButtons()[1].name)
        assert.equals("CogineBind_MacroButton2", getButtons()[2].name)
        assert.equals("CogineBind_MacroButton2", calls.click[1][4])

        failClicks = true
        assert.is_false(CogineBind_SetMacroTextBinding("E", "/cast ClickFail"))
        assert.is_truthy(string.find(Cogine_GetLastError(), "RegisterForClicks failure", 1, true))
    end)
end)
