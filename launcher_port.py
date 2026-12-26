"""Port, the travel window (/port), as a part of the kit (2026-12-26, wildthing).

The add-on is addons-src/Port and is copied into Ashita at every PLAY like the kit's other add-ons. RULES > Comforts "Port
travel window" (rates "port_window", off by default) decides whether it loads with the game: sync() writes or removes its
line in the main window's start script at PLAY. Its server half (custom/late/fpxport.lua) always ships with the server and
follows the Fast travel switch.

Until v0.5.8 it was a separate download called FFXIPort. take_over() moves such an install across, once: both answer to
/port, so the old folder may not stay in Ashita. No GUI here, so it can be tested alone."""
import os
import re
import shutil
import time

KEY = "port_window"
ADDON = "Port"
OLD = "FFXIPort"
SCRIPTS = ("xiforever.txt", "phoenixsolo.txt", "dualbox.txt")
_OLD_LINE = re.compile(rb"(?im)^([^\r\n]*/addon[ \t]+load[ \t]+)" + OLD.encode() + rb"(?=[ \t]*\r?$)")


def _rename_lines(ashita, log):
    """"/addon load ffxiport" -> "/addon load Port" in every window's start script, on or commented out as it was."""
    for script in SCRIPTS:
        path = os.path.join(ashita, "scripts", script)
        try:
            with open(path, "rb") as handle:
                raw = handle.read()
        except OSError:
            continue
        new, count = _OLD_LINE.subn(lambda m: m.group(1) + ADDON.encode(), raw)
        if count:
            with open(path + ".tmp", "wb") as handle:
                handle.write(new)
            os.replace(path + ".tmp", path)
            log(f"Port: {script} now loads {ADDON} instead of {OLD}.")


def _move_old(kit, ashita, log):
    """The FFXIPort folder goes to backups/port. Its settings and favorites (config/addons/FFXIPort) stay where they are;
    Port copies them itself. A link or somebody's own git checkout is left alone: no line loads it any more."""
    folder = os.path.join(ashita, "addons", OLD)
    if os.path.isdir(folder) and not os.path.islink(folder) and not os.path.exists(os.path.join(folder, ".git")):
        keep = os.path.join(kit, "backups", "port", f"{OLD}-{time.strftime('%Y%m%d-%H%M%S')}")
        os.makedirs(os.path.dirname(keep), exist_ok=True)
        shutil.move(folder, keep)
        log(f"Port is part of XI: Forever Offline now: the separate {OLD} add-on was moved to {keep}.")
    import launcher_thirdparty
    launcher_thirdparty.forget(kit, "ffxiport")


def sync(kit, ashita, boot_name, on, log=print):
    """At PLAY, after the kit's add-ons were copied. -> whether Port loads with the game: `on`, or True when an installed
    FFXIPort was loaded by the main window (the caller then saves the switch as on)."""
    import launcher_core as core
    scripts = core.ScriptManager(ashita, boot_name)
    scripts.prepare()
    on = bool(on) or OLD.lower() in scripts.enabled("addon")
    _rename_lines(ashita, log)
    try:
        _move_old(kit, ashita, log)
    except OSError as e:
        log(f"Port: the old {OLD} folder could not be moved ({e}) - tried again at the next PLAY.")
    loaded = ADDON.lower() in scripts.enabled("addon")
    there = os.path.isfile(os.path.join(ashita, "addons", ADDON, ADDON + ".lua"))
    if on and not loaded and there:
        scripts.set("addon", ADDON, True)
        log("Port: the travel window now loads with the game (/port).")
    elif not on and loaded:
        scripts.set("addon", ADDON, False)
        log("Port is off: it no longer loads with the game.")
    return on
