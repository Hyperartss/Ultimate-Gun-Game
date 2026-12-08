# Ultimate Gun Game

A COD-style **Gun Game** for **Godot 4.7** (GL Compatibility renderer): ENet multiplayer (LAN or internet), optional bots, character customization, a custom-map editor and a weapon ladder that starts with normal guns and ramps up to iconic weapons from fiction.

### Getting it running (from GitHub)

1. Use **Godot 4.7 or newer**, the standard build (not .NET). The scenes are saved in 4.7's format, and older Godot versions can't open them: they error or crash on load.
2. Download the project (**Code > Download ZIP** and unzip it, or `git clone`).
3. Open `project.godot` from the Godot project manager. Let the first import finish (the character FBXs take a while), then press **F5**.

If it still crashes, the log is in `%APPDATA%\Godot\app_userdata\Ultimate Gun Game\logs\` on Windows, or `~/.local/share/godot/app_userdata/Ultimate Gun Game/logs/` on Linux.

The PS1 resolution and stretch effect is gone. The game now renders at native resolution (1920x1080 base, `canvas_items`/`expand` stretch). Materials are plain `StandardMaterial3D`, so you can drop PSX textures and shaders onto them yourself.

---

## Controls

| Key | Action |
|---|---|
| WASD | Move |
| Shift | Sprint |
| Ctrl / C | Crouch |
| Space | Jump |
| LMB | Fire / attack / gravity-gun punt / blue portal. Hold to charge (Mega Buster) or draw (bow) |
| RMB | Aim down sights / gravity-gun pick up and drop / Lancer chainsaw / orange portal / lightsaber block |
| R | Reload |
| V | Quick melee with a gun: a short wind-up, then the hit; each gun has its own move (a melee kill *demotes* the victim). Does nothing with a melee weapon out (swing those with LMB). |
| G | Throw your grenade (any weapon, 2 carried, they regenerate) |
| F | Flashlight on / off |
| Tab | Scoreboard |
| Esc | Pause (Resume, Options, Leave match) |

Every key except Esc can be rebound in **Options → Keys** (from the main menu or the pause menu). Click a control, then press a key or mouse button; Esc cancels. **Reset to defaults** puts them all back. Binds save to `user://settings.cfg`.

## Rules

**Bots** aim like people: they take a moment to notice you, turn at a limited speed, land a little off and settle in, and their hips follow their upper body round a turn.

- **They have to see or hear you first.** A bot sees about 120 degrees in front of it (plus anyone right behind it, within 2.5 m). Anything else it has to hear. Gunshots carry about 45 m, sprinting 14 m, walking 7 m and melee swings 9 m, and walls halve that. Crouch-walking is silent. A bot that hears you turns toward the sound and walks over to check, but only roughly knows where you are. Being shot still tells it who did it (`noise` / `bot_hear` / `bot_can_see` in `world.gd`).
- **The cheater:** an extra bot that runs the original snap-aim AI, with none of the fixes, always on Hard. He keeps the old wide view too. Turn him off in the pre-game (or in **Options → Match**, which also sets his name, Havoc by default, and his title). With him off, no bot plays under his name: a roster bot called Havoc (the old 4th default) is now Spike.
- **Pre-game screen:** before every round (and again after each match) nobody is in the map yet; everyone gets a Halo-style pre-game screen:
  - **Bot quirks:** tick any number of Newbies, Demote hunters, Friendlies, AFKs, Bhoppers, Campers and Spawncampers (hover one to see what it does). A quirk is on if at least half the players ticked it. The bots are spread across the winning quirks; if nothing is ticked, they are all normal bots. The cheater always plays as himself. Each bot's quirk shows on the scoreboard (Tab).
  - **Match rules (the host sets these, everyone sees them):** grenade choice, allow small models, allow big models, the cheater bot, overkill. They start from your Options → Match settings and are saved back there.
  - **Your grenade:** Random, Frag or Plasma, if the host allows picks.
  - **Starting:** the round starts when everyone is ready, the host presses **START NOW**, or the 45 s timer runs out. Everyone then spawns with those rules: banned model sizes are swapped out, and the cheater is added or left out.
  - Turn the whole screen off in Options → Match ("Pre-game screen"); rounds then start straight away with your saved rules and normal bots. The automated tests skip it unless `GG_VOTE=1` is set.
- **Chat:** bots talk in a Half-Life / CS 1.6 style chat on the left, about two thirds down the screen, clear of every HUD style. It shows "Name : text", with the name in the player's colour and `*DEAD*` in front if they're dead; five lines, each fading after 10 s. The premade lines sound like players, and each bot gets a temper for the round. About one in four is a **rager**: trash talk on kills, excuses on deaths, rage after 3+ deaths in a row, lines aimed at whoever keeps killing them. About one in five is **nice** ("ns", "gg"; friendly-quirk bots always are). The rest are **neutral**, like most of a real lobby: "rip", "ugh", "got him", "classic", salty now and then. Everyone says "report havoc" when the cheater gets them, and lines for their quirk. A bot that says it's stepping away ("brb", "afk", "dinner"...) really goes AFK for 25-60 s, then says it's back. Each bot waits a while between lines. The lines are in `scripts/bot_chat.gd`.
- **Overkill:** kill a bot 3 times without it killing you back and it hunts you down. It roughly knows where you are and goes after you first, and you get a warning. Getting a kill back ends it. Toggle it in **Options → Match**.

