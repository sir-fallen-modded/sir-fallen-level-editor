# Level Editor

Build your own Sir Fallen levels, play them, and share them online.

A mod for the [Sir Fallen Mod Manager](../../sf-mod-manager/README.md).
Repo: `https://github.com/<org>/level_editor` (TODO: org name).

## What it does

- Pick **Level Editor** in the pause menu. That opens the level select screen:
  start a new level, edit one of yours, or browse and play levels other players
  have shared.
- Shared levels have likes, comments and their own leaderboards, on the level
  server ([sf-level-server](../../sf-level-server/README.md)).
- Leaderboards of your own levels are kept on your PC.
- In the manager, this mod's settings have **Import levels from the standalone
  Level Editor**: your levels, downloaded levels, custom art, TAS movies and
  level-server name come over.

Keys: the manifest's help page doesn't list the editor's keys yet (TODO).

## Online

- Browse, uploads, likes, comments and shared-level boards talk to the level
  server. The address is in `res/level_editor/le_online.gd` (`SERVER`), the same
  one the released manager uses (also in the `next` edition: TODO, it doesn't
  follow the manager's local server yet).
- Levels are Godot scenes. The server refuses any level that carries code, and
  the game checks every downloaded level again.
- A run with the TAS, practice or teleport mode on at any point is never sent.

## Requirements

- Sir Fallen on Steam, run through the Sir Fallen Mod Manager.
- Sir Fallen Core 1.0.0 or newer (built into the manager). Some of the level
  editor's game-script changes live in Core, because saved levels depend on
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
[sf-sdk/CONTRIBUTING.md](../../sf-sdk/CONTRIBUTING.md)). For online features,
run a local `sf-level-server`.

Most files come from Frogorian's level editor fork (`sfmod sync level_editor`,
`sync.json`). Change them there, or tell Frogorian, or `sync` will overwrite your
change.

## Status

- Moving to the SF API (sf_api 2) for the public version.
- Before it can be listed, a few things the scanner never allows must change:
  making a script at run time (`GDScript.new`), `take_over_path`, `str_to_var`,
  and the old built-in game updater (`le_update.gd`). See "Proposed allow
  entries" in [sf-mods-index/REVIEWING.md](../../sf-mods-index/REVIEWING.md).
- Version stays `1.0.0` until the public release.

## Contributing and rules

[CONTRIBUTING.md](CONTRIBUTING.md). Every listed mod follows the
[mod rules](../../sf-mods-index/MOD_RULES.md).

## Licence

MIT. See [LICENSE](LICENSE).
