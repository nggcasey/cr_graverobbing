fx_version 'cerulean'
game 'gta5'
lua54 'yes'
use_experimental_fxv2_oal 'yes'

name 'cr_graverobbing'
description 'Immersive grave robbing for Qbox, with things that do not want to be robbed'
version '1.19.0'

ox_lib 'locale'

shared_scripts {
    '@ox_lib/init.lua',
}

client_scripts {
    '@qbx_core/modules/playerdata.lua',
    'client/main.lua',
}

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server/main.lua',
}

ui_page 'web/index.html'
nui_callback_strict_mode 'true'

files {
    'config/client.lua',
    'config/showcase.lua',
    'data/*.lua',
    'client/*.lua',
    'client/showcase/*.lua',
    'locales/*.json',
    'web/index.html',
    'web/style.css',
    'web/app.js',
    'web/showcase.css',
    'web/showcase.js',
    'web/sounds/*.ogg',
    'web/card/*',
    'web/brochure/*',
    'web/soil/*.png',
}

dependencies {
    '/server:7290',
    '/onesync',
    'ox_lib',
    'ox_inventory',
    'ox_target',
    'oxmysql',
    'qbx_core',
}
