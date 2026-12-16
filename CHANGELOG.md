# Level Editor

## 1.0.0
- Levels made with the 0.3 editors (the friends test) play without the "Different editor version" warning.
- Runs as a mod in the Steam copy of Sir Fallen (through the Sir Fallen Mod Manager) instead of a separate copy of the game.
- Updates come from the mod manager; the built-in updater is off.
- Leaderboards of your own levels are kept on this PC; shared levels' boards stay on the level server. A run with the TAS, practice or teleport mode on at any point is never sent.
- Public version (still 1.0.0): manifest 2, on the SF API.
  - Adds its own "Level Editor" pause button (`ModAPI.add_pause_button`).
  - While the editor is open it is an exclusive screen
    (`ModAPI.begin_exclusive`): Practice and the TAS stand down their keys.
    It no longer switches Practice off itself.
  - Talks to the manager's level server (`ModAPI.server_url()`) instead of a
    built-in address, so the test edition uses a local server.
  - No code made at run time: the hidden-wall view scripts are real files
    (`le_hide_map.gd`, `le_hide_layer.gd`); a saved level or preset is read
    back with `ResourceLoader` (cache replace) instead of `take_over_path`;
    art data in level files is read as JSON instead of `str_to_var`.
  - The download check (`scene_problem`) is the level server's stricter check,
    plus: a resource tag after other text on a line, `script/source` anywhere,
    and references to mods' own files (`res://sfmods/`) are refused.
  - The download and upload check now reads a level the way Godot 4.7 does,
    like the level server's new check (step for step). It also refuses:
    a resource tag after a comment or control characters (`[;x` and the tag
    name on the next line), `Resource("path")` and `Object(Type, ...)` outside
    strings, `script/source` written with escapes or spaces, strings that never
    end, NUL characters, and files in any `res://` top folder starting with
    `sf` (mods, resource packs and the mod loader). Only this copy of the game
    can do two checks: the file must exist, and for an `ext_resource` whose
    `uid=` the game knows, the uid's file (the one Godot loads) gets the same
    path checks as `path=`. A uid naming another game file than `path=` is
    fine: levels saved before the game moved a file have that.
  - The old game updater (`le_update.gd`, its Update button) is gone: the mod
    manager keeps the mod up to date.
  - `items/le_ball_top.gd` (the jumpable cannonball's top) moved to Mod API, whose
    cannonball code loads it.
  - The main editor keys are on the mod's Mods page.
  - `sync.json` (the friends-test copy rules from the level editor fork) is
    gone: this repo is the source now. It is in the git history.
  - `scan_allow.json` proposes the two HTTP allow entries (level server).
  - Shared levels may only have the kinds of object the game's levels and
    the editor use (HTTPRequest, AnimationPlayer and the like are refused,
    same list as the level server), and their node lines must be plain.
