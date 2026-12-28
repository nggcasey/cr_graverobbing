# Grave robbing for Qbox

Dig up graves at night, break the coffin open and decide how greedy to be. The dead object to all of it. Most of what they do is only in the robber's head, but anyone nearby can see the open grave, the body and a few of the visitors.

> **Built with Claude.** This script was made with [Claude](https://claude.com/claude-code), Anthropic's AI. It comes as it is, without any warranty, so try it on a test server first.
>
> **Free for anyone.** Use it, change it, share it and build on it to your heart's content. See [Licence](#licence).
>
> **Something broken, or got an idea?** Please [open an issue](https://github.com/nggcasey/cr_graverobbing/issues). Bug reports, suggestions and questions are all welcome.

## Requirements

| Resource | Used for |
|---|---|
| [qbx_core](https://github.com/Qbox-project/qbx_core) | Players, jobs, notifications |
| [ox_lib](https://github.com/overextended/ox_lib) | Callbacks, zones, text |
| [ox_inventory](https://github.com/overextended/ox_inventory) | Tools, loot and pills |
| [ox_target](https://github.com/overextended/ox_target) | Choosing a grave |
| [oxmysql](https://github.com/overextended/oxmysql) | Saving settings and hallucinations |

OneSync must be on, and the server artifact must be 7290 or newer.

Optional:

- A police dispatch script: ps-dispatch, cd_dispatch, qs-dispatch, rcore_dispatch, core_dispatch, tk_dispatch, lb-tablet, or [your own](#police-dispatch). There is a built-in alert too.
- Renewed-Weathersync, so the server can enforce the night-only rule.
- npwd, for texts from the dead. They show on screen otherwise.
- lb-phone, 17mov Phone, NPWD or [your own phone](#selfies-in-the-phone-gallery), to keep the selfies players take with a body.

## Install

1. Put the folder in your resources and keep the name `cr_graverobbing`. The shovel, pills, crucifix, card and brochure point to it by name.
2. Add the items: paste everything in `install/items.lua` inside the table in `ox_inventory/data/items.lua`.
3. Add the icons: copy every file in `install/images/` to `ox_inventory/web/images/`.
4. In `server.cfg`, add this after the resources listed above:
   ```
   ensure cr_graverobbing
   ```
5. Restart the whole server. ox_inventory only reads new items when it starts.
6. Give players a way to get the shovel and the pills. Nothing sells them until you do.
7. In game, stand at the chapel door, facing it, and use `/gravechapel`. This sets where the Vinewood Zombie's sidequest ends. Until then it ends on open ground near the chapel.
8. Open `/graveadmin`, go to Police and choose your dispatch system. Until you do, officers get the built-in alert.

There is no SQL file to run. The tables `graverobbing_store` and `graverobbing_minds` are created on first start.

### Items

| Item | What it is for | Where players get it |
|---|---|---|
| `shovel` | Needed to dig, and wears out | You choose, for example a hardware shop |
| `antipsychotics` | Stops hallucinations | You choose, for example the EMS armoury |
| `cemetery_brochure` | Visitor guide to read and pass on | Admins hand it out from `/graveadmin` |
| `chris_edwards_card` | Keepsake; use it to look at it and turn it over | Returning the wallet |
| `silver_crucifix` | Held up, it drives zombies back and destroys them. Wears out a little with each one | Graves |
| `bone_fragment`, `antique_coin`, `gold_tooth`, `old_locket`, `pocket_watch`, `mourning_ring`, `human_skull`, `cursed_idol` | Loot | Graves |

`money` is also in the default loot and comes with ox_inventory. Loot that ox_inventory does not know is skipped, and the server console lists what is missing at startup.

To sell an item in an ox_inventory shop, add a line such as `{ name = 'antipsychotics', price = 50 }` to that shop's `inventory` in `ox_inventory/data/shops.lua`.

### Upgrading from an older version

[CHANGELOG.md](CHANGELOG.md) lists what changed. From 1.17 or older, choose your dispatch system once under Police in `/graveadmin`, because it is no longer detected automatically.

1. Compare `install/items.lua` with your `ox_inventory/data/items.lua` and copy over what is new or different: `silver_crucifix` changed in 1.3.0, `chris_edwards_card` was added in 1.7.0 and `cemetery_brochure` in 1.15.0.
2. Copy any new icons from `install/images/` to `ox_inventory/web/images/`.
3. Restart the whole server. If no items changed, `refresh` and then `ensure cr_graverobbing` is enough.

### Upgrading from `graverobbing`

Remove the old folder, change `ensure graverobbing` to `ensure cr_graverobbing`, and replace the `graverobbing.` exports on the shovel and pills in `ox_inventory/data/items.lua`. Settings, loot, cemeteries and hallucinations are kept, because the table names have not changed.

## Playing

- At night in a cemetery, use ox_target on a headstone, or use the shovel from your inventory while facing one.
- **Digging:** press E when the marker is in the green. Missing hits rock, which makes noise and can drop soil back into the hole. Difficulty sets how many good hits each scoop needs.
- **Opening:** press E four times to smash the lid.
- **The body:** press G at the open coffin to lift it out, then G again to check underneath. Use ox_target on the body to frisk it or take a selfie with it. Every one of these is a gamble: it either pays or punishes, and frisking pays best. The selfie has six poses, including lying down next to the body. It either causes trouble or earns a text from the dead, with money sent to the robber's bank, and sometimes something jumps out as well. The text goes through npwd when it is running, and shows on screen otherwise.
- **Searching:** hold E. After each search you can walk away or go deeper. Going deeper means better loot, more dread and more chance of a witness.
- If something attacks, you are free to fight or run. Come back to the grave afterwards and carry on.
- **Zombies** run from a silver crucifix. Use it from the inventory and face them until they fall apart. It can be held up at any time, and players nearby see it, but it only glows and works when there are zombies. X, or using it again, lowers it. Players are only given hints about this, and the hints stop once they have done it.
- **Ghosts** cannot be shot. Hold a flashlight beam on them, or outrun them.

### The Vinewood Zombie

Now and then what climbs out is only the Vinewood Zombie, who offers to listen to the robber's problems for $20 in cash. He speaks in his own recorded lines from the game.

- **Paying** starts the sidequest below.
- **Refusing** gets the robber insulted, and a hint that they missed out.
- **Without $20 in cash** they can apologise instead, which he takes kindly, or still refuse.
- **He can't be hurt.** If the robber attacks him, walks off or ignores him, he runs away. Anyone else who attacks him gets a jump scare and ten seconds of convulsions on the floor.

### The wallet

1. Paying brings a vision of the memorial bench on the hill above the cemetery, and a marker. The vision lasts 15 seconds, and X ends it early.
2. A wallet lies under the bench. Click it to open it and to take out what is inside. It holds no money, only who Chris Edwards was. Only the player who paid can see it or take it.
3. Knocking at the chapel returns it. The reverend comes out, speaks in recorded lines from the game, and then gives a cash reward and a Chris Edwards card. Walking off while he talks ends it, but the player keeps the wallet and can knock again.
4. Once he is back inside, light comes down on the player and cures everything: health, wounds, bleeding, hunger, thirst, stress, drug effects, hauntings and hallucinations.

Using the card shows a picture, and turning it over tells his story. To use a photo, save one you have the right to use as `web/card/chris.jpg` (or `.png`). Without one the card shows a drawing of his bench.

Chris Edwards was a real Rockstar Leeds artist and the bench is his real memorial, so keep the text about him in `locales/` true and kind, in every language.

### The brochure

A visitor guide to Hill Valley Cemetery to give to players. It hints at loot and surprises without spoiling them, and says what the cemetery thinks of grave robbers. Players read it with `/brochure`, or by using the item. On the Brochure page of the admin panel you can hand it out, switch the command off for players, and copy the text for Discord. `install/brochure/` has it as pictures, in English.

### Who sees what

| Everyone nearby | Only the robber |
|---|---|
| The grave, coffin, body, tools and lantern, within 100 m | Zombies, ghosts, jump scares and whispers |
| The Vinewood Zombie and the reverend, with their voices, within 60 m | Hallucinations and whatever follows them home |
| The light of the blessing, and a crucifix being held up | The vision, the wallet and the markers |

## Admin

`/gravechapel` sets the chapel door, as described under Install.

### Admin panel: `/graveadmin`

Members of `group.admin` can use both commands. Changes apply straight away and are stored in the database.

| Page | What you can change |
|---|---|
| Overview | Who is robbing right now, cooldowns |
| Guide | Nothing: it checks the setup and explains everything, secrets included, with your own settings filled in |
| Brochure | Read it, hand it out, copy it for Discord, and `/brochure` for players |
| General | Tools, night hours, digging and searching times, cooldowns, hourly limit, shovel wear, the odds and payouts for disturbing the body, the reverend's reward |
| Difficulty | Skill test: timing window, marker speed, hits per scoop and miss penalty, with Easy to Brutal presets |
| Loot | Items, amounts, weights with live odds, tiers, greed bonus |
| Police | Minimum police, chance per step, delay, location blur, dispatch system |
| Scares | Chance and weight of each scare, zombie and ghost strength, crucifix wear, whether they can kill, and buttons to try each one on yourself. Players nearby also see the Vinewood Zombie when you try him |
| Hallucinations | How quickly players fall ill, how often episodes come, pill strength, and check or cure one player |
| Cemeteries | Add, resize, open or close cemeteries, and mark or place graves |
| Immersion | Volume, buzzing flies, voice lines, subtitles, saving selfies to the phone, music, epitaphs, the painted hole, cinematic camera, lightning |
| Showcase | Nothing in the game: it films two videos of this script, as described below |

**Custom maps:** stand in the cemetery, add it on the Cemeteries page, then choose *Place and mark graves*. You can mark headstones that already exist or place new ones. *Saved graves only* limits a cemetery to the graves you marked.

### Police dispatch

Choose who tells the police on the Police page of `/graveadmin`, then use *Send a test call* there while you are on duty. If the system you chose is not running or throws an error, officers get the built-in alert and the server console says why.

| Dispatch system | Written against |
|---|---|
| ps-dispatch | Its [source code](https://github.com/Project-Sloth/ps-dispatch), 3.0.0 |
| cd_dispatch | [Codesign's documentation](https://docs.codesign.pro/paid-scripts/dispatch) |
| qs-dispatch | [Quasar's documentation](https://www.quasar-store.com/docs/dispatch-and-mdt/create-dispatch-call) |
| rcore_dispatch | [rcore's documentation](https://documentation.rcore.cz/paid-resources/rcore_dispatch/add-alerts) |
| core_dispatch | [Core's documentation](https://docs.c8re.store/core-dispatch/alerts) |
| tk_dispatch | [TK's documentation](https://tk-scripts.gitbook.io/docs/tk_dispatch/exports/server) |
| lb-tablet | [LB's documentation](https://lbscripts.com/docs/tablet/script-integration/server-exports/) |

None of them has been tried on a live server with that script yet, so please report how it goes.

**Any other script:** choose *My own* and fill in `customDispatch` in `config/server.lua`. It gets the place, search radius, texts, code, cemetery and duration of each call, and there is an example next to it. If your dispatch script can only be called from a client, return `'client'` there and fill in `customDispatch` in `config/client.lua`. That one runs on the game of one officer who is on duty.

### Selfies in the phone gallery

A selfie with a body can go into the gallery of the player's phone. The script looks for a phone it knows, or choose one on the Immersion page of `/graveadmin`, which also says what is still missing. The photo has no HUD or menus in it.

You need [screenshot-basic](https://github.com/citizenfx/screenshot-basic) or [screencapture](https://github.com/itschip/screencapture), and a place to upload photos:

| Phone | Upload | Written against |
|---|---|---|
| NPWD | Its own. Set `SCREENSHOT_BASIC_TOKEN` as for the camera of the phone | Its [source code](https://github.com/project-error/npwd), 3.15 |
| lb-phone | `graverobbing_photo_key`, see below | [LB's documentation](https://lbscripts.com/docs/phone/exports/client-exports/) |
| 17mov Phone | `graverobbing_photo_key`, see below | [17mov's documentation](https://docs.17movement.net/phone/exports/gallery/server-exports.md) |

For the last two, get an API key for images from [Arkser](https://arkser.com), which used to be called Fivemanage, and add it to `server.cfg` above `ensure cr_graverobbing`. Use `set` and not `setr`, so that players never receive it:

```
set graverobbing_photo_key "your key"
```

To upload somewhere else, also set `graverobbing_photo_url`. It gets the same request as [Arkser's base64 upload](https://arkser.com/docs/guides/uploading-files/images.md) and has to answer with a link in `data.url` or `url`.

None of them has been tried on a live server yet, so please report how it goes.

**Any other phone:** the documentation of qs-smartphone, GKSPhone, RoadPhone and YSeries that was read for this does not mention a way to add a photo. If yours has one, choose *My own* and fill in `customGallery` in `config/server.lua`. It gets the player, the link and the photo itself.

### Showcase videos

The Showcase page plays two directed videos in game, with their own robber, cameras, lighting, titles and sound, so all you do is record the screen.

| Video | Length | Shows |
|---|---|---|
| For server owners | about 5 min | A spoiler warning, then the scares, the secrets and the admin panel |
| For players | about 1 min 30 s | The cemetery, the digging, a few finds and that something is down there. No monsters, bodies or secrets |

1. Stand close to a headstone with open ground around it, face it, open `/graveadmin` and choose it under Showcase. It is remembered.
2. Set your server name and closing line there, then choose *Film it*. The panel closes and a countdown tells you when to start recording, for example with OBS or Win + Alt + R.
3. Let go of everything until the "That's a wrap" message. X stops early and puts you back where you were.

If one scene goes wrong, film just that scene again and replace it in the edit. Other HUDs are hidden while it runs; if one stays, F8 says so. Nobody else sees any of it, and no loot, money or cooldowns are touched. The robber's looks are in `config/showcase.lua`, and the words on screen are in `client/showcase/scenes.lua`.

## Languages

Prompts, messages, the card and the brochure come in English (`en`), German (`de`), Spanish (`es`), French (`fr`), Italian (`it`) and Brazilian Portuguese (`pt-br`). The translations were written by Claude, so corrections from native speakers are very welcome.

- **Let each player choose:** set `setr ox:userLocales 1` where ox_lib is configured and restart the server. Players then type `/ox_lib` and pick a language. It applies straight away, and to every resource that uses ox_lib's text.
- **Set one for everybody:** `setr ox:locale "de"`. Players who have not chosen get this one.
- **Add a language:** copy `locales/en.json` to a name ox_lib knows, such as `nl.json`, and translate the text on the right. Leave codes such as `~INPUT_PICKUP~`, `~r~` and `%d` as they are. Anything missing shows in English.

**Subtitles** for the Vinewood Zombie and the reverend are still to do, and are off by default. The lines need transcribing and translating first: [TODO.md](TODO.md) lists them, and help is welcome. An admin can already switch subtitles on under Immersion. Lines without a transcript then use the text in the player's own game, which follows the language GTA is set to and not the one picked in `/ox_lib`.

The admin panel, headstone inscriptions and item names are in English only. Alerts sent through a dispatch resource use the server's language.

## Dread and hallucinations

- **Dread** is per grave and runs from 0 to 100: 9 for each bad scoop, 12 for opening the coffin, 22 for each search, and more for disturbing the body. It raises the chance of scares and is gone when you leave.
- **Torment** is what stays behind. A share of each grave's dread is saved to the character and slowly fades. Past a threshold, every grave risks hallucinations.
- Hallucinations follow the character everywhere, through relogs and restarts, until they use `antipsychotics`. Only they can see them. After every episode the game tells them that it was not real and what helps.
- Everything is under Hallucinations in the admin panel, including a way to check or cure one player.
- For EMS scripts, on the server: `exports.cr_graverobbing:getMind(source)` returns `{ torment, afflicted }`, and `exports.cr_graverobbing:treatMind(source, full)` treats them without a pill.

## Exploit protection

- The server runs the whole robbery and picks all loot, police alerts and scares. The client only reports that a step is finished.
- Every step checks a secret session token, the step order, real elapsed time, distance to the grave, health, handcuffs, vehicle, routing bucket and tools.
- A search is counted before items are given, so repeated requests cannot pay twice.
- Graves are matched by position. Claiming a robbed one from higher up, from a step away or from behind is refused. The server cannot see headstones that belong to the map, so in an open cemetery a cheater can still claim a grave where there is no headstone. That never saves them more than a short walk: its coffin has to fit between the others, only five graves within 4 m can be robbed per cooldown, and the player's own cooldown and hourly limit apply. *Saved graves only* rules it out completely.
- The wallet quest only pays when every step really happened, in order and on the spot: the Vinewood Zombie climbed out of that player's grave, they paid him next to it, took the wallet at the bench and knocked at the chapel. Arriving faster than anybody can travel is refused and logged, and nothing is lost: they can carry on at a normal pace.
- Cooldowns and hourly limits follow the character. They survive a relog, but not a script restart.
- Players' games only receive the settings they need, not the odds of loot, police, scares or payouts.
- Every admin request checks the permission again on the server. Values are clamped, and items must exist in ox_inventory.
- All requests are rate limited. Suspicious ones are written to the console and `lib.logger`. Set `strikesToKick` in `config/server.lua` to kick repeat offenders.
- No networked entities are created, so strict entity lockdown can stay on.
- The hole in the ground is painted on top of the grass, because scripts cannot cut the terrain. The soil comes from the pictures in `web/soil`, which can be swapped for others of the same size. While there is snow, the `_snow` versions are used. After a bad scoop the sides cave in: the hole keeps its shape and fills with loose earth, and the next clean scoop clears it. It is drawn in full within 16 m, simply up to 60 m, and not at all beyond that. Only the closest hole is drawn in full, and all of them together stay under a fixed number of triangles, because the game crashes when scripts draw too many. If games still crash near open graves, switch it off under Immersion.
- Graves, bodies, tools and lanterns are sent only to players within 100 m, and the Vinewood Zombie and the reverend only to players within 60 m. Everybody else is sent nothing about them.

Some things stay on the client and cannot be enforced: a cheater can time every scoop perfectly or ignore the scares. Every 60 scoops in a row without a miss are logged through `lib.logger`, so admins can take a look. Neither gives extra loot beyond the normal limits.

## Things to know

- Only the Hill Valley cemetery in Pacific Bluffs is set up at first.
- "Only at night" is enforced by the server when `GlobalState.currentTime` exists (Renewed-Weathersync sets it). Otherwise only the player's own clock is checked.
- The newest zombies and ghosts need game build 3258 or later. Older builds use base-game stand-ins.
- If your anticheat blocks local peds, allow this resource, or the zombies, bodies and the reverend will not appear.
- Your own hooks go in `config/server.lua`: `customDispatch`, `customGallery` and `onLooted`. All text players see is in `locales/`.

## Problems and suggestions

Please [open an issue](https://github.com/nggcasey/cr_graverobbing/issues/new), however small. For a bug, it helps to include:

- What you did, what you expected and what happened instead
- Any errors from the server console and the F8 console. Remove anything private first, such as licence keys and IP addresses
- The script version from `fxmanifest.lua`, your game build and your server artifact
- Your police dispatch, phone and weather scripts, if you use any

Pull requests are welcome too.

## Licence

[MIT](LICENSE). Do what you like with it, including on paid or commercial servers. Just keep the licence file with any copies.

This is a fan-made script. It is not affiliated with or endorsed by Rockstar Games, Take-Two, Cfx.re, Anthropic, or the family of Chris Edwards. The recorded voice lines, characters and models belong to the game and are played from the player's own copy. None of them are included here.