**Steps:** everyone walks up anything up to 0.5 m (stairs, kerbs, low ledges) without jumping or slowing down: each frame looks ahead for a step and goes up it before the lip can stop you (`_step_ahead` in `player.gd`). The body is a flat-bottomed cylinder (swapped in for the scene's capsule at spawn), so it stands square on each step instead of rocking on the edges, and the view rises smoothly, so a flight of stairs feels like one steady climb. `tests/stairtest.tscn` walks a flight and prints the pace. Bots walk stairs the same way; they only hop a single ledge too tall to walk up (0.5–0.8 m), never a flight of steps (`_bot_should_hop`; `tests/botstairs.tscn`).

You get one kill per weapon level. Killing with the last weapon wins the match. A melee kill on another player demotes them one level ("humiliation"), as in COD.

- **Grenade kills** only promote every 2nd time (`GRENADE_KILLS_TO_PROMOTE` in `scripts/world.gd`). The kill feed shows the count, e.g. "Frag Grenade (1/2)". Progress carries over between lives and resets when your level changes.
- **Headshots for one-hit kills:** a gun can only kill from full health with a headshot. A body hit that would do 100+ is cut to 55, so it takes two (`WeaponData.body_hit`). This applies to the AWP, Golden Gun, Railgun, Elder Wand and charged Mega Buster. The Ray Gun is tuned so a direct hit plus its splash takes two to the body. Exceptions that keep one-hit body kills: the explosives (`BODY_ONE_SHOT` in `tools/build_assets.gd`) and all melee. The **Super Shotgun** one-shots only within 7 m (`ONE_SHOT_RANGE`). The **Pump Shotgun** and **Flak Cannon** take two body shots; flak shards from one shot count as one hit. Projectiles can now headshot too, not just arrows.
- **Hitboxes are a little generous:** a shot that passes within 14 cm of someone's body still hits (`HIT_PAD` in `scripts/world.gd`), for bullets and projectiles alike.
- **Gravity gun:** the prop you're holding doesn't collide with you, so you can't shove yourself around with it or ride it. It stays in front of walls when you face one, and only thrown or punted props hurt people.

**Medkits** (Half-Life, `assets/items/Medkit`) are scattered over every map: walk over one when hurt for +50 HP; it comes back after 20 s. The host places and owns them, and bots go for them when low.

### Audio
`audio/game/` holds the in-game sounds and `audio/music/` the music. Both were cut and converted (mono / 32 kHz ogg) from the packs in `audio/weapons`, `audio/people`, `audio/ui` and `audio/ambiences`. Those raw packs stay out of exports.
- Weapon fire and reload sounds: `WEAPON_SOUNDS` in `tools/build_assets.gd`. Weapons not listed there keep their synth sound.
- **Your weapon sounds** (`myassets/sounds`) are assigned in `SOUNDS` in `tools/build_assets.gd`, by weapon and moment, and win over the stock ones. Besides fire and reload there are melee swings, hits and object hits (crowbar, swords), hums while a weapon is out (lightsaber, energy sword, railgun), the lightsaber's switch-on and block, arrow and wand impacts, BFG and Needler explosions, the AWP bolt, the Super Shotgun's open / load / close reload, the Mega Buster's charge loop, full charge and big shot, the Master Sword beam, the gravity gun's grab / hold / drop / launch / nothing-there, and the portal gun's blue and orange shots, openings, fizzles and hum. The Proton Pack's beam plays as one held sound: it loops while the trigger is down and powers down when you let go. `dl44shoot.WAV` (and `portal_ambient_loop.wav`) carry sampler loop data that made Godot play the DL-44 shot as silence, so its import has loop detection off (`edit/loop_mode=1`). Your files were recorded at very different levels, so `SOUND_DB` evens them out: a dB fix per file (gunshots to about -13 dB average, other one-shots -16, hums -20). The Buster Sword and Master Sword sounds play on every swing. To add or change one, edit `SOUNDS` (and give a new file a `SOUND_DB` entry) and rebuild (`--script tools/build_assets.gd`). `lancer_chainsawloop.ogg` isn't used: the chainsaw is a single short cut, and the rev covers it.
- Any `Sfx.play("kind")` uses `audio/game/<kind>.ogg` when that file exists.
- Footsteps play for every player. The surface is set per map in `MAP_STEPS` (`scripts/world.gd`).
- Map music: `MAP_MUSIC` in `scripts/game.gd`. Its volume is the Music slider in the menu.

---

## Main menu

You (and your party) stand in the map picked under PLAY. Step the map with the arrows and, a moment after you stop, the backdrop switches to it (your own editor maps too). The spot is chosen from where the map's props or spawns sit: level floor, room for the camera, and a long view behind. If no good spot turns up, it falls back to the sunset backdrop (`shaders/menu_bg.gdshader`). It's styled after Half-Life / CS 1.6:
- **Font:** a pixel font (GNU Unifont, OFL, trimmed to Latin in `assets/fonts/Unifont-Latin.otf`), sharpest at multiples of 16 px.
- **Main menu:** a plain list down the left. The selected item turns Half-Life orange with an arrow cursor.
- **Windows:** Steam-era olive panels with bevelled buttons for Party and Options, plus a party box bottom right.
- **Navigation:** arrow keys / mouse to select, Enter to accept, Esc closes windows.

- **PLAY**, with the match's **MAP** and **BOTS** under it:
  - On your own: offline against bots.
  - As party leader: hosts the match and brings the whole party in. Anyone can still join it later.
  - As a party member: waits for the leader, or shows **JOIN MATCH** if they're already playing.
- **Party** (**PARTY** in the menu, or **Invite...** in the party box):
  - **OPEN A PARTY** and give friends the address it shows. They type it under **JOIN A FRIEND**.
  - Up to 8 players. Everyone in the party stands on the stage with their name; the leader has a crown.
  - After a match the party regroups: the leader's lobby reopens and the members reconnect to it.
  - Joining an address that's mid-match puts you straight into that match.
  - Over the internet the leader needs to forward UDP on the port (7777 by default, changeable in Settings).
- **Locker**: pick skins for you and your bots.
- **Your name**: top right, click and type.
- **Options** (a window with Game / Audio / Keys tabs): mouse sensitivity, FOV, bot skill, difficulty ramp, network port, audio output and volumes, and key binds. The pause menu opens the same window; the bot and network settings only show from the main menu.
- **Map Editor** / **Animation Editor** / **Quit**.

## Locker

A Fortnite-style locker in the same Half-Life look: a big 3D preview of the skin on a plinth (drag to spin it) on the left, and a **Skins** window of picture cards on the right.

- **Wearing**: choose who you're dressing, you or bot slots 1 to 12. Bots also get a **Name** and **Skill** (or the menu default). The first *N* bot slots are used, where *N* is the bot count.
- **Title / Plate** (when dressing yourself): a line of text under your name and its colour. Both show over your head and on the scoreboard, for everyone.
- **Tabs**: one per franchise, plus All. The first card is **Random** (a different skin every match).
- **Filters**: size (Small / Normal / Large) and gender (Male / Fem / Unknown). Each card is tagged like "Large Fem".
- **Allow small / Allow big**: untick one to ban those skins. Random picks and bots skip them, banned cards are greyed out, and a banned pick is swapped for an allowed one when the match starts.
- Card pictures are rendered the first time and cached in `user://thumbs/`. Delete that folder to re-render them.
- **Randomize all bots** rolls a skin for every bot slot. **Save & Back** (or Esc) saves to `user://settings.cfg`. In multiplayer, everyone sees each other's skins.

Characters are listed in `characters/catalog.json`. Add an entry there to add a new model. Each entry has a `name`, a `path`, and optional `"franchise"` (the tab), `"gender"` (`male` / `female` / `unknown`) and `"size"` (`small` / `normal` / `large`, roughly under 1.45 m or over 1.8 m to the head). Missing ones default to the old `category`, `unknown` and `normal`. Any humanoid FBX or glTF works if you set its import to *Retarget → BoneMap = SkeletonProfileHumanoid*, as the existing ones are.

## Gore

**Options → Game → Gore**: Off, Blood, or Full (the default). It only changes what *you* see, so friends can each pick their own; it's in the pause menu's Options too. Everything is low-poly with hard pixel edges, to match the PSX look (`scripts/gore.gd`).

- **Blood (both levels):** every hit sprays square droplets out of the far side of the wound, with a little back toward the shooter. Splats land on the wall or floor behind and drip below, and every kill leaves a pool under the body. The map keeps the last 90 splats and is cleaned when a new match starts.
- **Head pops (Full):** a headshot doing 90+ damage (AWP, railgun, golden gun...) removes the head. The neck fountains, and a bit of skull goes flying.
- **Gibs (Full):** explosions (rockets, grenades, the BFG, barrels...), being telefragged or cut in half by a portal, and any single hit of 150+ damage (super shotgun point blank, Elder Wand...) burst the body into ten meat-and-bone chunks. A rocket or Noisy Cricket shot that kills with a **direct hit** counts as the blast too (`server_blast_hit`; the list is `EXPLOSIVE` in `projectiles.gd`). The chunks bounce off the map, a few trailing blood, splat where they land, then shrink away after about 9 s. At most 40 are around at once; the oldest go first.
- **No hitching:** the splat textures, materials and a pool of spray emitters are made when the match loads, and each gore material is drawn once, tiny, in front of the camera on the first frames so its shader compiles then and not mid-fight. All the pellets of a shotgun blast that hit one body make one spray, sized by their total. `tests/gorebench.tscn` fires real rockets at bots and prints frame times.
- Falls don't bleed. The server decides what happened (`_gore_kind` in `world.gd`) and every player draws it at their own setting.

## Maps

Built-in maps get the game's lighting (`scripts/lighting.gd`):
- **Sun shadows:** thin lines of sunlight used to leak in where walls meet floors (a shadow texel straddling the join reads as lit). The sun now uses an 8192 shadow map, four cascades and small shadow offsets, with shadows drawn out to 70 m, which cuts those slivers about 13x (`_sun` in `lighting.gd`).
- **Lamps:** a mostly near-white texture is a lamp, like Half-Life's ~LIGHT strips, if it's named like one ("light", "lamp") or is a small fixture that never faces up. Being bright isn't enough: Dust2's sand and Beaver Creek's bridge and water are bright too and used to glow as white planes. A lamp glows, and each cluster gets a real light (up to 28 per map).
- **Ambient floor:** dark-sky maps get a minimum ambient brightness, so Snark Pit's indoor bits are no longer black.
- **Two-sided walls:** walls draw both faces, so you can't see through them from behind.

## Map editor

The map editor, animation editor, pause menu, scoreboard and in-game HUD (orange vitals, olive level card, VGUI-bevelled ladder pips) all share the menu's theme (`scripts/ui_theme.gd`: the pixel font, olive bevelled windows, orange highlights). Any new UI can call `UiTheme.apply(root)` to match.

1. **New Map**, give it a name, then **Import model** and pick a `.glb`, `.gltf` or `.fbx` file. Textures sitting next to the model are copied too. You can import several models and move, rotate or scale each one. Collision is generated automatically as trimesh.
2. **Tools** (left-click in the 3D view):
   - Spawn points
   - Bot patrol points
   - Crates and barrels (physics props you can pick up with the gravity gun)
   - Explosive barrels
   - **Select / Move** drags markers. **Del** removes the selected marker.
3. **Spawns**: choose *Placed spawn points* or *Random* (random points on the auto-baked navmesh).
4. Also set:
   - **Kill height**: falling below it kills the player.
   - **Spectator view**: saved from the current camera.
   - **Environment**: sky, ground, sun and fog colours, plus sun angle.
5. **Save**, then **Play test** to jump straight in.

Camera: hold **RMB** and use **WASD/QE** to fly. **Shift** moves faster, and the mouse wheel changes speed.

Maps are saved to `user://maps/<name>/map.json` with their models next to it. The navmesh for bots is baked at load time. When you host a custom map, **clients download it automatically**: it is zipped and sent in chunks, then cached in `user://maps_received`.

## Animation editor

Open it from the main menu with **ANIMATION EDITOR**. Pick a weapon, then choose **First person** or **Third person**, then pick an action. Actions marked ● are the ones that weapon uses.

- **Clip**: choose which clip plays for the action, and its **Speed**.
  - First person offers the clips in the weapon's own view model.
  - Third person offers every clip in the animation packs (Set 1 `UAL1/…` and `UAL2/…`, plus retargeted Set 2 files). Hold and aim clips only drive the upper body, so the legs keep walking.
  - *None* means the action is keyframes only.
- **The GUN diamond:** every weapon shows a diamond on the gun. Click and drag it to move **the gun inside the hands** (the arms stay put); Shift+drag rotates. It's also in the target list as **GUN (in the hands)**.
  - Fiction guns (hands on IK): it moves the gun's rest pose and re-solves both hand grips, so each hand keeps its exact place.
  - Pack guns (AR, SMG...): it grabs the gun's own root bone (`Main`).
  - **WHOLE WEAPON** (top of the list, or **W** / **Esc**) still moves gun and arms together, which is what you want for placing the whole view on screen. In third person the two are the same thing.
- **Rest pose**: moves, rotates or scales the weapon for every action in that view. Use it to line a weapon up in the hand or on screen.
- **Rest pose groups**: the **REST POSE GROUP** dropdown at the top left picks which group the rest-pose fields edit - **Default** plus ADS / Reload / Melee in first person, and Aim / Reload / Melee / Throw in third person. The group follows the action you select, and a group pose is layered entry by entry over Default, so one fix (weapon offset, hand, fingers) covers every animation in that group, ADS included.
- **Keys**: position and rotation offsets on the timeline, layered on top of the clip. They blend smoothly from key to key. An action with keys but no clip still plays, so you can animate weapons that came without animations (the needler reload, gravity gun fire, grenade throws).
- **Target**: edit the **whole weapon**, or pick any **bone**:
  - In first person: both hands, every finger joint, and the arms, plus the gun's moving parts (slide, magazine, hammer, trigger).
  - In third person: the character's whole body (hands, fingers, arms, spine, head) plus the held weapon's parts.
  - Click a bone dot in the view to select that bone, or use the list. The dropdown filters to Left side, Right side or Weapon parts, and the search box finds bones by name. Bones you've changed show a dot (•) in the list.
  - Bone edits work the same way as the weapon: set them on the **Rest pose** (applies to every action, e.g. fixing a grip) or as **Keys** on the timeline (e.g. curling fingers, slide recoil, the off hand reaching for a magazine).
  - Each target only blends between the keys that contain it, so keying a finger doesn't disturb the weapon's keys.
  - Fingers work on every weapon. On the guns whose hands are fitted to the grip by code (Zapper, Noisy Cricket, DL-44 and the other fiction guns, in both views), your finger and thumb edits are applied after the grip closes the hand, on top of it (`BoneOffsetModifier.after_hand_ik`; `tests/fingertest.tscn` checks it).
- **Hand grips** (`✋ RIGHT HAND GRIP` / `✋ LEFT HAND GRIP` in TARGET, or click the orange **R** / blue **L** rings in the view): move where each hand holds the weapon, for **every action** of that view. This is the main fix for a weapon that isn't held right.
  - In first person they move the hand on the gun. In third person they slide the gun in the hand.
  - First person: only weapons built with IK hands have grips (the fiction / custom weapons). The Retro pack guns (pistol, SMG, shotgun, rifle, AWP...) have animated hands; fix those with the whole weapon and the hand / finger bones.
  - Grips are rest-pose only (no keys), saved per view.
- **Whole weapon + Scale**: moves, turns or resizes the weapon for every action (in the selected rest pose group), hands included.
- **Carried as** (third person, under the preview character): overrides how the character carries the weapon (Pistol, Rifle, Heavy, Melee, Throwable). The game uses it too.
- **⟳ ALL ACTIONS** (A): plays every action this weapon uses one after another (loops for a couple of seconds, one-shots once), so you can check a fix everywhere without clicking through the list.
- **COPY REST / PASTE REST**: copies a view's whole rest pose (offset, scale, bone fixes, grips) onto another weapon or group. **RESET VIEW** clears everything a weapon has in the current view.
- **Undo / Redo**: Ctrl+Z, Ctrl+Y (or Ctrl+Shift+Z), and the buttons. A drag or a held spin arrow is one step. It covers every weapon you've touched in the session.
- **Guides**: crosshair (first person), the muzzle and the line it fires along, and the grips with the way the knuckles point. Toggle under the target list.
- The third-person preview carries the weapon exactly like the game (hands on the grips, weapon on the aim line).
- **Editing:**
  - Arrow keys nudge the selected target in the view plane, PgUp / PgDn push or pull. Shift = 5x, hold Ctrl to rotate instead.
  - Hand grip: drag to move it, Shift + drag rotates it, the mouse wheel pushes or pulls it.
  - Weapon: drag with the left mouse button to move it. Shift + drag rotates it, and the mouse wheel pushes or pulls it.
  - Bone: drag to rotate it, Shift + drag to move it, and use the mouse wheel to twist it.
  - You can also type values into the fields.
  - In **KEYS** mode, moving the weapon writes a key at the playhead.
  - Click the timeline to scrub. Click a diamond to select that key, and drag it to change its time.
- **Shortcuts:** `K` adds a key, `Del` deletes it, `,` and `.` jump between keys, `Space` plays or pauses, and `Ctrl+S` saves. **Copy keys** and **Paste keys** move keys between actions or weapons.
- **Test in game** saves your changes and starts a quick match holding that weapon. Leaving the match brings you back to the editor.

Each weapon's settings are saved to `weapons/anim/<weapon>.tres` (a `WeaponAnimProfile`). You can also open and edit that file in the Godot inspector. In an exported build, they save to `user://weapon_anims/` instead.

---

## Weapon ladder (`weapons/gun_game_ladder.tres`)

Each weapon has a `WeaponData` `.tres` in `weapons/data`, with a `behavior` field and gameplay stats. All of them work like the original games:

The ladder follows Corridor Digital's *Ultimate Gun Game* and goes easiest first: standard guns, then the one-shot weapons, then the awkward ones (wand, physics guns, Mega Man, Fire Flower, bow), and finally the melee duel ending in the lightsaber. To change it, edit the `order` list in `tools/build_assets.gd` and rerun the builder.

| # | Weapon | Source | How it works |
|---|---|---|---|
| 1 | Pistol | Retro pack | Semi-auto hitscan, ADS |
| 2 | SMG | Retro pack | Full-auto hitscan, ADS |
| 3 | Assault Rifle | Retro pack | Full-auto, ADS zoom |
| 4 | Pump Shotgun | Retro pack | 10 pellets, shell-by-shell reload you can interrupt by firing. Two body shots. |
| 5 | **M41A Pulse Rifle** | Aliens | 99-round full-auto with the red LED counter. |
| 6 | **Zapper** | Duck Hunt | 3 shots, then reload. |
| 7 | **DL-44 Blaster** | Star Wars | Fast red blaster bolts. |
| 8 | **Ray Gun** | Call of Duty: Zombies | Green bolts that splash on impact. |
| 9 | **Needler** | Halo | Fast homing needles (11 damage); 6 in one target = supercombine (150). |
| 10 | **Lancer** | Gears of War | Full-auto rifle. **RMB revs the chainsaw bayonet.** |
| 11 | **Proton Pack** | Ghostbusters | Short-range continuous stream; vents (reloads) when the pack overheats. |
| 12 | **Flak Cannon** | Unreal Tournament | 9 shards that ricochet off walls. Two body shots. |
| 13 | **AWP** | Counter-Strike | Bolt-action sniper. RMB scopes in; hip-fire is wild. |
| 14 | **Golden Gun** | GoldenEye 007 | One bullet, one kill, then a reload. |
| 15 | **Railgun** | Quake II | One-shot hitscan slug, slow to cycle, perfect accuracy when zoomed. |
| 16 | **Super Shotgun** | Doom | Double barrel, 20 pellets, 2 shots per reload. One-shots within 7 m. |
| 17 | **Noisy Cricket** | Men in Black | Tiny gun, huge blast, and it throws *you* backwards every shot. |
| 18 | **Rocket Launcher** | Quake | Splash damage and knockback; rocket-jump off your own blasts. |
| 19 | **BFG 9000** | Doom | Spins up, slow ball zaps nearby players, big blast plus tracers. |
| 20 | **Elder Wand** | Harry Potter | Avada Kedavra: slow, one-hit green curse. |
| 21 | **Gravity Gun** | Half-Life 2 | RMB grabs props, LMB launches or punts. |
| 22 | **Portal Gun** | Portal | LMB blue / RMB orange. Zap a player to pull them through; move a portal while someone is inside to cut them in half. |
| 23 | **Mega Buster** | Mega Man | Tap for lemon shots, **hold to charge** a piercing shot. |
| 24 | **Fire Flower** | Super Mario Bros. | Fireballs bounce along the floor. |
| 25 | **Bow** | Minecraft | Like Minecraft: **hold to draw** (1 s for full power) and release. Taps fire weak arrows that drop short, so spamming barely hurts. |
| 26 | **Crowbar** | Half-Life | Fast diagonal chops. |
| 27 | **Fork** | Corridor Digital | The "forkstab": quick one-hit stabs. |
| 28 | **Buster Sword** | Final Fantasy VII | Slow, wide one-hit sweeps with long reach. |
| 29 | **Master Sword** | The Legend of Zelda | Two hits; sword beam at full health. |
| 30 | **Energy Sword** | Halo | One-hit kill with a ~6 m lunge. |
| 31 | **Lightsaber** | Star Wars | One-hit kill. **Hold RMB to block** shots and swings from the front. |

Explosions now push players (rockets, grenades, the BFG, the Noisy Cricket), so rocket jumps work.

### Grenades and flashlight

Grenades are no longer rungs on the ladder. Pick yours (Random, Frag or Plasma) on the pre-game screen. If the host turns **Grenade choice** off (Options → Match), everyone gets a random kind. Otherwise, with Random picked, every life you get a random kind, **Frag** (bounces, fuse starts on first impact) or **Plasma** (sticks to players and walls), and throw it with **G** whatever you're holding. You carry 2 and they come back every 4 seconds. The HUD shows the kind and count above the ammo. Bots throw them too, more often as the threat rises. A grenade kill counts as a kill. Their stats are still in `weapons/data/frag_grenade.tres` / `plasma_grenade.tres` (built from the same specs, just kept out of `order`).

Everyone has a **flashlight** on the head (**F**). Other players see your beam; only your own casts shadows, to keep it cheap. Some bots spawn with theirs on.

### Difficulty ramp

With **Difficulty ramp** on (main menu, on by default) the bots sharpen up as the match goes on. The ramp follows whichever is further along: 6 minutes of play, or how far up the ladder the leader is. By the end, Easy bots play like Normal ones and Hard bots aim and react much faster. The "THREAT" pips next to the gun count show the current level. The tuning is in `player.gd` (`_skill_f`, `_sk`) and `world.gd` (`heat`, `RAMP_SECONDS`).

Fall damage is on for everyone. Short drops are safe; you start taking damage at about 5 m.

Weapons can be taken off the ladder without deleting them: remove the id from the `order` list in `tools/build_assets.gd` and rerun the builder.

### Your weapon models and the auto PSX-ify

The models in `myassets/weapons/new` replace the procedural placeholders. `tools/weapon_sources.gd` lists each one with its file, which way it points and how long it should be. When the builder runs, `tools/psx_bake.gd` turns each into one small mesh in `weapons/models/src/<id>.res`:

- **Merge and orient:** everything goes into one mesh, with one surface per texture, rotated so the barrel points along -Z and scaled to a real-world length.
- **Auto PSX-ify:** anything over 1,800 triangles (the AWP, BFG, Lancer, Ray Gun, Noisy Cricket, Proton Pack, Zapper, Pulse Rifle, Golden Gun) is decimated by vertex clustering. Vertices snap to a coarse 3D grid, and the grid gets coarser until the mesh fits the budget, which also gives the faceted PS1 look.
- **Textures:** shrunk to 128 px (256 for the already low-poly models), cut to 15-bit colour, nearest filtering, no normal or roughness maps.

The bakes are cached. Delete a `.res` (or call `WeaponSources.mesh(id, true)`) to redo one after changing its entry. Grip points and left-hand and muzzle positions are in `_fiction_items()` in `tools/build_assets.gd`. `tests/srcview.tscn -- --items --ids=awp,bfg` renders side, top and back views with the grip (yellow), left hand (green) and muzzle (cyan) marked.

The DL-44 uses `blaster_pistol_w.obj` (the world model, with its `inworld` texture). Each Railgun shot leaves a Quake-style trail, a glowing green beam with a white core that hangs for about 0.8 s, and gets a bigger muzzle flash (`rail_trail`, `fx_rail`). The Railgun is the PlayStation Quake II model (`RailGun.obj`, 126 triangles, its own six textures), turned 180° so the barrel faces forward and centred in first person like the other Quake guns.

The Lightsaber uses the Phantom Menace hilt with the game's glowing blade. The Bow carries the Minecraft arrow. The Proton Pack uses only the wand, cut out of the full pack. The Fire Flower `.dae` would not import in Godot because of how Brawlbox writes it, so it was converted to `I_fireflower.obj`.

### HUD

- **Top centre:** the ladder strip (gold = done, white = current, red outline = final weapon, red tick = the leader), then the gun number, weapon name, the game it's from, and the next weapon.
- **New weapon card:** every kill shows the next weapon's name and source game.
- **Game skins:** the corner readouts switch to the held weapon's own game (`scripts/game_hud.gd`):
  - Halo: shield bar, ammo ticks and motion tracker
  - Doom: status bar with the Doomguy face
  - Minecraft: hotbar (the selected slot shows your gun, rendered side-on as a pixel item), hearts and XP bar
  - Zelda: hearts and rupees
  - Mega Man: energy bars
  - Super Mario Bros.: MARIO / WORLD / TIME row
  - Half-Life: amber HEALTH, SUIT and AMMO boxes
  - Counter-Strike: health / armor / ammo / money
  - COD Zombies: tally marks and points
  - GoldenEye: health arcs and bullet icons
  - Gears of War: weapon box, active-reload bar and the Crimson Omen
  - Portal: blue and orange bracket crosshair
  - Star Wars: health / force dials
  - Harry Potter: lightning-bolt health
  - Duck Hunt: SHOT / HIT / SCORE boxes
  - Aliens: red LED ammo counter and motion tracker
  - Quake: big yellow numbers and a face plate showing your own character's face, bloodier as you get hurt
  - Unreal Tournament: blue health and ammo boxes, killing-spree callouts
  - Ghostbusters: pack heat gauge and PKE meter
  - Men in Black: agent readout
  - Final Fantasy VII: battle menu window with HP and LIMIT bars

  The Retro guns and the Fork use the plain readout. To pick a skin yourself, set `WeaponData.hud_style`.
- **Under the crosshair:** the charge meter (Mega Buster, bow, BFG spin-up, Lancer chainsaw).

### Arms

First-person arms use hand IK built around the elbow hinge measured from the rig's rest pose, so elbows only ever bend the way an elbow bends and the forearm shares the wrist's twist (no inside-out wrists). The shoulders sit below and just behind the eye, so the arms come up from the bottom of the screen. For long guns, the IK may slide a shoulder up to 35 cm toward a foregrip it can't reach; the stretch is off screen. To change that limit, set `max_shoulder_slide` in `weapon_model.gd`.

### Melee animations

**Your arms packs are the reference for the custom weapons' first-person animation.** Each custom weapon keeps its own view (your gloved arms, solved onto the weapon), and the builder samples the hand-made pack clips into its keyframes (`_ref_keys`, `_ref_left`, `_gun_view` in `tools/build_assets.gd`):
- **Guns:** idle, walk, sprint, crouch, fire, reload, draw and melee follow the Retro pack gun's motion, from the pistol clips for one-handed guns and the rifle clips for long ones. Bigger guns get a scaled-up fire kick. During reloads the left hand follows the pack's left hand to the magazine and back. Pistols are now held two-handed like the pack's.
- **Hand-set moves:** anything the packs don't have stays hand-set: charge, chainsaw, the AWP bolt, the bow draw, the flower flick, wand casts and the Mega Buster.
- **Quick melee (V):** the fiction guns each get their own move instead of sharing the pack's rifle or pistol bash: Zapper and Golden Gun twirl, the blasters pistol-whip, rifles butt-stroke, heavy guns slam overhead, the Needler, Gravity Gun and wand jab, and the Mega Buster and Portal Gun uppercut (`GUN_MELEE` / `_melee_move` in the builder). Your own melee keys in the animation editor still win.
- **Aiming:** the pack guns play their own aim-in/out moves (the left hand comes up onto the handguard). The hand-off into the next loop gets a 0.3 s blend, because the pack's clips end up to 31° away from where the loops start, which made the AR's arm twitch (`SEAM_BLEND` in `weapon_model.gd`). A gun whose aim pose comes from editor keys (the SMG's fix, the shotgun's aim) glides straight into it instead, unless you key `ads_in` / `ads_out` too.
- **Shotgun aim:** the pack's shotgun aim clip slides the gun up to the face without moving the arms, so the gun left the hands. Its profile (`weapons/anim/shotgun.tres`) now keeps the hip clips while aiming and raises the whole gun and arms toward the centre. Tweak it in the animation editor (ads_idle / ads_walk / ads_fire).
- **Melee:** idle, draw and both swings follow the right hand of the arms rig's knife clips (`knife_idle`, `knife_hit_01/02`), scaled up 1.25x for long blades and laid over each weapon's own held pose. The lunge, block and deflect are still posed.

Third-person melee still uses the pose tables (`_*_poses`).

### Hands and grips

Every weapon model is built in one **canonical frame**: barrel along −Z, up is +Y, and the origin is the centre of the right fist on the main grip. Each model has these markers:

- **`GripR`**: the main grip. Marker −Z is the direction the knuckles point, and +X is the direction the palm faces. Meta `curl` and `thumb` (0–1) set how closed the fingers are.
- **`GripL`** (optional): the support hand, for example on a foregrip or pump. Without it, the left hand rests at the side.
- **`Muzzle`**: where shots and flashes come from.

`HandIK` (`scripts/hand_ik.gd`) solves both arms onto those markers every frame, then curls the fingers around the grip. It works for both rigs:

- In **third person**, the character holds the weapon on the aim line according to `WeaponData.hold_style` (pistol, rifle, heavy, melee or throwable). The torso twists for two-handed holds.
- In **first person**, IK views (`WeaponModel.ik_rig = "fparms"`) place the weapon at the `Holder` node, and the arms follow it.

Because the hands always come from the markers, a weapon can't end up out of the hands and the fingers can't bend backwards. To fix a hold, move the marker (or the `"grip"` / `"left"` entries in `tools/build_assets.gd`), not the arm bones. The Retro pack guns keep their own authored first-person arm animations.

Built-in animations for IK weapons (draw, fire, reload, swing, throw, chainsaw, charge, block) are keyframes stored on the scene (`default_keys` / `default_tp_keys`). The animation editor shows them and saves your changes on top.

**Adding a weapon:**

1. Make a `WeaponData` resource and set its `behavior` (gun, needler, gravity, grenade, melee, projectile, charge or portal), `alt_attack` (none, chainsaw or block), `hold_style` and `source_game`.
2. Point `view_model` and `world_model` at `WeaponModel` scenes that contain `GripR` / `GripL` / `Muzzle` markers. The easiest way is to add it to `_items()` / `_fiction_items()` and the specs list in `tools/build_assets.gd`, which builds both scenes for you.
3. Add it to the ladder (the `order` list in the builder).

The `projectile` and `charge` behaviors pick their shot with `projectile_kind`: buster, charged, fireball, arrow, beam or bfg. Each kind's speed, gravity, size and piercing are set in `KINDS` in `scripts/projectiles.gd`. A completely new weapon mechanic still needs code in `player.gd`.

## Animations

The third-person animations come from **Set 1 (UAL1/UAL2)**. **Set 2** fills in what Set 1 doesn't have: directional strafes, backpedal, diagonals, sprint strafes, falling and the hand-grip pose. All animations are retargeted onto every character through `SkeletonProfileHumanoid`, and the shared library is built at runtime in `scripts/anim_lib.gd`. The upper body (aim, shoot, reload, sword, throw) is layered over the lower body (locomotion) in an AnimationTree, and a SkeletonModifier aims the spine at the camera pitch.

The first-person animations come from the Retro Weapons Pack's FP arms clips. They were baked into `assets/weapons/fp/*.glb` with `tools/blender/export_fp.py`.

### Game-based first-person animations (`tools/game_anims.gd`)

The fiction guns' first-person draw, fire and reload (plus a few extras) are modelled on the game or film each one comes from. They live in each gun's animation profile (`weapons/anim/<weapon>.tres`) as ordinary keys, so they show up in the Animation Editor and you clean them up there like any other edit. They replace the pack-sampled keys for those actions only; idle, walk, sprint and aiming still come from the arms packs.

| Weapon | Based on | Actions |
|---|---|---|
| M41A Pulse Rifle | Aliens vs. Predator (2010): canted mag swap under the receiver, slap, bolt tug | draw, fire, reload, ADS, mag |
| Zapper | *basic* (Duck Hunt has no on-screen gun): trigger snap; muzzle down, the model's battery slides out of the bottom of the handle and a fresh one goes in | draw, fire, reload, ADS, battery |
| DL-44 | Star Wars Battlefront: overheat vent instead of a reload; Han's hip draw | draw, fire, reload (vent, no prop), ADS |
| Ray Gun | CoD Zombies, after Aubi's "Simple Ray Gun Reload Animation": the barrel in front of the cells drops straight down on its hinge, a little capsule goes into the opening, a flick of the gun snaps it shut | draw, fire, reload, ADS, break + capsule |
| Needler | Halo: rolled over to load a needle cluster; CE / Reach melee swipes with the needles | draw, fire, reload, melee, needle cluster |
| Lancer | Gears of War: tipped right, mag dropped, slapped, charging handle racked (chainsaw unchanged) | draw, fire, reload, mag |
| Proton Pack | Ghostbusters: The Video Game: reload is venting the overheated pack | draw, fire, reload (vent, no prop) |
| Flak Cannon | Unreal Tournament: big shove; the front section is dragged back on its pistons and shoved home, twice, to charge it (reload partly *basic*) | draw, fire, reload, charge |
| AWP | Counter-Strike: cant + bolt after each shot (timed to the bolt sound), mag + bolt reload (scoped aim unchanged) | draw, fire, reload, mag |
| Golden Gun | GoldenEye 007 / the film: the hinged hatch on the back flips open, casing out, one gold round in, hatch shut. No ADS | draw, fire, reload, hatch |
| Railgun | Quake II: hard recoil, slow recovery; *basic* slug-pack swap. No ADS | draw, fire, reload, mag |
| Super Shotgun | DOOM (2016) / Eternal: barrels hinge open, each fired shell pops out and a fresh one goes in (only the ones you fired), flick shut (timed to the open/load/close sounds). No ADS | draw, fire, reload, break (2 shells) |
| Noisy Cricket | Men in Black: the recoil throws the gun and arm up and back | draw, fire |
| Rocket Launcher | Quake II: centre-screen shove. Holds 4: one in the tube, 3 on the side rack. After each shot the rightmost rack rocket feeds into the tube and the rack slides right. The reload loads the model's own rocket into the tube, then onto the rack from the right (*basic*). No ADS | draw, fire, reload, rocket rack |
| BFG 9000 | DOOM: heavy raise and shove (charge unchanged); *basic* cell swap. No ADS | draw, fire, reload, cell |
| Elder Wand | Harry Potter: swish and flick; slides out of the sleeve | draw, fire |
| Gravity Gun | Half-Life 2: rolled-up deploy, hard punt kick | draw, fire |
| Portal Gun | Portal: push-and-settle shot; *basic* raise | draw, fire |
| Mega Buster | Mega Man: arm punches forward on each shot; teleport-in drop as the draw | draw, fire |
| Fire Flower | Super Mario Bros.: pops up with a bounce (throw unchanged) | draw |
| Bow | Minecraft: rises into the hand; trembles at full draw | draw, charge_hold |

*basic* means the source has no such animation, so it's a plain placeholder in that game's spirit. The standard guns (pistol, SMG, rifle, pump) keep the Retro pack's own animations, and the melee weapons keep their posed swings.

- **Aiming (ADS):** the Pulse Rifle, Zapper, DL-44 and Ray Gun now aim down sights (`ads_idle` / `ads_walk` / `ads_fire` keys; `can_aim` and `zoom_fov` in their WeaponData and in `tools/build_assets.gd`). Aiming works for `projectile` guns too now, not just `gun`. The GoldenEye, Quake and DOOM guns don't aim, nor do guns whose right mouse button does something else (Lancer chainsaw, gravity gun, portal gun). To move an aim pose, select the gun's ads_idle in the editor (ADS rest group).
- **Magazines / breaks (`fp_mag`):** each reload has a prop the left hand carries: a magazine, shells, a battery, a cell or a rocket. Events on the reload's timeline say when the old one leaves the gun (`grab`), falls (`drop`), when spent shells or a casing pop out (`eject`), when a fresh one appears in the hand (`new`) and when it goes in (`seat`). The prop is a placeholder box or cylinder in the gun's colour; set `"mesh": "res://..."` to a Mesh or scene to use a real model, and move `slot_pos` / `hand_pos` / the event times in the `.tres`. The gun's own mesh keeps its magazine (the models are one piece), so the prop is the one in the hand. The DL-44 and Proton Pack vent heat instead, so they have no prop.
- **Parts from the model (`fp_parts`):** pieces of a gun's own model can be split off and animated: the Super Shotgun's barrels hinge open, the Golden Gun's back hatch flips open, the Ray Gun's barrel drops on its hinge, the Flak Cannon's front slides back on its pistons. The magazine the hand takes out is the model's own piece where the model has one: the Super Shotgun's two shells, the Zapper's battery and the Lancer's magazine (`"part"` in `fp_mag`). The piece leaves the gun on `grab` / `eject` and is back after `seat`. A part is picked by material (`surfaces`), by a box (`box`, triangle centres) or by whole loose pieces inside a box (`islands`), all in the weapon frame, with a `pivot` it turns around and an optional `parent` part. In the Animation Editor the parts are in the target list as **GUN PART / Barrels** etc. (Weapon parts filter, green squares in the view): select one and key it like a bone. The other guns' models have no separate magazine, so they keep the placeholder prop.
- **Rounds you can see (`fp_ammo_parts`):** parts that show the rounds left, one each. The Quake rocket launcher holds 4 (one in the tube, three on the side rack); the rack rockets disappear as you fire and come back one per `seat` during the reload (`"slots"` gives each its own spot, `"prop_part"` makes the rocket in the hand a copy of the model's rocket). The player passes its ammo to the view model every frame (`WeaponModel.ammo`).
- **Pulse Rifle aim:** the model's tall top would block real sights, so the aim pose holds the rifle low and the sightline runs just over it. Move it in the editor (ads_idle) if you'd rather have it higher.
- **Editing the reload system in the Animation Editor** (first person, fiction guns):
  - **RELOAD (MAG / PARTS)** panel (right side): what the gun loads, its parts, and the reload events (GRAB / DROP / NEW / SEAT / EJECT / HIDE). Add one at the playhead, move the selected one to the playhead, or delete it. The events also show as green marks on the reload timeline: click one to jump there, drag it to retime it.
  - **TARGET list:** **LEFT HAND PATH** keys where the left hand goes during the action you're on (drag the green diamond, or type the point; the first Reach box is 0 = on its grip, 1 = at the point). **RELOAD PROP: SLOT IN THE GUN** / **IN THE HAND** place the prop (for the rocket launcher, select a SEAT event first to move that rocket's slot). **GUN PART / ...** are the pieces split off the model: their rest pose and keys work like bones (the Zapper battery's rest pose is what puts it inside the handle).
  - Everything saves into the gun's profile with the rest, and Undo covers it. Which triangles make up a part (`fp_parts` boxes / surfaces) is still set in the `.tres`.
  - Parts can be `"group"` (a pivot others hang from, like the rocket rack that slides), `"mirror_y"` (adds the missing underside of a part the model only has the top of, so the rack rockets are solid) and `"two_sided"`.
- **Partial reloads:** guns that load round by round only load what you fired. fp_mag `"rounds"` marks where each round's part of the reload starts; with 1 of 4 rockets fired, the reload plays the opening, then jumps straight to the last rocket, and takes that much less time (`WeaponAnimProfile.reload_plan`, used by `player.gd`'s `start_reload`). The rocket launcher and the Super Shotgun (each shell is its own part, `"parts"`) work this way; the pump shotgun already loads shell by shell. Magazine guns still swap the whole magazine.
- **Left hand:** profiles now carry a first-person left-hand path per action (`fp_left`: `{t, pos, w}` in the weapon's own frame, w = how far the hand leaves its grip), so the reloads above have the left hand going to the belt, the magazine, the battery or the breech. It replaces the view's built-in left-hand path for that action; an action whose keys a profile replaces without an `fp_left` entry keeps the left hand on its grip. The editor previews it; edit it in the `.tres` (inspector or text) for now. **RESET ACTION** / **RESET VIEW** clear it too.
- **Re-running:** `godot --headless --path . --script tools/game_anims.gd` only fills in actions a profile doesn't have yet, so it never overwrites your edits. Add `-- --force` to put the generated versions back, and name weapons (`-- --force ray_gun needler`) to limit it.
- **Checking:** `godot --path . tests/gameanim_strip.tscn -- <out dir> 7:reload 15:fire` saves 8 frames of each action from the editor's view (weapon index in the ladder : action).

### Missing animations (in neither set)

- **Rifle / two-handed weapon holds (third person)**: idle, aim, shoot and reload. Rifles, shotguns, SMGs, the needler and the gravity gun all use Set 1's *pistol* clips in third person.
- **Crouch strafing and crouch backward** (Set 1 only has Crouch_Fwd; Set 2 has no crouch). Crouch strafing reuses the forward crouch walk.
- **Crouched upper-body actions**: crouched aim, shoot and reload.
- **Grenade-specific throws**: there is no underhand or lob throw and no "pull pin" clip. Both grenades use UAL2 `OverhandThrow`.
- **Sword lunge**: there is no lunge or dash attack. The lunge plays `Sword_Attack` while the code moves the player.
- **Gravity gun pose**: there are no "holding object / pull / punt" upper-body clips.
- **Melee bash with a gun in hand**: this uses `Melee_Hook` / `Punch_Jab` instead of a rifle-butt strike.
- **Hit reactions by direction**: only `Hit_Chest` exists.
- **First person, for the weapons the Retro pack doesn't cover** (everything after the assault rifle): there are no FP arm clips. These weapons use the IK hold plus simple built-in keyframes (draw, fire kick, reload dip, swings, throw, chainsaw, charge, block). Real clips for reload hand movements, bow draw, Buster charge and lightsaber flourishes would look better.
- **Third-person rifle holds**: there are still no two-handed idle, aim or reload clips. Holds now come from hand IK on the weapon's grips, so they line up, but the body pose is generic.
- **Bow draw, chainsaw rev, lightsaber block (third person)**: there are no character clips for these. The weapon moves with keyframes and the arms follow it through IK.
- **FP SMG ADS**: the pack's SMG ADS clip has the left hand floating off the gun.
- **Swim, climb, ladder, vault and mantle**: none exist (the game doesn't need them yet).

### Other asset notes

- Some albedo textures for the Retro Weapons Pack guns aren't in the pack, so the guns use the materials that came with the FBX.
- The Halo OBJ files' `.mtl` files point at absolute Windows texture paths, so Godot logs harmless "can't open texture" errors on import. The game uses the `.DAE` and `.png` files instead.
- Character textures are found automatically from the `Textures` folder next to `Models`. `Character_Female_01` falls back to `_Female_02`, and `Killer_10_01` falls back to `Killer_10`.

---

## Project layout

```
scripts/
  game.gd            autoload: settings, character catalog, map list, input
  anim_lib.gd        autoload: shared retargeted animation library
  world.gd           match, networking, spawning, damage, FX, map loading
  player.gd          player + bot controller, all weapon behaviours
  character_model.gd third-person character, AnimationTree, weapon socket
  aim_modifier.gd    spine aim SkeletonModifier3D
  weapon_data.gd     WeaponData resource
  weapon_model.gd    view/world model wrapper (animation mapping, muzzle, profile keys)
  weapon_anim_profile.gd  per-weapon animation settings saved by the animation editor
  bone_offset_modifier.gd applies the editor's bone poses (hands, fingers, gun parts) in game
  anim_editor.gd     the animation editor
  props.gd           physics props, gravity-gun holding, explosive barrels
  projectiles.gd     needles, grenades, buster / fireball / arrow / sword beam / BFG (server simulated)
  hand_ik.gd         arm + finger IK onto a weapon's GripR / GripL markers (FP and TP)
  game_hud.gd        per-game HUD skins (Halo, Doom, Minecraft, ...)
  custom_map.gd      builds a map from map.json
  map_transfer.gd    zips and sends custom maps to clients
  map_editor.gd      the map editor
  customize.gd       the locker
  ui_theme.gd        shared Half-Life-style theme (font, windows, menu items)
  options_window.gd  Options window (game, audio, key binds), used by the menu and pause menu
  party.gd           party lobby
  menu.gd, hud.gd
scenes/              menu, customize, map_editor, world, player, props, maps/dust2
weapons/             ladder + WeaponData .tres + view/world model scenes
assets/weapons/      baked FP/TP weapon glbs and prop models
tools/build_assets.gd          regenerates materials, weapon scenes, .tres, scenes
tools/retarget_setup.gd        writes retarget import settings for animation/character files
tools/game_anims.gd            writes the game-based first-person animations into weapons/anim/
tools/blender/                 Blender scripts used to bake the FP animations
```

`tools/build_assets.gd` regenerates the generated scenes and resources. Run it with:

```
godot --headless --path . --script tools/build_assets.gd
```

**Warning:** this overwrites any hand edits you've made to those generated files.

To test one weapon against bots quickly, start a solo match where everyone begins on ladder weapon N (counting from 0):

```
godot --path . -- --autosolo --bots=5 --startlevel=10 --map=res://scenes/maps/dust2.tscn
```

Add `GG_STRIP=swing` (or any action) to the environment to save 12 frames of that first-person action to `/tmp/strip`, which is handy for checking animations.

### Obsolete files (safe to delete)

These are leftovers from the placeholder version and are now empty or unused:

- `weapons/data/01_…` through `16_…` and their old `weapons/models/*` scenes (railgun, ray gun, rocket launcher and so on; none of them are on the ladder)
- `scripts/map_builder.gd`
- `scripts/psx.gd`
- `shaders/psx_lit.gdshader`
- `shaders/psx_post.gdshader`
- `scenes/player/character_placeholder.tscn`
- `shaders/menu_psx.gdshader` (from the rejected PSX menu look)
- the old menu fonts in `assets/fonts/` (everything except `Unifont-Latin.otf` and `Unifont-OFL.txt`), if nothing else of yours uses them
