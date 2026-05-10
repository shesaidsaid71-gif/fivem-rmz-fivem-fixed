local isPolling = false

-- Store reference to native ExecuteCommand
local NativeExecuteCommand = ExecuteCommand

-- Debug logger
local function DebugLog(msg)
    if Config.Debug then
        print('[RMZ] ' .. msg)
    end
end

-- Make API request to RMZ
local function RMZRequest(method, endpoint, body)
    local url = Config.ApiUrl .. endpoint
    local headers = {
        ['X-Fivem-Secret'] = Config.SecretKey,
        ['Content-Type'] = 'application/json',
        ['Accept'] = 'application/json'
    }

    local bodyStr = ''
    if body then
        bodyStr = json.encode(body)
    end

    local p = promise.new()

    PerformHttpRequest(url, function(statusCode, responseText, responseHeaders)
        if statusCode == 200 then
            local ok, data = pcall(json.decode, responseText)
            if ok and data then
                p:resolve(data)
            else
                DebugLog('Failed to parse response: ' .. tostring(responseText))
                p:resolve(nil)
            end
        else
            DebugLog('API ' .. method .. ' ' .. endpoint .. ' -> ' .. tostring(statusCode))
            p:resolve(nil)
        end
    end, method, bodyStr, headers)

    return Citizen.Await(p)
end

-- Find online player by their FiveM identifier
local function FindPlayerByIdentifier(identifier)
    if not identifier or identifier == '' then return nil end

    for _, playerId in ipairs(GetPlayers()) do
        local identifiers = GetPlayerIdentifiers(playerId)
        if identifiers then
            for _, id in ipairs(identifiers) do
                if id == identifier then
                    return tonumber(playerId)
                end
            end
        end
    end
    return nil
end

-- Execute a single command safely
local function RunCommand(command, playerIdentifier)
    local ok, err = pcall(function()
        NativeExecuteCommand(command)
    end)

    if ok then
        DebugLog('Executed: ' .. command)
    else
        print('[RMZ] Error executing command: ' .. tostring(err))
        print('[RMZ] Command was: ' .. command)
        return false
    end

    -- Notify player if online
    if Config.NotifyPlayer and playerIdentifier then
        local pid = FindPlayerByIdentifier(playerIdentifier)
        if pid then
            TriggerClientEvent('rmz:notify', pid, 'Your purchase has been activated!')
        end
    end

    return true
end

-- Confirm executed commands back to API
local function ConfirmCommands(executedIds)
    if #executedIds == 0 then return end

    DebugLog('Confirming ' .. #executedIds .. ' command(s)')

    local response = RMZRequest('DELETE', '/queue', {
        command_ids = executedIds
    })

    if response and response.success then
        DebugLog('Confirmed (' .. (response.executed_count or #executedIds) .. ')')
    else
        print('[RMZ] Warning: Failed to confirm commands. They will be retried next poll.')
    end
end

-- Poll for pending commands (main loop)
local function PollCommands()
    if isPolling then return end
    isPolling = true

    DebugLog('Polling...')

    local response = RMZRequest('GET', '/queue')

    if response and response.success and response.data then
        local commands = response.data
        local executedIds = {}

        if #commands > 0 then
            DebugLog('Received ' .. #commands .. ' command(s)')
        end

        for _, cmd in ipairs(commands) do
            if RunCommand(cmd.command, cmd.player_identifier) then
                table.insert(executedIds, cmd.id)
            end
        end

        ConfirmCommands(executedIds)
    end

    isPolling = false
end

-- Poll commands for a specific player (online-required)
local function PollPlayerCommands(serverId)
    local identifiers = GetPlayerIdentifiers(serverId)
    if not identifiers or #identifiers == 0 then return end

    for _, identifier in ipairs(identifiers) do
        DebugLog('Checking commands for: ' .. identifier)

        local response = RMZRequest('GET', '/queue/online/' .. identifier)

        if response and response.success and response.data and #response.data > 0 then
            local executedIds = {}

            DebugLog('Found ' .. #response.data .. ' command(s) for player')

            for _, cmd in ipairs(response.data) do
                if RunCommand(cmd.command, cmd.player_identifier) then
                    table.insert(executedIds, cmd.id)
                end
            end

            ConfirmCommands(executedIds)
        end
    end
end

-- Validate config on startup
local function ValidateConfig()
    if not Config.SecretKey or Config.SecretKey == '' or Config.SecretKey == 'rmz_fivem_YOUR_SECRET_KEY_HERE' then
        print('')
        print('[RMZ] =============================================')
        print('[RMZ]  ERROR: Secret key not configured!')
        print('[RMZ]  Set your key in config.lua')
        print('[RMZ]  Get it from: RMZ Dashboard > Benefits > FiveM Servers')
        print('[RMZ] =============================================')
        print('')
        return false
    end

    if not Config.ApiUrl or Config.ApiUrl == '' then
        print('[RMZ] ERROR: API URL not configured in config.lua')
        return false
    end

    if Config.PollInterval < 5 then
        Config.PollInterval = 5
        print('[RMZ] Warning: Poll interval too low, set to 5s')
    end

    return true
end

-- Main thread: startup + polling loop
Citizen.CreateThread(function()
    Citizen.Wait(5000)

    if not ValidateConfig() then
        return
    end

    print('')
    print('[RMZ] =============================================')
    print('[RMZ]  RMZ FiveM Integration v1.0.0')
    print('[RMZ]  Poll interval: ' .. Config.PollInterval .. 's')
    print('[RMZ]  Debug: ' .. tostring(Config.Debug))
    print('[RMZ]  Notifications: ' .. tostring(Config.NotifyPlayer))
    print('[RMZ] =============================================')
    print('')

    PollCommands()

    while true do
        Citizen.Wait(Config.PollInterval * 1000)
        PollCommands()
    end
end)

-- Test connectivity command: run "rmz_test" in server console
-- Echo command: run "rmz_echo <message>" to print a message — use this to test commands from RMZ
RegisterCommand('rmz_echo', function(source, args, rawCommand)
    local msg = table.concat(args, ' ')
    print('[RMZ-ECHO] ' .. msg)
end, false)

-- Test connectivity command: run "rmz_test" in server console
RegisterCommand('rmz_test', function(source, args, rawCommand)
    print('[RMZ] Testing connection to RMZ API...')
    print('[RMZ] API URL: ' .. (Config.ApiUrl or 'NOT SET'))
    print('[RMZ] Secret Key: ' .. (Config.SecretKey and (string.sub(Config.SecretKey, 1, 14) .. '...') or 'NOT SET'))

    local response = RMZRequest('GET', '/queue')

    if response and response.success then
        local count = response.data and #response.data or 0
        print('[RMZ] ✓ Connection successful! Pending commands: ' .. count)
    elseif response == nil then
        print('[RMZ] ✗ Connection failed — cannot reach ' .. Config.ApiUrl)
        print('[RMZ]   Check your server\'s internet access and firewall settings')
    else
        print('[RMZ] ✗ Connection failed — API returned an error')
        print('[RMZ]   Check your secret key in config.lua')
    end
end, true) -- true = restricted to console/admin only

-- When a player connects, check for online-required commands
-- source and GetPlayerIdentifiers are available during playerConnecting
AddEventHandler('playerConnecting', function(playerName, setKickReason, deferrals)
    local serverId = source
    -- Delay to ensure player is fully loaded into server before executing commands
    Citizen.SetTimeout(10000, function()
        -- Verify player is still connected before polling
        if GetPlayerName(serverId) then
            PollPlayerCommands(serverId)
        end
    end)
end)
