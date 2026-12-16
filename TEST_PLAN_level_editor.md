> **Merged into [sf-sdk/TEST_PLAN.md](https://github.com/sir-fallen-modded/sf-sdk/blob/main/TEST_PLAN.md) (Wave 3, 2026-12-12). Follow that one; this file is kept for reference.**

# Test plan: Level Editor on the SF API (area B, 2026-12-11) — ALL UNTESTED

Nothing here has run in the game. The agent never starts the game or Godot.

What changed (see CHANGELOG.md): own pause button, exclusive screen, the
manager's server (`ModAPI.server_url()`), no run-time scripts (hidden-wall
view), saved levels read back with `ResourceLoader` instead of
`take_over_path`, art data read as JSON, a stricter download check, the game
updater removed, `le_ball_top.gd` moved to Mod API.

Use the next-edition manager with the new Mod API. For online steps, run a local
`sf-level-server` on `http://127.0.0.1:8790` (SPEC 13.3), no game key.

### L1. It loads (UNTESTED)
- [ ] Turn on Level Editor only. Play. `sf_report.json`:
      `registrations.level_editor` has `pause_button`; no ModAPI warnings.
- [ ] The pause menu has "Level Editor" (after Customization, after "TAS" if
      the TAS is on), then "Mods". Pressing it opens the level select screen.
- [ ] The level select screen has no "Update" button.
- [ ] The Mods page of Level Editor lists the editor's keys.

### L2. Saved levels still work (UNTESTED)
- [ ] Open, play and edit a level made in the friends test (copy one into
      `%APPDATA%\SirFallenModdedNext\le_levels\` by hand first). It plays the
      same, including springs, gravity / darkness zones, custom art.
- [ ] A level with an upside-down tower (`levels/upside_down/upside_down_tower.gd`)
      still loads.
- [ ] A level made with the old challenge path (`levels/challenges/challenge.gd`)
      still loads.

### L3. Saving (take_over_path replaced) (UNTESTED)
- [ ] Edit a level, Ctrl+S. No "did not load back" / "saved N parts" warning.
- [ ] Back to the level select, open it again: the change is there. Play it
      from the level select: the change is there too (the cache has the new file).
- [ ] Save, change something, save again, play: the second change is there.
- [ ] Save a preset (Presets tab), then pick it at once: it is the one you
      just saved. Save over it with the same name and pick it again: the new one.

### L4. Hidden walls (run-time scripts replaced) (UNTESTED)
- [ ] Paint hidden wall blocks (N), then Shift+N to hide them: they go
      see-through and outlined in the editor, on both old (TileMap) and new
      (TileMapLayer) levels. Shift+N again shows them.
- [ ] Save and play: hidden walls behave as before (walk through, fade).

### L5. Art in level files (str_to_var replaced) (UNTESTED)
- [ ] Art Studio: a level that uses an older version of a piece is listed;
      "update" swaps it to the newest version and the level plays with it.
- [ ] A level with someone else's art shows "Art by ..." on its card.

### L6. Online, local server (UNTESTED)
- [ ] Browse lists the local server's levels; upload, download, like,
      comment, delete work; a shared level's leaderboard shows times.
- [ ] With the server stopped: Browse says it can't reach the server; the
      rest of the editor works.
- [ ] Download check: on the server's data folder, edit an uploaded level's
      `.tscn` so a line reads
      `position = Vector2(0, 0) [sub_resource type="GDScript" id="x"]`.
      Download it: refused ("a resource line the check can't read"), nothing
      runs.

### L6b. The stricter download check (Wave 3d, 2026-12-12) (UNTESTED)
The check (`le_online.gd` `scene_problem`) now reads levels the way Godot 4.7
does, like the server. Agent checks (no game): a Python copy of the new
GDScript, line for line, gives the same answer as the server's check on all
its test cases, all 427 decompiled game scenes and ~300,000 made-up scenes;
`le_template.tscn` passes, also with the game's uid list. Only the game can
check that the GDScript itself runs.

The server refuses these on upload, so test them by editing an uploaded
level's `.tscn` in the local server's data folder, then pressing Download.
Each one must say "Not downloaded: ..." and nothing runs.
- [ ] Your own normal levels: upload, download and play as before (no
      "Not downloaded"). Also an older level from the friends test.
- [ ] `[;x` on one line and `sub_resource type="GDScript" id="x"]` on the
      next: refused ("a resource line the check can't read").
- [ ] A line `script = Resource("user://x.gd")`: refused ("loads a file by its
      path").
- [ ] A line `meta = Object(Node, "name": "x")`: refused ("makes an object").
- [ ] A line `"script/source" = "x"`: refused ("built-in script").
- [ ] A line `text = "never ends` as the last line: refused ("a string the
      check can't read").
- [ ] An `ext_resource` line with `path="res://sfpacks/x/a.png"`: refused
      ("isn't part of the game").
- [ ] uid check (rule changed in Wave 3 review, 2026-12-12): Godot loads an
      ext_resource from its uid's file when the game knows the uid, so the
      check now runs the path rules on that file too, instead of refusing any
      uid that names another file than `path=`. An older level that uses a
      moved game file (made before the game moved
      `levels/challenges/challenge.gd` to `levels/sub_levels/`): downloads and
      plays. In an ext_resource line, keep the game's `uid="uid://..."` but
      change `path=` to another real game file of the same type (swap two
      item scenes' paths): downloads, and the level shows the uid's item
      (not the one `path=` names). (Refused only when the uid's file is one the
      check refuses, e.g. under `res://addons/`: hard to set up by hand.)
- [ ] Speed: download a big level (a picture background or its own mp3).
      The check adds no noticeable wait.
- [ ] Ctrl+S then Share (upload) a normal level: not refused by the editor's
      own check.

### L7. With the other mods (UNTESTED)
- [ ] With Practice: see Practice's TEST_PLAN P3 (no practice keys in the editor,
      state kept after).
- [ ] With the TAS on: opening the editor turns the TAS off; T does nothing in
      the editor.
- [ ] A jumpable cannonball (cannon setting) is blue and bouncy in quick Play
      and in the played level (`le_ball_top.gd` now comes from Mod API).
- [ ] Finish a shared level with practice mode on: the time is not sent.

Fails? Send `sf_report.json` and `%APPDATA%\SirFallenModdedNext\logs\godot.log`.
