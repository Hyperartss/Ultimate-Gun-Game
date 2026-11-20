# Ultimate Gun Game

A COD-style **Gun Game** for **Godot 4.7** (GL Compatibility renderer): ENet multiplayer (LAN or internet), optional bots, character customization, a custom-map editor and a weapon ladder that starts with normal guns and ramps up to iconic weapons from fiction.

Open `project.godot`, let the first import finish (the character FBXs take a while), and press **F5**.

The PS1 resolution and stretch effect is gone. The game now renders at native resolution (1920x1080 base, `canvas_items`/`expand` stretch). Materials are plain `StandardMaterial3D`, so you can drop PSX textures and shaders onto them yourself.

---

## Controls

| Key | Action |
|---|---|
| WASD | Move |
| Shift | Sprint |
| Ctrl / C | Crouch |
| Space | Jump |
| LMB | Fire / attack / gravity-gun punt / throw grenade |
| RMB | Aim down sights / gravity-gun pick up and drop |
| R | Reload |
| V / F | Quick melee (a bash kill with the final weapon *demotes* the victim) |
| Tab | Scoreboard |
| Esc | Pause (mouse sensitivity, FOV, leave) |

## Rules

You get one kill per weapon level. Killing with the last weapon wins the match. A melee kill on another player demotes them one level ("humiliation"), as in COD.

---

## Main menu

- **Play Offline (Bots)**: solo against bots.
- **Host Game / Join Game**: port 7777 by default. Forward UDP 7777 to play over the internet.
- **Bots / Bot skill / Map**: the map list includes your custom maps.
- **Customize**: character select.
- **Map Editor**: build your own maps.

## Customization

The Customize screen lists every rigged character in `myassets/character/thirdperson/Models/Rig`, filterable by Male, Female, or Killers & Monsters, with a live 3D preview.

- **You**: pick your character, or use Random.
- **Bots**: each slot has its own name, character (or Random) and skill (or the menu default). The first *N* slots are used, where *N* is the bot count.
- **Randomize all bots**: rolls a random character for every bot slot.
- Settings save to `user://settings.cfg`. In multiplayer, everyone sees each other's chosen characters.

Characters are listed in `characters/catalog.json`. Add an entry there to add a new model. Any humanoid FBX or glTF works if you set its import to *Retarget → BoneMap = SkeletonProfileHumanoid*, as the existing ones are.

## Map editor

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
- **Rest pose**: moves, rotates or scales the weapon for every action in that view. Use it to line a weapon up in the hand or on screen.
- **Rest pose groups**: the **REST POSE GROUP** dropdown at the top left picks which group the rest-pose fields edit - **Default** plus ADS / Reload / Melee in first person, and Aim / Reload / Melee / Throw in third person. The group follows the action you select, and a group pose is layered entry by entry over Default, so one fix (weapon offset, hand, fingers) covers every animation in that group, ADS included.
- **Keys**: position and rotation offsets on the timeline, layered on top of the clip. They blend smoothly from key to key. An action with keys but no clip still plays, so you can animate weapons that came without animations (the needler reload, gravity gun fire, grenade throws).
- **Target**: edit the **whole weapon**, or pick any **bone**:
  - In first person: both hands, every finger joint, and the arms, plus the gun's moving parts (slide, magazine, hammer, trigger).
  - In third person: the character's whole body (hands, fingers, arms, spine, head) plus the held weapon's parts.
  - Click a bone dot in the view to select that bone, or use the list. The dropdown filters to Left side, Right side or Weapon parts, and the search box finds bones by name. Bones you've changed show a dot (•) in the list.
  - Bone edits work the same way as the weapon: set them on the **Rest pose** (applies to every action, e.g. fixing a grip) or as **Keys** on the timeline (e.g. curling fingers, slide recoil, the off hand reaching for a magazine).
  - Each target only blends between the keys that contain it, so keying a finger doesn't disturb the weapon's keys.
- **Editing:**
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

