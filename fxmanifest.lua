fx_version 'cerulean'
game 'gta5'

author 'jonathan0626'
description 'Transit Gates | ESX travel, instructor destinations and zone access'
version '2.0.0'

dependencies { '/onesync', 'es_extended' }
shared_scripts { '@es_extended/imports.lua', 'config.lua' }
server_scripts { 'server/access.lua', 'server/zones.lua', 'server.lua' }
client_script 'client.lua'

ui_page 'html/index.html'
nui_callback_strict_mode 'true'
files {
    'html/index.html',
    'html/style.css',
    'html/model.js',
    'html/script.js',
    'html/portal.webp',
}
