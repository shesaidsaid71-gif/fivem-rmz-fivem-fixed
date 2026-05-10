-- Client-side notification handler
RegisterNetEvent('rmz:notify')
AddEventHandler('rmz:notify', function(message)
    SetNotificationTextEntry('STRING')
    AddTextComponentString(message)
    DrawNotification(false, true)
end)
