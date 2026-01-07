describe("CogineBind.toc", function()
    local contents
    local luaFiles = {}

    local function readFile(path)
        local file = io.open(path, "r")
        if not file then
            return nil
        end
        local data = file:read("*a")
        file:close()
        return data
    end

    contents = assert(readFile("CogineBind.toc"), "CogineBind.toc missing")

    for line in contents:gmatch("[^\r\n]+") do
        local trimmed = line:match("^%s*(.-)%s*$")
        if trimmed ~= "" and trimmed:sub(1, 1) ~= "#" and trimmed:match("%.lua$") then
            luaFiles[#luaFiles + 1] = trimmed
        end
    end

    it("should load lib/bind.lua before etc/commands.lua.", function()
        local bindPos, commandsPos
        for index, path in ipairs(luaFiles) do
            if path == "lib\\bind.lua" then
                bindPos = index
            elseif path == "etc\\commands.lua" then
                commandsPos = index
            end
        end

        assert.is_not_nil(bindPos, "lib\\bind.lua missing from CogineBind.toc")
        assert.is_not_nil(commandsPos, "etc\\commands.lua missing from CogineBind.toc")
        assert.is_true(bindPos < commandsPos, "lib\\bind.lua must load before etc\\commands.lua")
    end)

    it("should only list .lua files that exist on disk.", function()
        assert.is_true(#luaFiles >= 2)
        for _, relative in ipairs(luaFiles) do
            local diskPath = relative:gsub("\\", "/")
            local file = io.open(diskPath, "r")
            assert.is_not_nil(file, diskPath .. " does not exist")
            if file then
                file:close()
            end
        end
    end)

    it("should declare Cogine dependency, no SavedVariables, and five interfaces without typed lines.", function()
        local hasDependency = false
        local interfaceLine
        for line in contents:gmatch("[^\r\n]+") do
            if line:match("^##%s*Dependencies:%s*Cogine%s*$") then
                hasDependency = true
            end
            assert.is_nil(line:match("^##%s*SavedVariables"), "SavedVariables must not be declared: " .. line)
            assert.is_nil(line:match("^##%s*Interface%-"), "Typed Interface lines must not be used: " .. line)
            if line:match("^##%s*Interface:") then
                interfaceLine = line
            end
        end

        assert.is_true(hasDependency, "## Dependencies: Cogine missing")
        assert.is_not_nil(interfaceLine, "## Interface missing")

        local count = 0
        for _ in interfaceLine:gmatch("%d+") do
            count = count + 1
        end
        assert.equals(5, count, "Interface line must contain exactly five numeric IDs")
    end)

    it("should define CogineBind globals before the TOC files that use them.", function()
        local positions = {}
        local defines = {}

        for index, tocLine in ipairs(luaFiles) do
            positions[tocLine] = index
            defines[tocLine] = {}

            local source = assert(readFile(tocLine:gsub("\\", "/")))
            for codeLine in source:gmatch("[^\r\n]+") do
                local name = codeLine:match("^%s*(_?CogineBind_%w+)%s*=")
                    or codeLine:match("^%s*function%s+(_?CogineBind_%w+)")
                if name then
                    defines[tocLine][name] = true
                end
            end
        end

        for _, path in ipairs(luaFiles) do
            local source = assert(readFile(path:gsub("\\", "/")))
            for codeLine in source:gmatch("[^\r\n]+") do
                if not codeLine:match("^%s*%-%-") then
                    for name in codeLine:gmatch("_?CogineBind_%w+") do
                        if not defines[path][name] then
                            for other, set in pairs(defines) do
                                if set[name] then
                                    assert.is_true(
                                        positions[other] < positions[path],
                                        name .. " is used in " .. path .. " before being defined in " .. other
                                    )
                                end
                            end
                        end
                    end
                end
            end
        end
    end)
end)
