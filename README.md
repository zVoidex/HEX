# HEX — Universal Roblox Game Dumper

![Luau](https://img.shields.io/badge/Luau-00e5ff?style=flat-square)
![Delta](https://img.shields.io/badge/Executor-Delta%20%7C%20Synapse%20%7C%20Krnl-00e5ff?style=flat-square)
![License](https://img.shields.io/badge/License-MIT-blue?style=flat-square)

Walk any game. Dump every script, remote, attribute, GUI, asset and string the client can see — into organized folders, with a live progress panel.

---

### Loader

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/zVoidex/HEX/main/main.lua"))()


UniversalDump/
└── <GameName>_<PlaceId>_<timestamp>/
    ├── scripts/       — Script, LocalScript, ModuleScript sources
    ├── remotes/       — remotes.txt, remotes.lua, payloads.log
    ├── instances/     — full tree, attributes.txt, values.txt
    ├── gui/           — every GuiObject: class, path, visible, text
    ├── assets/        — SoundId, Texture, Image, MeshId, AnimationId
    ├── strings/       — string constants + URLs from readable scripts
    └── meta/          — summary.txt, summary.lua
