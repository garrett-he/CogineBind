local helper = dofile("spec/helper.lua")

describe("Cogine and CogineBind integration", function()
    local watchedGlobals = {
        "CreateFrame", "UIParent", "InCombatLockdown", "SetOverrideBinding",
        "SetOverrideBindingSpell", "SetOverrideBindingItem", "SetOverrideBindingClick",
        "SlashCmdList", "SLASH_COGINE1", "GetAddOnMetadata", "print", "CogineConfig",
        "CogineBind_SetActionBinding", "CogineBind_SetSpellBinding",
        "CogineBind_SetItemBinding", "CogineBind_SetMacroTextBinding",
    }

    local snapshot
    local world

    local function wipeFrameworkGlobals()
        local doomed = {}
        for key, _ in pairs(_G) do
            if type(key) == "string"
                and (key:match("^Cogine_") or key:match("^_Cogine")
                    or key:match("^CogineBind_") or key:match("^SLASH_COGINE")) then
                doomed[#doomed + 1] = key
            end
        end
        for _, key in ipairs(doomed) do
            _G[key] = nil
        end
    end

    local function startWorld()
        wipeFrameworkGlobals()
        local w = {
            frames = {},
            lines = {},
            combat = false,
            bindings = { action = {}, spell = {}, item = {}, click = {} },
        }

        _G.print = function(text)
            w.lines[#w.lines + 1] = tostring(text)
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
            return w.combat
        end
        _G.CreateFrame = function(frameType, name, parent, template)
            local frame = helper.newMockFrame(frameType, name, parent, template)
            w.frames[#w.frames + 1] = frame
            return frame
        end
        _G.SetOverrideBinding = function(...)
            w.bindings.action[#w.bindings.action + 1] = { ... }
        end
        _G.SetOverrideBindingSpell = function(...)
            w.bindings.spell[#w.bindings.spell + 1] = { ... }
        end
        _G.SetOverrideBindingItem = function(...)
            w.bindings.item[#w.bindings.item + 1] = { ... }
        end
        _G.SetOverrideBindingClick = function(...)
            w.bindings.click[#w.bindings.click + 1] = { ... }
        end

        helper.loadAddonFromToc(helper.cogineRoot() .. "/Cogine.toc")
        helper.loadAddonFromToc("CogineBind.toc")
        return w
    end

    local function findFrameListening(w, eventName)
        for _, frame in ipairs(w.frames) do
            if frame.events[eventName] then
                return frame
            end
        end
        return nil
    end

    local function getButtons(w)
        local buttons = {}
        for _, frame in ipairs(w.frames) do
            if frame.frameType == "Button" then
                buttons[#buttons + 1] = frame
            end
        end
        return buttons
    end

    before_each(function()
        snapshot = helper.saveGlobals(watchedGlobals)
        world = startWorld()
    end)

    after_each(function()
        wipeFrameworkGlobals()
        helper.restoreGlobals(snapshot)
    end)

    it("loads full TOCs with only the /cogine slash entry point.", function()
        assert.equals("/cogine", _G.SLASH_COGINE1)
        assert.is_function(_G.SlashCmdList["COGINE"])
        assert.is_nil(_G.SLASH_COGINEBIND1)
        assert.is_nil(_G.SlashCmdList["COGINEBIND"])

        local slashCount = 0
        for key in pairs(_G.SlashCmdList) do
            slashCount = slashCount + 1
            assert.equals("COGINE", key)
        end
        assert.equals(1, slashCount)

        _G.SlashCmdList["COGINE"]("bind key=E spell=Fireball")
        assert.equals(1, #world.bindings.spell)
        assert.equals("E", world.bindings.spell[1][3])
        assert.equals("Fireball", world.bindings.spell[1][4])
    end)

    it("binds all four target types and shows bind in help for empty input.", function()
        _G.SlashCmdList["COGINE"]('bind key=E action="CLICK PlayerFrame:LeftButton"')
        _G.SlashCmdList["COGINE"]("bind key=Q spell=Frostbolt")
        _G.SlashCmdList["COGINE"]("bind key=F1 item=12345")
        _G.SlashCmdList["COGINE"]('bind key=M macrotext="/cast Flash Heal"')

        assert.equals("CLICK PlayerFrame:LeftButton", world.bindings.action[1][4])
        assert.equals("Frostbolt", world.bindings.spell[1][4])
        assert.equals("12345", world.bindings.item[1][4])
        assert.equals(1, #world.bindings.click)

        local buttons = getButtons(world)
        assert.equals(1, #buttons)
        assert.same({ "AnyDown", "AnyUp" }, buttons[1].registeredClicks)
        assert.equals("/cast Flash Heal", buttons[1].attributes.macrotext)

        world.lines = {}
        _G.SlashCmdList["COGINE"]("")
        local emptyHelp = table.concat(world.lines, "\n")
        assert.is_truthy(string.find(emptyHelp, "bind: ", 1, true))
        assert.is_truthy(string.find(emptyHelp, "Cogine version: test-version", 1, true))

        world.lines = {}
        _G.SlashCmdList["COGINE"]("help")
        assert.is_truthy(string.find(table.concat(world.lines, "\n"), "bind: ", 1, true))
    end)

    it("binds macros on queued events and reuses the cached macro button.", function()
        assert.is_true(Cogine_ExecuteString('bind key=E macrotext="/cast Fireball" on=MOCK_BIND_EVENT'))
        assert.equals(0, #world.bindings.click)

        local trigger = findFrameListening(world, "MOCK_BIND_EVENT")
        assert.is_not_nil(trigger)
        trigger.scripts["OnEvent"](trigger, "MOCK_BIND_EVENT")
        trigger.scripts["OnEvent"](trigger, "MOCK_BIND_EVENT")

        assert.equals(2, #world.bindings.click)
        local buttons = getButtons(world)
        assert.equals(1, #buttons)
        assert.same({ "AnyDown", "AnyUp" }, buttons[1].registeredClicks)
        assert.equals(buttons[1].name, world.bindings.click[1][4])
        assert.equals(buttons[1].name, world.bindings.click[2][4])
    end)

    it("rejects combat lockdown bindings with COGINE_ERROR and recovers after combat.", function()
        local errorEvents = 0
        local originalRaise = Cogine_RaiseEvent
        _G.Cogine_RaiseEvent = function(eventName, ...)
            if eventName == "COGINE_ERROR" then
                errorEvents = errorEvents + 1
            end
            return originalRaise(eventName, ...)
        end

        assert.is_true(Cogine_ExecuteString('bind key=Q spell=Frostbolt on=PLAYER_REGEN_ENABLED'))
        world.combat = true

        assert.is_true(Cogine_ExecuteString('bind key=E spell=Fireball'))
        assert.is_true(Cogine_ExecuteString('bind key=M macrotext="/cast Heal"'))
        _G.Cogine_RaiseEvent = originalRaise

        assert.equals(2, errorEvents)
        assert.equals(0, #world.bindings.spell)
        assert.equals(0, #world.bindings.click)
        assert.equals(0, #getButtons(world))

        local regenTrigger = findFrameListening(world, "PLAYER_REGEN_ENABLED")
        assert.is_not_nil(regenTrigger)
        world.combat = false
        regenTrigger.scripts["OnEvent"](regenTrigger, "PLAYER_REGEN_ENABLED")
        assert.equals(1, #world.bindings.spell)
        assert.equals("Frostbolt", world.bindings.spell[1][4])

        _G.SlashCmdList["COGINE"]("bind key=E spell=Fireball")
        assert.equals(2, #world.bindings.spell)
    end)

    it("clears bindings, queued triggers, and registries after a simulated /reload.", function()
        local oldWorld = world
        assert.is_true(Cogine_ExecuteString("bind key=E spell=Fireball on=MOCK_RELOAD_EVENT"))
        assert.is_not_nil(findFrameListening(oldWorld, "MOCK_RELOAD_EVENT"))

        -- Simulate /reload with a brand-new global environment and fresh TOC loads.
        local newWorld = startWorld()
        world = newWorld

        assert.is_nil(findFrameListening(newWorld, "MOCK_RELOAD_EVENT"))
        for _, frame in ipairs(newWorld.frames) do
            if frame.scripts["OnEvent"] then
                frame.scripts["OnEvent"](frame, "MOCK_RELOAD_EVENT")
            end
        end
        assert.equals(0, #newWorld.bindings.spell)
        assert.equals(0, #newWorld.bindings.click)
        assert.equals(0, #getButtons(newWorld))
        assert.equals(0, #oldWorld.bindings.spell)

        _G.SlashCmdList["COGINE"]("bind key=E spell=IceLance")
        assert.equals(1, #newWorld.bindings.spell)
        assert.equals("IceLance", newWorld.bindings.spell[1][4])

        assert.is_true(Cogine_ExecuteString("bind key=R spell=ConeOfCold on=MOCK_FRESH_EVENT"))
        local freshTrigger = findFrameListening(newWorld, "MOCK_FRESH_EVENT")
        assert.is_not_nil(freshTrigger)
        freshTrigger.scripts["OnEvent"](freshTrigger, "MOCK_FRESH_EVENT")
        assert.equals(2, #newWorld.bindings.spell)
    end)
end)
