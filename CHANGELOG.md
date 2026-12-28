# Changelog

The version is in `fxmanifest.lua`. Where a version changed an item, compare `install/items.lua` with your own; everything else only needs `refresh` and `ensure cr_graverobbing`.

## 1.19.0

Changed item: `antipsychotics`. Add the `prop` line from `install/items.lua` to yours and restart the whole server.

- Added: six poses for the selfie with the body, one of them lying down next to it. Players nearby see the phone.
- Added: the selfie is taken from the phone at arm's length, with both faces in view and some light on them, and can be saved to the gallery of lb-phone, 17mov Phone, NPWD or your own phone. It needs an upload key: see README.md.
- Added: a pill bottle in the hand of whoever takes a pill. Players nearby see it too.
- Changed: the bodies look long dead: seven of them, rotten, in burial clothes, and they do not blink. The old ones are in a comment in `config/client.lua`.
- Added: flies, buzzing and bad air around the bodies, and a cough when one comes out. `smell` in `config/client.lua` changes it or turns it off; the buzzing has a switch and a volume under Immersion.
- Changed: a selfie only ends in a jump scare some of the time, 35% by default. That is under General.
- Changed: the reverend blesses the player first, and hands over the money when he has finished talking.
- Fixed: jump scares by the body stared at bare ground, and the view could end up in the ground while the player was getting up.

## 1.18.0

**Choose your dispatch system after updating:** `/graveadmin`, then Police. Detecting it automatically is gone, so that calls never go somewhere you did not expect. Until you choose, officers get the built-in alert.

- Added: rcore_dispatch, core_dispatch, tk_dispatch and lb-tablet as dispatch systems, and a test call on the Police page.
- Added: `customDispatch` can also run on an officer's game, for dispatch scripts that only have a client export. Both are explained in the config files.
- Fixed: the cooldown of a grave could be avoided by claiming it from higher up or a step away.
- Fixed: the wallet quest can no longer be rushed by teleporting. Each step needs the one before it and a believable travel time, for admins too.
- Fixed: a database error could wipe a character's torment.
- Fixed: the crucifix in the showcase counts towards the limit on drawn triangles.
- Changed: players' games no longer receive the odds of scares, payouts and falling ill.
- Changed: a long run without a missed scoop is logged for admins.
- Changed: the page accepts requests from this resource only (`nui_callback_strict_mode`).
- Changed: larger small print in the brochure, and translated help for `/brochure` and `/gravechapel`.
- Changed: the showcase video for players shows some finds instead of the brochure, and has a new opening.

## 1.17.0

- Added: two showcase videos, filmed from the admin panel.
- Fixed: bodies could lie partly in the ground.

## 1.16.0

- Changed: the crucifix can be held up at any time and players nearby see it. It still only works on zombies.

## 1.15.1

- Fixed: the game could crash near open graves. The painted hole now has a drawing limit, and a switch under Immersion.

## 1.15.0

New item: `cemetery_brochure`.

- Added: a guide for admins in the panel, and a cemetery brochure for players.

## 1.14.0 and 1.14.1

- Added: the coffin stands in banked earth, and a bad scoop caves the hole in.
- Changed: clearer hints about hallucinations and what helps.

## 1.13.0 to 1.13.2

- Added: a painted hole with real soil, snow on dug-up earth, and a wallet to look through.
- Fixed: coffins came up through headstones.

## 1.12.0 to 1.12.2

- Added: each player can pick their own language.
- Changed: a slower vision of the hill that can be left early.
- Fixed: the digging animation could get stuck.

## 1.11.0 and 1.11.1

- Changed: the reverend only speaks in recordings, and his blessing cures everything.

## 1.10.0

- Changed: only players nearby are told about graves, bodies and visitors.

## 1.9.0

- Added: everyone nearby sees and hears the Vinewood Zombie and the reverend.

## 1.8.0

- Added: an apology for players without $20.

## 1.7.0 and 1.7.1

New item: `chris_edwards_card`.

- Added: a keepsake card for returning the wallet.

## 1.5.0 to 1.6.1

- Added: the wallet under the memorial bench, and returning it to the chapel.

## 1.3.0 to 1.4.0

Changed item: `silver_crucifix`.

- Added: the crucifix destroys zombies and wears out, texts from the dead, and paying or refusing the Vinewood Zombie.
- Changed: every way of disturbing the body pays or punishes.

## 1.2.0 and 1.2.1

- Added: harder digging, and a body to lift out, frisk and photograph.

## 1.1.0

- First version as `cr_graverobbing`.