| # | Weapon | Source | How it works |
|---|---|---|---|
| 1 | Pistol | Retro pack | Semi-auto hitscan, ADS |
| 2 | SMG | Retro pack | Full-auto hitscan, ADS |
| 3 | Pump Shotgun | Retro pack | 9 pellets, shell-by-shell reload you can interrupt by firing |
| 4 | Assault Rifle | Retro pack | Full-auto, ADS zoom |
| 5 | **Needler** | Halo | Fires homing pink needles that track a locked target (the crosshair changes when locked). **7 needles stuck in one target within 2.5s → supercombine explosion.** Shots are projectiles, not hitscan. |
| 6 | **Gravity Gun** | Half-Life 2 | **RMB** pulls a physics prop to you and holds it; RMB again drops it. **LMB** launches the held prop, or punts a nearby prop or player. Launched props kill on impact and the thrower gets the kill. Explosive barrels blow up when they hit something. It does no damage on its own. |
| 7 | **Frag Grenade** | Halo | Thrown in an arc. It bounces, and its fuse starts on first impact. You carry 2, and they regenerate. |
| 8 | **Plasma Grenade** | Halo | Sticks to players and walls, then detonates after a fuse. Sticking someone credits you with the kill. |
| 9 | **Crowbar** | Half-Life | Fast melee swing |
| 10 | **Energy Sword** | Halo | One-hit kill with a **lunge** of about 6 m toward a target in front of you. Each lunge drains **battery (10%)**. At 0% battery it can no longer lunge, but still swings at short range. |

**Adding a weapon:**

1. Make a `WeaponData` resource and set its `behavior` (gun, needler, gravity, grenade or melee).
2. Point `view_model` and `world_model` at scenes that use `WeaponModel`.
3. Add it to the ladder.

`WeaponModel` maps logical actions (fire, reload, ads_in, draw, melee, and so on) to your AnimationPlayer's clip names through `anim_map`. A new weapon *type*, such as a portal gun, needs a new `behavior` in `player.gd`.

## Animations

The third-person animations come from **Set 1 (UAL1/UAL2)**. **Set 2** fills in what Set 1 doesn't have: directional strafes, backpedal, diagonals, sprint strafes, falling and the hand-grip pose. All animations are retargeted onto every character through `SkeletonProfileHumanoid`, and the shared library is built at runtime in `scripts/anim_lib.gd`. The upper body (aim, shoot, reload, sword, throw) is layered over the lower body (locomotion) in an AnimationTree, and a SkeletonModifier aims the spine at the camera pitch.

The first-person animations come from the Retro Weapons Pack's FP arms clips. They were baked into `assets/weapons/fp/*.glb` with `tools/blender/export_fp.py`.

### Missing animations (in neither set)

- **Rifle / two-handed weapon holds (third person)**: idle, aim, shoot and reload. Rifles, shotguns, SMGs, the needler and the gravity gun all use Set 1's *pistol* clips in third person.
- **Crouch strafing and crouch backward** (Set 1 only has Crouch_Fwd; Set 2 has no crouch). Crouch strafing reuses the forward crouch walk.
- **Crouched upper-body actions**: crouched aim, shoot and reload.
- **Grenade-specific throws**: there is no underhand or lob throw and no "pull pin" clip. Both grenades use UAL2 `OverhandThrow`.
- **Sword lunge**: there is no lunge or dash attack. The lunge plays `Sword_Attack` while the code moves the player.
- **Gravity gun pose**: there are no "holding object / pull / punt" upper-body clips.
- **Melee bash with a gun in hand**: this uses `Melee_Hook` / `Punch_Jab` instead of a rifle-butt strike.
- **Hit reactions by direction**: only `Hit_Chest` exists.
- **First person, for the weapons the Retro pack doesn't cover**: the needler, gravity gun, frag and plasma grenades, crowbar and energy sword have no FP clips of their own. The needler borrows the SMG arm animations, and the gravity gun borrows the rifle's. The grenades, crowbar and sword use the arms pack's generic throw and melee clips.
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
  projectiles.gd     needles, frag and plasma grenades (server simulated)
  custom_map.gd      builds a map from map.json
  map_transfer.gd    zips and sends custom maps to clients
  map_editor.gd      the map editor
  customize.gd       the customization screen
  menu.gd, hud.gd
scenes/              menu, customize, map_editor, world, player, props, maps/test_yard
weapons/             ladder + WeaponData .tres + view/world model scenes
assets/weapons/      baked FP/TP weapon glbs and prop models
tools/build_assets.gd          regenerates materials, weapon scenes, .tres, scenes, test map
tools/retarget_setup.gd        writes retarget import settings for animation/character files
tools/blender/                 Blender scripts used to bake the FP animations
```

`tools/build_assets.gd` regenerates the generated scenes and resources. Run it with:

```
godot --headless --path . --script tools/build_assets.gd
```

**Warning:** this overwrites any hand edits you've made to those generated files.

### Obsolete files (safe to delete)

These are leftovers from the placeholder version and are now empty or unused:

- `weapons/data/01_…` through `16_…`
- `scripts/map_builder.gd`
- `scripts/psx.gd`
- `shaders/psx_lit.gdshader`
- `shaders/psx_post.gdshader`
- `scenes/player/character_placeholder.tscn`
- the old weapon model scenes under `weapons/models/`
