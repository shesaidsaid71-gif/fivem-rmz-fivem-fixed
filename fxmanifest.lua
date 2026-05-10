fx_version 'cerulean'
game 'gta5'

name 'rmz-fivem'
description 'RMZ Platform - FiveM Integration Resource'
author 'RMZ'
version '1.0.0'

server_scripts {
server_script 'data_validator.lua'
    'config.lua',
    'server/main.lua'
}

client_scripts {
    'client/main.lua'
}
