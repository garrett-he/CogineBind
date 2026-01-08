local helper = dofile("spec/helper.lua")

describe("etc/commands.lua bind command", function()
    local watchedGlobals = {
        "CreateFrame", "UIParent", "InCombatLockdown", "SetOverrideBinding",
        "SetOverrideBindingSpell", "SetOverrideBindingItem", "SetOverrideBindingClick",
        "SlashCmdList", "SLASH_COGINE1", "GetAddOnMetadata", "print", "CogineConfig",
        "CogineBind_SetActionBinding", "CogineBind_SetSpellBinding",
        "CogineBind_SetItemBinding", "CogineBind_SetMacroTextBinding",
    }

    local targetNames = { "action", "spell", "item", "macrotext" }
    local apiByTarget = {
        action = "CogineBind_SetActionBinding",
        spell = "CogineBind_SetSpellBinding",
        item = "CogineBind_SetItemBinding",
        macrotext = "CogineBind_SetMacroTextBinding",
    }

    local snapshot
    local createdFrames
    local wowCalls
    local lines
    local stubCalls
    local realBindings

    local function restoreRealBindings()
        for target, globalName in pairs(apiByTarget) do
            _G[globalName] = realBindings[target]
        end
    end

    local function installStubs()
        for _, target in ipairs(targetNames) do
            local targetName = target
            _G[apiByTarget[targetName]] = function(key, value)
                local bucket = stubCalls[targetName]
                bucket[#bucket + 1] = { key = key, value = value }
                return true
            end
        end
    end

    local function totalStubCalls()
        local total = 0
        for _, target in ipairs(targetNames) do
            total = total + #stubCalls[target]
        end
        return total
    end

    local function totalWowCalls()
        local total = 0
        for _, list in pairs(wowCalls) do
            total = total + #list
        end
        return total
    end

    local function findTriggerFrame(eventName)
        for _, frame in ipairs(createdFrames) do
            if frame.events[eventName] then
                return frame
            end
        end
        return nil
    end

    before_each(function()
        snapshot = helper.saveGlobals(watchedGlobals)
        createdFrames = {}
        wowCalls = { action = {}, spell = {}, item = {}, click = {} }
        lines = {}
        stubCalls = { action = {}, spell = {}, item = {}, macrotext = {} }

        _G.print = function(text)
            lines[#lines + 1] = tostring(text)
        end
        _G.CogineConfig = {}
        _G.SlashCmdList = {}
        _G.SLASH_COGINE1 = nil
        _G.GetAddOnMetadata = function(_name, field)
            if field == "Version" then
                return "test-version"
            end
            return nil
        end
        _G.UIParent = { name = "UIParent" }
        _G.InCombatLockdown = function()
            return false
        end
        _G.CreateFrame = function(frameType, name, parent, template)
            local frame = helper.newMockFrame(frameType, name, parent, template)
            createdFrames[#createdFrames + 1] = frame
            return frame
        end
        _G.SetOverrideBinding = function(...)
            wowCalls.action[#wowCalls.action + 1] = { ... }
        end
        _G.SetOverrideBindingSpell = function(...)
            wowCalls.spell[#wowCalls.spell + 1] = { ... }
        end
        _G.SetOverrideBindingItem = function(...)
            wowCalls.item[#wowCalls.item + 1] = { ... }
        end
        _G.SetOverrideBindingClick = function(...)
            wowCalls.click[#wowCalls.click + 1] = { ... }
        end

        helper.loadCogineLibs({ commands = true })
        assert(loadfile("lib/bind.lua"))()
        assert(loadfile("etc/commands.lua"))()

        realBindings = {
            action = CogineBind_SetActionBinding,
            spell = CogineBind_SetSpellBinding,
            item = CogineBind_SetItemBinding,
            macrotext = CogineBind_SetMacroTextBinding,
        }
    end)

    after_each(function()
        restoreRealBindings()
        helper.restoreGlobals(snapshot)
    end)

    it("registers bind with non-empty help and lists it in /cogine help.", function()
        local all = Cogine_GetAllRegisteredCommands()
        assert.is_table(all.bind)
        assert.is_string(all.bind.help)
        assert.is_true(#all.bind.help > 0)
        assert.is_function(all.bind.handler)
        assert.is_nil(_G.SLASH_COGINE1)
        assert.is_nil(_G.SlashCmdList["COGINE"])
        assert.is_nil(_G.SLASH_COGINEBIND1)

        assert.is_true(Cogine_ExecuteString("help"))
        local output = table.concat(lines, "\n")
        assert.is_truthy(string.find(output, "bind: " .. all.bind.help, 1, true))
    end)

    it("dispatches each target individually and passes raw key values.", function()
        installStubs()
        local examples = {
            { "action", "SPELL 123" },
            { "spell", "Fireball" },
            { "item", "12345" },
            { "macrotext", "/cast Flash Heal" },
        }
        for _, pair in ipairs(examples) do
            assert.is_true(Cogine_ExecuteString("bind key=E " .. pair[1] .. '="' .. pair[2] .. '"'))
        end

        for _, target in ipairs(targetNames) do
            assert.equals(1, #stubCalls[target])
            assert.equals("E", stubCalls[target][1].key)
        end

        assert.is_true(Cogine_ExecuteString("bind key=1 spell=Fireball"))
        assert.is_number(stubCalls.spell[2].key)
        assert.equals(1, stubCalls.spell[2].key)
    end)

    it("honors action > spell > item > macrotext priority for all combinations.", function()
        installStubs()
        local cases = {
            { args = "action=A spell=S item=I macrotext=M", expected = "action", value = "A" },
            { args = "spell=S item=I macrotext=M", expected = "spell", value = "S" },
            { args = "item=I macrotext=M", expected = "item", value = "I" },
            { args = "action=A macrotext=M", expected = "action", value = "A" },
            { args = "spell=S macrotext=M", expected = "spell", value = "S" },
            { args = "action=A item=I", expected = "action", value = "A" },
            { args = "item=I spell=S", expected = "spell", value = "S" },
        }
        for index, case in ipairs(cases) do
            stubCalls = { action = {}, spell = {}, item = {}, macrotext = {} }
            assert.is_true(Cogine_ExecuteString("bind key=E " .. case.args))
            assert.equals(1, #stubCalls[case.expected], "case " .. index)
            assert.equals(case.value, stubCalls[case.expected][1].value)
            assert.equals(1, totalStubCalls(), "case " .. index)
        end
    end)

    it("does not fall through on false or invalid target values.", function()
        installStubs()
        assert.is_true(Cogine_ExecuteString("bind key=E action=false spell=Fireball"))
        assert.equals(1, #stubCalls.action)
        assert.is_false(stubCalls.action[1].value)
        assert.equals(0, #stubCalls.spell)

        restoreRealBindings()
        stubCalls = { action = {}, spell = {}, item = {}, macrotext = {} }
        assert.is_true(Cogine_ExecuteString("bind key=E action=false spell=Fireball"))
        assert.is_string(Cogine_GetLastError())
        assert.is_truthy(string.find(Cogine_GetLastError(), "Invalid binding value", 1, true))
        assert.equals(0, totalWowCalls())
    end)

    it("prints exact warnings without modifying last error or calling bindings.", function()
        installStubs()
        local originalWarn = Cogine_PrintWarning
        local warningCalls = {}
        _G.Cogine_PrintWarning = function(text, ...)
            local formatted = text
            if select("#", ...) > 0 then
                formatted = string.format(text, ...)
            end
            warningCalls[#warningCalls + 1] = formatted
        end

        local keyTypeMsg = "Argument 'key' must be a non-empty string or number."
        local cases = {
            { cmd = "bind spell=Fireball", expected = "Missing required argument 'key'." },
            { cmd = "bind key=false spell=Fireball", expected = keyTypeMsg },
            { cmd = 'bind key="" spell=Fireball', expected = keyTypeMsg },
            { cmd = 'bind key="  " spell=Fireball', expected = keyTypeMsg },
            { cmd = "bind key=nil spell=Fireball", expected = "Missing required argument 'key'." },
            { cmd = "bind key=E", expected = "Specify one of 'action', 'spell', 'item', or 'macrotext'." },
            { cmd = "bind key=nil", expected = "Missing required argument 'key'." },
        }

        for _, case in ipairs(cases) do
            local before = Cogine_GetLastError()
            warningCalls = {}
            assert.is_true(Cogine_ExecuteString(case.cmd))
            assert.same({ case.expected }, warningCalls)
            assert.equals(before, Cogine_GetLastError())
            assert.equals(0, totalStubCalls())
            assert.equals(0, totalWowCalls())
        end

        _G.Cogine_PrintWarning = originalWarn
        lines = {}
        assert.is_true(Cogine_ExecuteString("bind spell=Fireball"))
        assert.is_truthy(string.find(table.concat(lines, "\n"), "Missing required argument 'key'.", 1, true))
    end)

    it("supports quoting, bare equals, and numeric conversion through Cogine.", function()
        assert.is_true(Cogine_ExecuteString('bind key=1 spell="Fireball"'))
        assert.equals("1", wowCalls.spell[1][3])
        assert.equals("Fireball", wowCalls.spell[1][4])

        assert.is_true(Cogine_ExecuteString('bind key=Q macrotext="/cast [@mouseover] Flash Heal"'))
        assert.equals("Q", wowCalls.click[1][3])
        local clickedButton
        for _, frame in ipairs(createdFrames) do
            if frame.name == wowCalls.click[1][4] then
                clickedButton = frame
            end
        end
        assert.is_not_nil(clickedButton)
        assert.equals("/cast [@mouseover] Flash Heal", clickedButton.attributes.macrotext)

        assert.is_true(Cogine_ExecuteString("bind key=F action='CLICK PlayerFrame:LeftButton'"))
        assert.equals("CLICK PlayerFrame:LeftButton", wowCalls.action[1][4])

        assert.is_true(Cogine_ExecuteString("bind key=G action=FOO=BAR"))
        assert.equals("FOO=BAR", wowCalls.action[2][4])
    end)

    it("rejects malformed argument strings before invoking the handler.", function()
        local malformed = {
            'bind key=E macrotext="unclosed',
            "bind key spell=Fireball",
            "bind key= spell=Fireball",
            'bind key="E"x spell=Fireball',
        }
        for _, input in ipairs(malformed) do
            assert.is_false(Cogine_ExecuteString(input))
        end
        assert.equals(0, totalWowCalls())
        assert.is_string(Cogine_GetLastError())
    end)

    it("evaluates if= conditions and veto returns false without COGINE_ERROR.", function()
        assert.is_false(Cogine_ExecuteString("bind key=E spell=Fireball if=false"))
        assert.is_false(Cogine_ExecuteString("bind key=E spell=Fireball if='1 ~= 1'"))
        assert.equals(0, totalWowCalls())
        assert.is_nil(Cogine_GetLastError())

        assert.is_true(Cogine_ExecuteString("bind key=E spell=Fireball if=true"))
        assert.is_true(Cogine_ExecuteString("bind key=E spell=Fireball if='1 == 1'"))
        assert.equals(2, #wowCalls.spell)
    end)

    it("queues on= commands and evaluates conditions when the event fires.", function()
        assert.is_true(Cogine_ExecuteString("bind key=E spell=Fireball on=MOCK_EVENT"))
        assert.equals(0, totalWowCalls())

        local trigger = findTriggerFrame("MOCK_EVENT")
        assert.is_not_nil(trigger)
        assert.is_function(trigger.scripts["OnEvent"])
        trigger.scripts["OnEvent"](trigger, "MOCK_EVENT")
        assert.equals(1, #wowCalls.spell)

        assert.is_true(Cogine_ExecuteString("bind key=Q spell=Frostbolt on=MOCK_EVENT2 if=false"))
        local trigger2 = findTriggerFrame("MOCK_EVENT2")
        assert.is_not_nil(trigger2)
        trigger2.scripts["OnEvent"](trigger2, "MOCK_EVENT2")
        assert.equals(1, #wowCalls.spell) -- vetoed at event time, queued with return true
    end)
end)
