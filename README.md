# Level Editor

Build your own Sir Fallen levels, play them, and share them online.

A mod for the [Sir Fallen Mod Manager](https://github.com/sir-fallen-modded/sf-mod-manager/blob/main/README.md).
Repo: https://github.com/sir-fallen-modded/sir-fallen-level-editor

## What it does

- Pick **Level Editor** in the pause menu. That opens the level select screen:
  start a new level, edit one of yours, or browse and play levels other players
  have shared.
- Shared levels have likes, comments and their own leaderboards, on the level
  server (sf-level-server).
- Leaderboards of your own levels are kept on your PC.
- In the manager, this mod's settings have **Import levels from the standalone
  Level Editor**: your levels, downloaded levels, custom art, TAS movies and
  level-server name come over.

Keys: the main ones are on the mod's page in the pause menu's **Mods** pages;
the full list is under **Controls** inside the editor.

## Online

- Browse, uploads, likes, comments and shared-level boards talk to the level
  server the manager uses (`ModAPI.server_url()`, from the launch file): the
  live server for the released manager, a local `sf-level-server` for the
  `next` edition. No server = online features are off.
- Levels are Godot scenes. The server refuses any level that carries code, and
  the game checks every downloaded level again.
- A run with the TAS, practice or teleport mode on at any point is never sent.

## Requirements

- Sir Fallen on Steam, run through the Sir Fallen Mod Manager.
- Sir Fallen Mod API 1.0.0 or newer (built into the manager). Some of the level
  editor's game-script changes live in Mod API, because saved levels depend on
  them.
- An internet connection for Browse and sharing.

## Build and test

From `../../sf-sdk` (see its README for setup):

```powershell
.\sfmod.ps1 check level_editor
.\sfmod.ps1 build level_editor      # dist\level_editor-1.0.0.zip
```

To try a change in the game, add this folder in the manager with **Add mod
folder**. Modded play has its own save (see "Testing in the game safely" in
[sf-sdk/CONTRIBUTING.md](https://github.com/sir-fallen-modded/sf-sdk/blob/main/CONTRIBUTING.md)). For online features,
run a local `sf-level-server`.

This repo is the source of the mod: change the files here. (In the friends
test they were copied from Frogorian's level editor fork with `sfmod sync`; that
`sync.json` is gone, it is in the git history.)

## Status

- On the SF API (manifest 2, sf_api 2): its pause button, the exclusive
  screen while the editor is open, and the level boards.
- The scanner finds nothing it never allows any more: the hidden-wall view
  scripts are real files, saved levels are read back with `ResourceLoader`
  instead of `take_over_path`, art data is read as JSON, and the old game
  updater is gone. `scan_allow.json` proposes the two HTTP entries (the level
  server) for review.
- Not yet tested in the game: see [TEST_PLAN_level_editor.md](TEST_PLAN_level_editor.md).
- Version stays `1.0.0` until the public release.

## Contributing and rules

[CONTRIBUTING.md](CONTRIBUTING.md). Every listed mod follows the
[mod rules](https://github.com/sir-fallen-modded/sf-mod-manager/blob/main/index/MOD_RULES.md).

## Licence

MIT. See [LICENSE](LICENSE).
