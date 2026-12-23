<h1><img src="docs/spacer.png" alt="" width="1" height="112" align="middle">Sir Fallen Level Editor Mod<img src="docs/icon.png" alt="" width="112" align="right"></h1>

Build your own Sir Fallen levels, play them, and share them online.

A mod for the [Sir Fallen Mod Manager](https://github.com/sir-fallen-modded/sf-mod-manager/blob/main/README.md).

## What it does

- Pick **Level Editor** in the pause menu. That opens the level select screen:
  start a new level, edit one of yours, or browse and play levels other players
  have shared.
- Shared levels have likes, comments and their own leaderboards, on the
  project's level server.
- Leaderboards of your own levels are kept on your PC.

## Online

- Browse, uploads, likes, comments and shared-level boards talk to the level
  server the manager uses (`ModAPI.server_url()`, from the launch file). No
  server = online features are off.
- Levels are Godot scenes. The server refuses any level that carries code, and
  the game checks every downloaded level again.
- A run with the TAS, practice or teleport mode on at any point is never sent.

## Requirements

- Sir Fallen on Steam, run through the Sir Fallen Mod Manager.
- Sir Fallen Mod API 1.1.0 or newer (built into the manager). Some of the level
  editor's game-script changes live in Mod API, because saved levels depend on
  them.
- An internet connection for Browse and sharing.

## Build and test

From `../../sf-sdk` (see its README for setup):

```powershell
.\sfmod.ps1 check level_editor
.\sfmod.ps1 build level_editor      # dist\level_editor-1.1.0.zip
```

To try a change in the game, add this folder in the manager with **Add mod
folder**. Modded play uses your real save (see "Testing in the game safely"
in [sf-sdk/CONTRIBUTING.md](https://github.com/sir-fallen-modded/sf-sdk/blob/main/CONTRIBUTING.md)).

This repo is the source of the mod: change the files here. (In the friends
test they were copied from Frogorian's level editor fork with `sfmod sync`; that
`sync.json` is gone, it is in the git history.)

## Contributing and rules

[CONTRIBUTING.md](CONTRIBUTING.md). Every listed mod follows the
[mod rules](https://github.com/sir-fallen-modded/sf-mod-manager/blob/main/index/MOD_RULES.md).

## Licence

MIT. See [LICENSE](LICENSE).
