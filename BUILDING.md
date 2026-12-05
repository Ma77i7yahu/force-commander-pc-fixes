# Building

You don't need any of this to install the mods. It's for anyone who wants to rebuild the installer or port the patches.

## Installer only

`src/PatchData.cs` already holds every patch, so the installer builds with the C# compiler that ships with Windows (.NET Framework 4):

```
cd src
C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe /nologo /target:winexe /optimize /out:ForceCommanderModInstaller.exe /r:System.Windows.Forms.dll /r:System.Drawing.dll Installer.cs PatchData.cs
```

## Regenerating the patches

`src/build.cmd <folder>` runs `gen.py` first, which rebuilds `PatchData.cs` and `PATCHES.txt` from a folder laid out like the game's `Resource` folder, holding the tested files (every option on) plus the untouched originals under the installer's backup names (`focom_original.exe`, `forcecommandcv1p1_original.rpk`, `forcecommandorcecommand_pre_bldgs.rpk`, and the in-between `fcv1p1_pre_saveslots.rpk`, `fcv1p1_pre_ai.rpk`, `focom_pre_avoidfix.exe`): every changed range of `focom.exe` is assigned to an option (it stops on an unknown one), and a capstone check makes sure no option's code refers to another's (the one allowed link: the HUD option reads the menus option's "mission running" timestamp, so the installer makes it need that option). The tested files are modified game files, so they aren't in this repo. The AI option moves one script object to the end of `fcv1p1.rpk`; the installer rebuilds it from the player's own file plus the new bytes, so no game data is stored. `build.cmd` expects Python (with capstone) from MSYS2's MinGW-w64 at `G:\msys64`, so change that path to suit your machine.

## The HUD patch

`src/bhci.s` is the source of the "Unstretched HUD pictures and text" code (section `.fcbh`). It's assembled with GNU as and added to the exe with `src/addsec.py`:

```
as --32 -o bhci.o bhci.s
python addsec.py focom_in.exe focom_out.exe bhci.o .fcbh 9A2000 771640=ortho_hook:5 7714d0=persp_hook:5 74fd10=world_hook:5
```

`addsec.py` expects binutils from MSYS2's MinGW-w64 at `G:\msys64`, so change that path to suit your machine.

## Tests

`test/harness.cs` loads the installer by reflection and checks its output against the tested files (54 checks), and `test/run_tests.ps1 [folder]` (same folder layout as above) sets up the scratch copy of the stock files it needs (about 300 MB; delete it afterwards). `test/shot.cs` renders the installer window to a PNG.
