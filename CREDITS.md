# Credits

XI: Forever Offline is an unofficial, non-commercial fan project. It is not affiliated with or endorsed by Square Enix.

## Square Enix
FINAL FANTASY is a registered trademark of Square Enix Holdings Co., Ltd.
FINAL FANTASY XI © SQUARE ENIX CO., LTD. All rights reserved.

The official illustrations in `art-src/`, the launcher pictures built from them in `assets/ui/` and `assets/press/`,
and the item icons in `assets/item-icons/` are Square Enix material, used in tribute and credited here. They are not
covered by this project's license. If Square Enix asks for any of it to be removed, it will be.

The "XI: Forever Offline" wordmark is our own lettering and contains no Square Enix artwork.

Tetra Master, its cards, characters and the Quad Mist music come from FINAL FANTASY IX, FINAL FANTASY X and the
PlayOnline Tetra Master game, (c) SQUARE ENIX CO., LTD. They are used in tribute, as above.

## Server
- [Phoenix](https://github.com/phoenixffxi/Phoenix), with its xiloader and Era-DATs: the 75-era server this project is built on (GPL v3).
- [LandSandBoat](https://github.com/LandSandBoat/server): the FFXI server emulator Phoenix is based on (GPL v3).
- [AirSkyBoat](https://github.com/AirSkyBoat/AirSkyBoat): the Starlight Celebration's Smilebringer activities (presents, greetings, Goblin Merrymakers, Boot Camp, token and vendor moogles) and the Goblin routes and Jeuno decorations, ported into modules/custom/lua/starlight_smilebringers.lua (GPL v3).

## Launcher
- [LocalXI](https://github.com/seamuswilkie31-dev/LocalXI) by seamuswilkie31-dev: the controller setup (OPTIONS > Controller, launcher_gamepad.py) is ported from its Gamepad.cs (GPL v3).

## Android app
- [XI on Anything](https://github.com/ff-on-anything/xi-on-anything) by its contributors (MIT): the game itself on Android. The Android TEST app (XIFO Hub, `android/`) is built on GitHub from its source at a pinned commit, with our Hub pages in front. None of its code is copied into this repository. Its license and those of the libraries it builds (SDL, Mbed TLS, LuaJIT, Dear ImGui, glslang and others) travel with the app, under About and licenses.
- The Hub pages are drawn in the XIFO app's Dark Fantasy look (`android/game/java/com/xiforever/game/Look.java`): the Cinzel font by Natanael Gama and the Selawik font by Microsoft Corporation from `art-src/fonts` (SIL Open Font License, shown in the app with the other licenses), the launcher's mode shields and Hub banner, and the XIFO app's moonlit vista as the backdrop (`android/game/art`, from the app's `assets/art/vista_moon.png`).
- Add-ons on Android run on XI on Anything's own add-on host, which reads Ashita v4 Lua add-ons as they are. This project's add-ons from `addons-src` travel in the app, by the people credited for them in this file. [Ashita v4](https://github.com/AshitaXI/Ashita-v4beta)'s Lua libraries and bundled add-ons, by atom0s and the Ashita team and contributors (GPL v3), are not in the app or in this repository: as on a PC, the app downloads them from Ashita's own repository at one commit, and keeps Ashita's license files beside them on the phone.

## Squad chat
- [Squad Chatter](https://github.com/35MillInteractive/squad-chatter) by Eric Tapia / 35 Mill Interactive (MIT): the squad chat's topic order (your own story, your mission, the zone, a mate's interests), the rule that mates never talk about a mission you have not reached, the present-or-away rule, and the 75-era mission names (squad-chat/talekeeper.py, squad-chat/data/story_names.json) come from it.

## Downloaded at install, not included here
Each comes from its official release page and keeps its own license.

| Tool | Author | License |
|---|---|---|
| [Ashita v4](https://github.com/AshitaXI/Ashita-v4beta) and its bundled addons and plugins | atom0s and the Ashita team and contributors | GPL v3 |
| [XIUI](https://github.com/tirem/XIUI) | Team XIUI | GPL v3 |
| [XIUIplus](https://github.com/Team-XIUI/XIUIplus) | Team XIUI+ | see its release page |
| [AutoBot](https://github.com/Buckfutt/AutoBot-Ashita) | K0D3R | MIT |
| [mobdb](https://github.com/ThornyFFXI/mobdb) | Thorny | MIT |
| Journal ([Nexus Mods, FFXI mod 44](https://www.nexusmods.com/finalfantasy11/mods/44)) | Kxteel | MIT |
| [Chains](https://github.com/NerfOnline/Chains) | Sippius, Ivaar and NerfOnline | see its release page |
| [XISpeaks](https://github.com/lord-daeloth/XISpeaks) (optional download, NPC voices) | lord-daeloth | GPL v3; each voice has its own terms (VOICE-LICENSES.md in the download) |
| [Nameplate](https://github.com/Shirk/Nameplate) | Shirk (HealsCodes) / BunnyBox Productions | GPL v3 (0.60 build ships with the kit, unchanged; source at the link) |
| [XIPivot](https://github.com/HealsCodes/XIPivot) | Renee Koecher (HealsCodes) | BSD 3-Clause |
| [Cadence](https://github.com/KiplingFFXI/cadence) | KiplingFFXI | GPL v3 |
| [Checkmate](https://github.com/KiplingFFXI/checkmate) | KiplingFFXI | GPL v3 |
| [Momentum](https://github.com/KiplingFFXI/momentum) | KiplingFFXI | GPL v3 |
| [tCrossBar](https://github.com/ThornyFFXI/tCrossBar) (add-on download, unchanged) | Thorny | MIT |
| [Auctioneer](https://github.com/loonsies/auctioneer) (add-on download, unchanged) | loonsies | see its release page |
| [XI Forever Character Editor](https://github.com/NaturalGhast/xif-char-editor) (app download, unchanged; its in-game /xifedit add-on installs from the app) | NaturalGhast | MIT |
| [VanaCore](https://github.com/CatsAndBoats/VanaCore) (Downloads page, unchanged, Windows; an optional game client the launcher can start in place of Ashita, off unless the player switches it on; `launcher_vanacore.py` sets it up from the Ashita install) | Vekien and Carver (CatsAndBoats) | GPL-3.0-or-later; its DLSS and FSR files keep NVIDIA's and AMD's licenses |
| [vana-client-xifo](https://gitlab.com/pplude/vana-client-xifo), a fork of vana-client (Downloads page, its own release; an optional game client the launcher can start in place of Ashita, off unless the player switches it on; `launcher_vana.py`) | the vana-client project and pplude | MIT |
| [Port](https://github.com/wildcabbagepatch/FFXIPort) (the travel window, /port; ships in `addons-src/Port`, its server module with the server; its map view follows the idea of corneliaXi's [xtalmaps](https://github.com/corneliaXi/xtalmaps), GPL v3) | wildthing | GPL v3 |
| [VanaFish](https://github.com/VanaDreams/vanadreams-launcher/tree/main/addons/vanafish) (add-on download, unchanged) | VanaDreams | used with the authors' permission |
| [VanaCam](https://github.com/VanaDreams/vanadreams-launcher/tree/main/addons/vanacam) (add-on download, unchanged; its camera core is XICamera's, BSD) | VanaDreams | used with the authors' permission |
| [charcapture](https://github.com/VanaDreams/vanadreams-launcher/tree/main/addons/charcapture) (downloaded into the other game's Ashita by the Characters page; `char_import.py` reads its snapshots) | VanaDreams | used with the authors' permission |
| [xiloader (Phoenix)](https://github.com/phoenixffxi/xiloader) | Phoenix / LandSandBoat | GPL v3 |
| Gambatte (libretro core, used by Crystal Boy) | the Gambatte and libretro authors | GPL v2 |
| dgVoodoo | Dege | see its site |
| ReShade | crosire and contributors | see its site |
| [FFXI-DLSS5-Clarity](https://github.com/OpMoonRise2/FFXI-DLSS5-Clarity) (DLSS 5 page download, unchanged; its bundled tools keep their own licenses. On Windows the two NVIDIA DLLs are the player's own; on Linux the launcher downloads them, see the next rows) | OpMoonRise2 | MIT (OptiScaler settings: GPL v3) |
| [DLSS5-Feeder](https://github.com/jlrouzies-fr/DLSS5-Feeder) 1.17.0 (Linux: downloaded as built by [Hurami89/DLSS5-Feeder](https://github.com/Hurami89/DLSS5-Feeder), with its pull request 162 for Wine, a fix to it, and a helper restart that can be asked for from outside) | Jean-Laurent Rouzies | MIT |
| `nvngx_dlss.dll` (Linux: downloaded from [NVIDIA/DLSS](https://github.com/NVIDIA/DLSS)) and `nvngx_dlssnr.dll` (Linux: downloaded from [RankFTW/rhi-repo](https://github.com/RankFTW/rhi-repo), a third-party host; RTX 20/30/40 cards get its modified build) | NVIDIA | NVIDIA's license; never part of our downloads |
| `d3dcompiler_47.dll` (Linux, DLSS 5 only: taken from Microsoft's Windows SDK download into the game's Proton prefix) | Microsoft | Microsoft's redistributable terms |
| [Ollama](https://ollama.com) and the chosen AI model (optional) | Ollama; the model's authors | their own terms |

## Our own work
The launcher, tools, server modules (squad, bots, crowds, caskets, era experience, Crystal Boy questline and others)
and the Gambits, GambitsV2, Crystal Boy, followme, servermenu and squadpanel addons were written for this project.
Gambits began as the TitanGambits engine and was brought here by its author.
The squadpass addon (2026-12-03) is ours too. It puts on your squad mates the same "does not hold you up" mark that
atom0s' casper addon (bundled with Ashita) puts on players, and what the game does when you run into someone was read
from the notes of the [vana-client](https://github.com/lenonk/vana-client) project.

## Music

- **PlayOffline Viewer (Instrumental)** by JO (jnull), for the PlayOffline Viewer launcher theme.
- **Windurst Theme** by **Kaza**, the Windurst theme's song (`assets/press/windurst_theme.mp3`). Not a J-NULL × NOX song
  (JØ, 2026-12-03). Hurami's recollection, to be confirmed with Kaza.
All of the launcher's music was made for XI: Forever Offline by **JØ (jnull)**, our Head of Music.
- "A Place to Return": the launcher's opening theme (`assets/press/default.mp3`).
- "Beyond the Veil": the 8-Bit theme's song (`assets/press/beyond_the_veil.mp3`).
- "TOMORROW.EXE": the Aero theme's song (`assets/press/tomorrow_exe.mp3`), by JØ with **Nox** (her voice, with JØ's).
- "Roots": the Chronicle theme's song (`assets/press/chronicle_roots.mp3`).
- "No Signal, All Vibes": the Vaporwave theme's song.
- The Vaporwave theme's opener: a short piece that plays the first time the launcher opens, before "No Signal, All Vibes"
  takes over.
- "From This Day, Together": the Vows of Vana'diel theme's song (`assets/press/vows_from_this_day_together.mp3`).
- "Plume de Chocobo (Les Ailes de l'Envol)": the Plume de Chocobo theme's song (`assets/press/plume_de_chocobo.mp3`) and
  VanaSync's mount theme, by JØ with **Nox**.
- "Straight Outta Vana'diel" by **J-NULL × NOX**: track 01 of the VSR (VanaSync Radio) album, the song of the three VSR
  launcher themes offered while the vanasync add-on is on and in VanaSync (`assets/press/vsr_straight_outta_vanadiel.mp3`).
- "Chocobo Drift" by **J-NULL × NOX**: track 02 of the VSR album, in VanaSync.
- "Chocobo Drift (Instrumental Remix)": J-NULL × NOX's own remix, the song of the VSR Remix launcher theme, for everyone
  (`assets/press/vsr_chocobo_drift_instrumental_remix.mp3`). The VSR banners are J-NULL's own artwork.

- **VanaSync** (`vanasync/`, the add-on `vanasync`): JØ's battle music player, **VanaSync by JØ × NOX**, with his
  battle themes "Against the Odds" (Solo), "Beyond the Veil" (Party) and "The March of Many" (Alliance).
  VanaSync 0.3.0, *Melodies of Forever* (J-NULL & NOX): "Just One More Cast" (fishing), "Beyond the Next Hill"
  (Ventures), and "Plume de Chocobo (Les Ailes de l'Envol)" and "Plume de Chocobo" (riding).
  VanaSync 0.6.0: the Crystal Resonance, Crayon NOX and VSR looks, sound profiles and battle timing, from J's handoffs;
  Crayon NOX after J's NOX drawings. All of VanaSync's pictures are drawn in code for it, except the VSR banners (J's).

The songs were made with Suno. `assets/press/music.json` holds the same list for the launcher: OPTIONS > Theme names the
song that plays and who made it.

## Contributors
- **Levi Masterson ([levmast](https://github.com/levmast))**: the game switch fix for installs made with Square Enix's
  official installer (Windows Installer descriptors lifted while the game runs, so the copy's DLLs load).
- **[wildcabbagepatch](https://github.com/wildcabbagepatch)**: GambitsV2, the in-game Squad Rule Set editor, and its
  server side (squad Rule Sets, job ability rules for squad mates, the `!gsq` command).
- **JØ (jnull)**, Head of Music: all of the launcher's music (see Music, above), and *Living Vana'diel, Writing
  Contribution #001* (with Nox): squad mate lines for the four voices, three squad scenes, bot player and linkshell lines
  and town lines for San d'Oria, Bastok, Windurst, Jeuno, Selbina and Mhaura.
- **JØ** with **Nox**: *Writing Contribution #002, "The Grind"* (bot and squad dialogue).
- **UnNamedKiller**: squadtrade (give gear and spell scrolls to the squad from any bag), the squadexp add-on, the Squads
  menu's gear locks and weapon types, and squad gear fixes.
- **K-Andy**: bot players' navigation (shared combat spots, staggered follow formation, smooth movement).
- **Dallan**: the Chocobo Companion (the idea and the follow code, on Phoenix's Chocobo Raising).
- **[kenny-wong](https://github.com/kenny-wong)**: the **World monitor** (`world-monitor/`,
  [xifo-world-monitor](https://github.com/kenny-wong/xifo-world-monitor), GNU GPL v3): the local page of your world (bot
  players, NMs and timers, the server, the local AI, the commands), carried in the kit as his project; shown in the app's
  Wiki > World and in game by our `worldmonitor` add-on.
- **redhairss**: running the game through VanaCore from the launcher's own PLAY button: the set-up the optional
  VanaCore client switch is made from (`launcher_vanacore.py`), with a guide for Windows and Linux.
- **[Zadagast](https://github.com/Zadagast)**: the `discordpresence` add-on (Discord Rich Presence, `/drp`). On Linux
  it reaches the Discord app through the Wine Discord RPC Bridge that GE-Proton puts in the game's prefix.
- **Records of Vana'diel** (a pack of FINAL FANTASY XI characters drawn as 8 / 16-bit sprites): the characters on the
  buttons and the title banner of the launcher's 8-Bit theme (`assets/press/8bit-ui`; the sprites used are in
  `art-src/8bit-sprites`).

## Tetra Master
- **[Nalfey](https://github.com/Nalfey/TetraMaster)**: all the card art, character portraits, board graphics, coin,
  cursor and explosion animations and the sounds in `tetramaster/assets/` (his own redrawn work), and the original
  Tetra Master add-on for FFXI, whose rules our server version follows exactly. Used with his permission.
- **SeraphisXI**: the pictures and card numbers behind the 209 monster cards (251-459) come from their MoogleTactics
  add-on, used with their permission; pixelized to match Nalfey's cards and refitted to Tetra Master's rules.
- Cinzel font: Natanael Gama (SIL Open Font License).
- Kanit font (the lettering on the XIFO banner): Cadson Demak (SIL Open Font License).
- Righteous font (the neon sign on the XIFO banner): Astigmatic (SIL Open Font License).
- DotGothic16 font (the pixel and Japanese lettering on the vaporwave banners): Fontworks (SIL Open Font License).
- Galmuri11 font (the launcher's lettering in the 8-Bit theme; `assets/press/fonts` holds a Latin-only cut of its Regular
  and Bold, with the licence): Lee Minseo (quiple) (SIL Open Font License).
- Selawik font (the lettering on the Aero theme's buttons and banners; `art-src/fonts`, with the licence): Microsoft
  Corporation (SIL Open Font License).
- **Aero theme** pictures (`assets/press/aero-ui`, `assets/press/aero_*__theme-aero.jpg`): drawn in code by
  `art-src/scripts/aero_buttons.py` and `aero_banners.py` around official FINAL FANTASY XI art from the art pack (the 2002
  character designs, the Behemoth concept drawing, and in-game screenshots of Trion, Excenmille and two beaches),
  © SQUARE ENIX. The window frames, taskbar and orb are original drawings in the style of the time, not Microsoft's.
- Cinzel and Cinzel Decorative fonts (the lettering on the Chronicle theme's buttons and banners; `art-src/fonts`, with the
  licences): Natanael Gama (SIL Open Font License). IM FELL English (the italic lines on the Chronicle banners): Igino
  Marini (SIL Open Font License).
- **Chronicle theme** pictures (`assets/press/chronicle-ui`, `assets/press/chronicle_*__theme-chronicle.jpg`): drawn in code
  by `art-src/scripts/chron_buttons.py` and `chron_banners.py` around official FINAL FANTASY XI concept art (the job
  pencil sketches, and the concept paintings of Bahamut, the avatars, Behemoth, Khimaira, the five races, the chocobo
  and a dragon), © SQUARE ENIX. The leather, gold, vellum and lettering are original; the captions are our own words.
- Cherry Swash font (the lettering on the Windurst theme's buttons and banners): Natalia Kasatkina (SIL Open Font
  License). Fondamento (the handwritten lines on the Windurst banners): Astigmatic (SIL Open Font License). Both in
  `art-src/fonts`, with the licences.
- **Windurst theme** pictures (`assets/press/windurst-ui`, `assets/press/windurst_*__theme-windurst.jpg`): drawn in code by
  `art-src/scripts/wind_buttons.py` and `wind_banners.py` around official FINAL FANTASY XI art (the colour concept art of
  Shantotto, Ajido-Marujido, Apururu, the Tarutaru and Mithra, the mages, a Cardian, Mandragora, Dhalmel and Yagudo, and
  the pictures of Kupipi, the Star Onion Brigade, the Starlight Celebration and a Windurst street), © SQUARE ENIX. The
  wood, lacquer, stars and lettering are original; the captions are our own words.

## Starlight Celebration launcher theme

- [Merit’s 2019 Starlight tour](https://kasoukuukan.com/2019/12/22/ff11-seibousai-2019-tree/) on メリ爺のゲーム万歳 supplied the six game screenshots of San d’Oria, Bastok and Windurst. FINAL FANTASY XI © SQUARE ENIX CO., LTD. All Rights Reserved. [Individual images and build notes](art-src/starlight/README.md).
- The courier, music box and nine menu icons are AI-generated pixel illustrations. `art-src/scripts/star_art.py` uses the project’s bitmap lettering, mode shields and crystal renderer, plus Galmuri11 by Lee Minseo (quiple) under the SIL Open Font License.
- **A Starlight to Remember** by **J-NULL × NOX** is the Starlight theme song and is also in VanaSync’s Launcher Themes collection.

## NOX

- **また、ヴァナ・ディールで。｜See You Again in Vana’diel** by **NOX**, created with **J-NULL** for XI Forever Offline.
  The first three songs are **HELLO, FOREVER!**, **おはよう、世界！ (Good Morning, World!)** and **LINK//HEART**.
- NOX and J-NULL supplied the album and song artwork. The optional **HELLO, FOREVER! — NOX** launcher theme
  uses the opening track and its original illustration.

## Crystal Boy mini games

Free Game Boy games shipped with the kit (`crystalboy-games`):
- **Legend of Jueno**, **Legend of Jueno 2**, **Legend of Jueno 3**, **Legend of Jueno 4**: written for this project, included with the author's permission.
- **Dragonland I**, **Dragonland II**, **Dragonland III**, **Dragonland IV**, **Dragonland V**: provided by the project owner, included with the owner's permission. Only their header titles were changed (`DRAGONLAND 1`-`5`) so the addon can tell the five apart.
