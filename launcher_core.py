"""Logic for the XI: Forever Offline launcher (no GUI code here, so it can be tested on its own)."""
import json, os, re, shutil, subprocess, sys
try:                                   # (2026-11-25) certificate checks that skip Windows' stale intermediates
    import launcher_tls
    launcher_tls.install()
except Exception:
    pass

# XIFO_TEST_PLATFORM=windows: the stand-in tests check the Windows paths on a Linux machine
IS_WINDOWS = os.name == "nt" or os.environ.get("XIFO_TEST_PLATFORM") == "windows"
IS_LINUX = sys.platform.startswith("linux") and not IS_WINDOWS
IS_MAC = sys.platform == "darwin"
NO_WINDOW = 0x08000000 if IS_WINDOWS else 0    # Windows: start a process without a console window (0 elsewhere: Popen refuses it)
SERVERS = ["xi_connect", "xi_world", "xi_search", "xi_profile", "xi_map"]
MANAGED_SCRIPT = "xiforever.txt"          # the Ashita script the launcher owns on a new install
OLD_MANAGED_SCRIPT = "phoenixsolo.txt"    # the same script on installs made before the rename (kept as it is)
DEFAULT_BOOT = "xiforever.ini"            # boot file name for a new install; config.json's ashita_boot wins
# Packaged as "XI Forever Offline.exe" (PyInstaller) the kit folder is where the exe is, not where Python unpacked itself.
FROZEN = bool(getattr(sys, "frozen", False))
if FROZEN:   # programs we start from the exe (helpers, the restarted launcher) are new instances, not onefile children:
    os.environ["PYINSTALLER_RESET_ENVIRONMENT"] = "1"   # else "invalid originating onefile parent process" once we exit
KIT_DIR = os.path.dirname(sys.executable) if FROZEN else os.path.dirname(os.path.abspath(__file__))
if FROZEN and IS_LINUX:   # programs we start must not see the packaged launcher's own libraries (LD_LIBRARY_PATH)
    import launcher_linux as _linux
    _linux.fix_frozen_environment()


def ui_fonts():
    """(text font, fixed-width font) for the launcher's windows: Windows' own, else the best one this Linux has
    (Tk would otherwise pick something odd for the missing Segoe UI)."""
    if IS_WINDOWS:
        return "Segoe UI", "Consolas"
    if IS_MAC:
        return "Helvetica Neue", "Menlo"
    families = set()
    try:
        out = subprocess.run(["fc-list", ":", "family"], capture_output=True, text=True, errors="replace", timeout=5).stdout
        for line in out.splitlines():
            families.update(part.strip() for part in line.split(","))
    except (OSError, subprocess.SubprocessError):
        pass
    text = next((f for f in ("Noto Sans", "Cantarell", "DejaVu Sans", "Liberation Sans", "Ubuntu") if f in families), "Helvetica")
    mono = next((f for f in ("Noto Sans Mono", "DejaVu Sans Mono", "Liberation Mono", "Hack") if f in families), "Courier")
    return text, mono


def exe_name(name):
    """A program's file name on this system: xi_map.exe on Windows, xi_map on Linux."""
    return name + ".exe" if IS_WINDOWS else name


def py_cmd(script, *args, unbuffered=False):
    """The command that runs one of the kit's Python scripts (a sidecar or a tool): python script.py ... from source,
    or the launcher exe itself (XI Forever Offline.exe --run script.py ...) when packaged, so players need no Python."""
    if FROZEN:
        return [sys.executable, "--run", script] + list(args)
    return [sys.executable] + (["-u"] if unbuffered else []) + [script] + list(args)


def run_script_main(argv):
    """The exe's --run mode: runs a kit script as if it were started with python. argv = [script, args...]."""
    import runpy
    script = os.path.abspath(argv[0])
    for name, fd in (("stdout", 1), ("stderr", 2)):          # a windowed exe starts without them; use the handles the launcher gave
        if getattr(sys, name) is None:
            try:
                setattr(sys, name, open(fd, "w", buffering=1, encoding="utf-8", errors="replace", closefd=False))
            except OSError:
                setattr(sys, name, open(os.devnull, "w"))
    sys.argv = [script] + list(argv[1:])
    sys.path.insert(0, os.path.dirname(script))             # its neighbours import each other (crowd_chat_ai, bots_chat_ai)
    sys.path.insert(1, KIT_DIR)                              # and the launcher's own modules (setup_gm imports launcher_core)
    runpy.run_path(script, run_name="__main__")


def managed_script_name(ashita_dir):
    """phoenixsolo.txt if this Ashita already has it (an install from before the rename), else xiforever.txt."""
    if ashita_dir and os.path.exists(os.path.join(ashita_dir, "scripts", OLD_MANAGED_SCRIPT)):
        return OLD_MANAGED_SCRIPT
    return MANAGED_SCRIPT

ADDON_RE  = re.compile(r"^\s*/addon\s+load\s+(\S+)\s*$", re.I)
PLUGIN_RE = re.compile(r"^\s*/load\s+(\S+)\s*$", re.I)


def load_config(path):
    with open(path, "r", encoding="utf-8-sig") as f:
        return json.load(f)


# ---------- processes (Windows; Linux through launcher_linux, which reads /proc) ----------
def _run(cmd):
    # errors="replace": (2026-11-22, R1PFake) on a Windows in another language, tasklist's "no tasks" line can have a letter the default
    # decoding refuses; the output then came back as None and the helper that points PlayOnline at the game copy
    # stopped at PLAY ("NoneType object has no attribute lower"). Only plain names are looked for in the output.
    return subprocess.run(cmd, capture_output=True, text=True, errors="replace", creationflags=NO_WINDOW)

def is_running(image_name):
    if not IS_WINDOWS:
        import launcher_linux
        return bool(launcher_linux.pids_named(image_name))
    out = (_run(["tasklist", "/FI", f"IMAGENAME eq {image_name}.exe", "/NH"]).stdout or "").lower()
    return f"{image_name.lower()}.exe" in out

def count_running(image_name):
    """How many copies of a program are running (two game windows = two xiloader)."""
    if not IS_WINDOWS:
        import launcher_linux
        return len(launcher_linux.pids_named(image_name))
    out = (_run(["tasklist", "/FI", f"IMAGENAME eq {image_name}.exe", "/NH"]).stdout or "").lower()
    return out.count(f"{image_name.lower()}.exe")

def kill(image_name):
    if not IS_WINDOWS:
        import launcher_linux
        launcher_linux.stop_pids(launcher_linux.pids_named(image_name), grace=2.0)
        return
    _run(["taskkill", "/F", "/IM", f"{image_name}.exe"])

def kill_tree(proc):
    """Stops a process we started and everything it started. The packaged launcher runs its helpers (squad chat,
    auction house, crowd chat AI) as 'XI Forever Offline.exe --run ...', and a one-file exe is two processes: a
    starter and the real one. terminate() only ended the starter, so the real helpers kept running after the
    launcher closed (Yumainai, Careb)."""
    if proc is None:
        return
    try:
        if proc.poll() is not None:
            return
    except Exception:
        return
    if os.name == "nt":
        _run(["taskkill", "/PID", str(proc.pid), "/T", "/F"])
    elif IS_LINUX or IS_MAC:
        import launcher_linux
        launcher_linux.kill_tree(proc.pid)
    try:
        if proc.poll() is None:
            proc.terminate()
    except Exception:
        pass


def kill_stray_helpers():
    """At PLAY: helpers an earlier launcher left running (packaged exe with --run), except the game-copy helper,
    which puts PlayOnline's settings back when the game closes."""
    if IS_LINUX or IS_MAC:
        import launcher_linux
        exe = os.path.basename(sys.executable) if FROZEN else ""
        launcher_linux.stop_pids(launcher_linux.pids_where(
            lambda argv: bool(exe) and len(argv) > 1 and os.path.basename(argv[0]) == exe and "--run" in argv
            and not any("launcher_game" in a for a in argv)))
        return
    if os.name != "nt":
        return
    script = ("Get-CimInstance Win32_Process -Filter \"name LIKE 'XI%Forever%Offline%.exe'\" | "
              "Where-Object { $_.ProcessId -ne %d -and $_.CommandLine -like '*--run*' -and $_.CommandLine -notlike '*launcher_game*' } | "
              "ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }").replace("%d", str(os.getpid()))
    _run(["powershell", "-NoProfile", "-Command", script])


def clean_stale_unpack_folders(temp_dir=None, min_age=600, now=None):
    """(2026-12-09, rilinyth) The packaged launcher is a one-file exe: every copy of it (the launcher and each helper it
    runs with --run) unpacks itself into a _MEI folder in Temp, and the starter process deletes that folder when it
    ends. kill_tree / kill_stray_helpers force-stop the helpers, starter included, so their folders stayed behind:
    177 of them (about 40 MB each) in a week. Removed here at launcher start and at PLAY: our own folders only (they
    hold the mariadb package), older than min_age, and only when no program still uses them (Windows: the folder can
    be renamed only when nothing inside is open; Linux: no process maps a file from it). Returns how many went."""
    if IS_MAC:  # No /proc/maps to exclude other helpers still using their PyInstaller folders.
        return 0
    if not FROZEN and temp_dir is None:
        return 0
    import tempfile, time as _time
    temp_dir = temp_dir or tempfile.gettempdir()
    now = _time.time() if now is None else now
    mine = os.path.normcase(os.path.abspath(getattr(sys, "_MEIPASS", "") or "")) if getattr(sys, "_MEIPASS", None) else ""
    try:
        names = os.listdir(temp_dir)
    except OSError:
        return 0
    in_use = set()
    if not IS_WINDOWS and os.path.isdir("/proc"):
        for pid in os.listdir("/proc"):
            if not pid.isdigit():
                continue
            try:
                with open(os.path.join("/proc", pid, "maps"), "r", errors="replace") as f:
                    for line in f:
                        i = line.find(os.sep + "_MEI")
                        if i >= 0:
                            in_use.add(line[i + 1:].split(os.sep, 1)[0].strip())
            except OSError:
                continue
    removed = 0
    for name in names:
        if re.fullmatch(r"_MEI\d+\.xifo-old", name):        # one an earlier clean-up could not finish
            shutil.rmtree(os.path.join(temp_dir, name), ignore_errors=True)
            continue
        if not re.fullmatch(r"_MEI\d+", name):
            continue
        path = os.path.join(temp_dir, name)
        if mine and os.path.normcase(os.path.abspath(path)) == mine:
            continue
        try:
            if not os.path.isdir(os.path.join(path, "mariadb")):      # another program's folder: not ours to touch
                continue
            if now - os.path.getmtime(path) < min_age:
                continue
        except OSError:
            continue
        if name in in_use:
            continue
        gone = path + ".xifo-old"
        try:
            os.rename(path, gone)              # fails on Windows while a running program has a file in it open
        except OSError:
            continue
        shutil.rmtree(gone, ignore_errors=True)
        removed += 1
    return removed


def kill_squad_chat():
    """Stop a squad-chat sidecar left over from an earlier run (two of them would both answer every line)."""
    if not IS_WINDOWS:
        import launcher_linux
        launcher_linux.stop_pids(launcher_linux.pids_where(lambda argv: any(a.endswith("squad_chat.py") for a in argv)))
        return
    script = ("Get-CimInstance Win32_Process -Filter \"name='pythonw.exe' OR name='python.exe' OR name LIKE 'XI_Forever_Offline.exe'\" | "
              "Where-Object { $_.CommandLine -like '*squad_chat.py*' } | "
              "ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }")
    _run(["powershell", "-NoProfile", "-Command", script])

def ensure_service(name):
    if not IS_WINDOWS:          # Linux installs always use the kit's own MariaDB (config.json mariadb_dir)
        return False
    out = _run(["sc", "query", name]).stdout or ""
    if "RUNNING" in out:
        return True
    if "does not exist" in out or "1060" in out:
        return False
    _run(["net", "start", name])
    return "RUNNING" in (_run(["sc", "query", name]).stdout or "")


# ---------- servers ----------
SERVER_LOG_LIMIT = 64 * 1024 * 1024


def roll_server_logs(server_dir, limit=SERVER_LOG_LIMIT):
    """(2026-12-10, Jaymz: map-server.log at 500 MB) the servers add to server\\log\\*.log for ever. Before a server
    starts (nothing holds the files then), a log over the limit becomes <name>.old.log, replacing the previous one, so
    the last session before it is still there to send in. Returns the logs rolled over."""
    folder = os.path.join(server_dir, "log")
    rolled = []
    try:
        names = os.listdir(folder)
    except OSError:
        return rolled
    for n in names:
        path = os.path.join(folder, n)
        if not n.endswith(".log") or n.endswith(".old.log"):
            continue
        try:
            if os.path.getsize(path) <= limit:
                continue
            os.replace(path, path[:-4] + ".old.log")
            rolled.append(n)
        except OSError:          # held by something: left for the next start
            pass
    return rolled


# (2026-12-18, the startup measurements in the owner's notes) the first start after a while spends 95-100 s of about 180 s in
# Windows Defender: the map server opens some 20,600 files (scripts, modules, navmeshes) one at a time, and each is scanned
# the first time. Read once on several threads while PLAY does its other steps, they are scanned in parallel (about 5 s for
# all of them, a cold start ready in 35 s in the test). Read-only, and nothing depends on it: any error is skipped.
PREWARM_FOLDERS = ("scripts", "modules", "navmeshes", "data", "settings", "sql", "res")
PREWARM_CHUNK = 1 << 20


def _prewarm_read(path):
    try:
        with open(path, "rb") as fh:
            while fh.read(PREWARM_CHUNK):
                pass
        return 1
    except OSError:
        return 0


def prewarm_files(server_dir, folders=PREWARM_FOLDERS):
    """Every file under the server's folders that the map server reads at its start, and the programs beside them."""
    out = []
    if not server_dir or not os.path.isdir(server_dir):
        return out
    for name in os.listdir(server_dir):
        full = os.path.join(server_dir, name)
        if os.path.isfile(full) and name.lower().endswith((".exe", ".dll")):
            out.append(full)
    for folder in folders:
        root = os.path.join(server_dir, folder)
        for here, _, files in os.walk(root):
            out.extend(os.path.join(here, f) for f in files)
    return out


def prewarm(server_dir, threads=None):
    """Reads the server's files on several threads (at most 16). -> (files read, seconds)."""
    import time
    from concurrent.futures import ThreadPoolExecutor
    started = time.time()
    files = prewarm_files(server_dir)
    workers = max(1, min(16, threads or (os.cpu_count() or 4)))
    with ThreadPoolExecutor(workers) as pool:
        done = sum(pool.map(_prewarm_read, files, chunksize=64))
    return done, time.time() - started


def prewarm_start(server_dir):
    """prewarm() in a background thread; prewarm_join() waits for it. Never raises."""
    import threading
    box = {}

    def run():
        try:
            box["result"] = prewarm(server_dir)
        except Exception as e:                   # (a file the walk could not list: the servers start as before)
            box["error"] = e

    thread = threading.Thread(target=run, name="prewarm", daemon=True)
    thread.start()
    box["thread"] = thread
    return box


def prewarm_join(box, timeout=90):
    """Waits for prewarm_start() (at most timeout seconds). -> (files read, seconds) or None."""
    if not box or "thread" not in box:
        return None
    box["thread"].join(timeout)
    return box.get("result")


def start_server(cfg, name, logs_dir):
    exe = os.path.join(cfg["server_dir"], exe_name(name))
    if not os.path.exists(exe):
        raise FileNotFoundError(f"Missing {exe} - did the build finish?")
    roll_server_logs(cfg["server_dir"])
    os.makedirs(logs_dir, exist_ok=True)
    log = open(os.path.join(logs_dir, name + ".log"), "wb")
    # stdin stays open (PIPE) so the server's console reader does not see end-of-file and quit
    p = subprocess.Popen([exe], cwd=cfg["server_dir"], stdin=subprocess.PIPE,
                         stdout=log, stderr=subprocess.STDOUT, creationflags=NO_WINDOW,
                         **({} if IS_WINDOWS else {"start_new_session": True}))
    return p, log

def check_server_start(procs, logs_dir):
    """Stop PLAY on the first lost process. Preserve the name and tail for launcher_ports."""
    for name, proc in procs.items():
        code = proc.poll()
        if code is None:
            continue
        status = str(code)
        if IS_WINDOWS and (code < 0 or code > 65535):
            status += f" (0x{code & 0xffffffff:08X})"
        log = tail(os.path.join(logs_dir, name + ".log"))
        lines = [f"{name} stopped unexpectedly.", f"Exit code {status}."]
        if "You are running as the root superuser or admin." in log:
            lines.append("The administrator warning adds a five-second pause. "
                         "The server continues after that warning.")
        if not log or "Build type:" in log.splitlines()[-1]:
            lines.append("The server stopped before logging a cause. "
                         "Use SYSTEM > Logs > Bundle for devs and include this exit code.")
        if log:
            lines.extend(("", "Last lines of its log:", log))
        raise RuntimeError("\n".join(lines))


def clear_half_made_certificate(server_dir):
    """(2026-11-22, Helix, ManTears) The login server makes login.key and then login.cert on its first start. Stopped
    in between (Windows blocked another server program and the launcher stopped them all), it left login.key alone,
    and every start after that waited 30 seconds for a certificate nobody was making and stopped with "Cannot load
    login.cert and login.key". Called while no server runs: a key without its certificate is removed, so the pair is
    made again. The other way round too (Lion: the key renamed by hand, the certificate left): either file alone is
    useless and stops every server that needs the pair. True when one was removed."""
    key, cert = os.path.join(server_dir, "login.key"), os.path.join(server_dir, "login.cert")
    if os.path.exists(key) == os.path.exists(cert):
        return False                               # a complete pair, or a first start
    alone = key if os.path.exists(key) else cert
    for path in (alone, cert + ".tmp"):
        try:
            os.remove(path)
        except OSError:
            pass
    return not os.path.exists(alone)


BLOCKED_BY_WINDOWS = 4551          # ERROR_SYSTEM_INTEGRITY_POLICY_VIOLATION: Smart App Control / an App Control policy


def explain_start_error(problem):
    """The text for the launcher's error box. Windows' own words for a blocked program say nothing about what to do."""
    text = str(problem)
    if getattr(problem, "winerror", None) == BLOCKED_BY_WINDOWS or "WinError 4551" in text:
        return ("Windows blocked one of the game's programs (\"An Application Control policy has blocked this file\").\n\n"
                "On a home PC that is Smart App Control: it stops programs that are not signed by a known publisher, "
                "and the server programs are built by this project, not signed.\n\n"
                "To play, turn it off: Windows Security > App & browser control > Smart App Control settings > Off, "
                "then press PLAY again. On some versions of Windows it can only be turned on again by resetting the "
                "PC, so that is yours to decide. On a work or school PC the block can come from its administrator "
                "instead.")
    if "forbidden by its access permissions" in text:
        # (2026-11-22, Tetazos: xi_profile "bind: An attempt was made to access a socket in a way forbidden by its
        # access permissions") Windows hands blocks of ports to Hyper-V, WSL and Docker, and one of them covers a port
        # the server listens on. Restarting the PC gives them back.
        # (2026-12-18, Hurami: the same words for xi_connect, and port 54001 was held by another program's outgoing
        # connection) Windows lends 49152-65535 to every program's connections, and that covers the game's ports.
        # (2026-12-19, the owner) the launcher never changes Windows' settings: PLAY checks the ports before the servers
        # start (launcher_ports.check_ports) and names what holds one; this is for a port taken after that check. Nor
        # does it tell the player to change Windows' services: a restart of the PC is the advice.
        return (text + "\n\nWhat this means: Windows gave the network port this server needs to something else. "
                "Usually that is another program's internet connection (a browser, Discord, Steam...), which lets it "
                "go within a minute or two: press PLAY again then, and the launcher shows which program holds it if "
                "it is still taken. If it keeps happening, Hyper-V, WSL or Docker may have set the port aside: "
                "restarting the PC usually clears that.")
    if "Injection failed" in text or "Failed to install Ashita into the remote process" in text:
        # (2026-11-22, Telunian: "[E] Failed to install Ashita into the remote process! [E] Injection failed!") Ashita
        # starts the game loader and then puts itself into it. When that second step is refused, it is nearly always
        # security software stopping one program from reaching into another.
        return (text + "\n\nWhat this means: Ashita started the game loader but was stopped from attaching to it. "
                "That is nearly always security software. Add this folder and the Ashita folder to your antivirus' "
                "exclusions (Windows Security > Virus & threat protection > Manage settings > Exclusions; other "
                "antivirus programs have the same under their settings), or pause its real-time protection once to "
                "see whether that is it, then press PLAY again. Windows' Smart App Control (Windows Security > App & "
                "browser control) blocks it the same way.")
    if "Only one usage of each socket address" in text:
        return (text + "\n\nWhat this means: another program is already using the network port this server needs: "
                "another FFXI server, a second copy of this one, or another program's internet connection that Windows "
                "lent the port to. Close it (or wait a minute) and press PLAY again: the launcher checks the ports "
                "first and names the program that holds one.")
    if "Address already in use" in text and not IS_WINDOWS:
        # (2026-12-18, a Steam Deck tester: xi_profile) Linux lends 32768-60999 to outgoing connections, which covers
        # every game port. (2026-12-19) no system setting is suggested any more: PLAY checks the ports first.
        return (text + "\n\nWhat this means: another program is using the network port this server needs, often "
                "another program's internet connection that the system lent the port to. Wait a minute and press PLAY "
                "again: the launcher checks the ports first and names the program that holds one.")
    return text


def loader_log_since(since, appdata=None):
    """(path, text) of the newest log xiloader wrote at or after `since` (xiloader 3 keeps one per start in
    %APPDATA%\\xiloader\\logs), or ('', '')."""
    folder = os.path.join(appdata or os.environ.get("APPDATA", ""), "xiloader", "logs")
    try:
        names = [n for n in os.listdir(folder) if n.lower().startswith("xiloader-") and n.lower().endswith(".log")]
    except OSError:
        return "", ""
    best, best_time = "", since - 5
    for name in names:
        path = os.path.join(folder, name)
        try:
            written = os.path.getmtime(path)
        except OSError:
            continue
        if written >= best_time:
            best, best_time = path, written
    if not best:
        return "", ""
    try:
        with open(best, encoding="utf-8", errors="replace") as handle:
            return best, handle.read()
    except OSError:
        return "", ""


LOADER_TROUBLE = ("fail", "error", "unsupported", "not found", "cannot", "could not", "refused", "rejected", "expired")


def game_gave_up(loader_log):
    """True when the loader did its whole job (logged in, profile loaded, no complaint) and the game then closed by
    itself: FINAL FANTASY XI's own start refused something."""
    said = [row.strip().lower() for row in loader_log.splitlines() if row.strip()]
    return (any("profile loaded" in row for row in said)
            and not any(mark in row for row in said for mark in LOADER_TROUBLE))


def why_game_closed(seconds, loader_log, windows=True):
    """Lines for the launcher's log when the game closed soon after it started. Nothing on screen says why: the
    loader's window closes with it, and FINAL FANTASY XI itself gives up without a message. loader_log: xiloader's own
    log of this start ('' when it wrote none)."""
    lines = [f"The game closed {int(seconds)} seconds after it started."]
    rows = [row.strip() for row in loader_log.splitlines() if row.strip()]
    said = [re.sub(r"^\[[^\]]*\]\s*", "", row) for row in rows]
    trouble = [row for row in said if any(mark in row.lower() for mark in LOADER_TROUBLE)]
    if not rows:
        lines.append("The game loader (xiloader) wrote no log of this start, so it stopped before it could do anything."
                     + (" The usual cause is an old or missing Microsoft Visual C++ runtime (x86): install "
                        "https://aka.ms/vc14/vc_redist.x86.exe and press PLAY again. An antivirus that removed or "
                        "blocked xiloader.exe does the same." if windows else ""))
    elif trouble:
        lines.append("The game loader said: " + " | ".join(trouble[-3:]))
        if any("initialize instance" in row.lower() for row in trouble):
            # (2026-11-28, startSTOP, Karmour, Pythius, MrXyrian) FINAL FANTASY XI could not make its window
            lines.append("FINAL FANTASY XI could not open its game window. What fixed it for others: CONFIG > Graphics, "
                         "Window: Borderless window instead of Fullscreen, then PLAY again. If that does not help, open "
                         "PlayOnline and use Check Files for FINAL FANTASY XI.")
    elif any("profile loaded" in row.lower() for row in said):
        lines.append("The loader logged in and handed over to FINAL FANTASY XI, and the game itself closed before its "
                     "window opened. That points at the game files or how they are registered, not at the server. "
                     "If it keeps happening, please report it with the logs folder.")
    else:
        lines.append("The game loader's last line: " + said[-1])
    return lines


def map_ready(logs_dir):
    try:
        with open(os.path.join(logs_dir, "xi_map.log"), "rb") as f:
            return "ready to work" in f.read().decode("utf-8", "ignore")
    except OSError:
        return False

def map_ready_from(logs_dir, offset):
    """(ready, new offset). Looks only at what the map log gained since 'offset', so a big log is not read again every second."""
    path = os.path.join(logs_dir, "xi_map.log")
    try:
        size = os.path.getsize(path)
        if size < offset:                       # the log was started afresh
            offset = 0
        with open(path, "rb") as f:
            f.seek(max(0, offset - 20))         # a little overlap, in case the phrase was split between two reads
            data = f.read()
            return b"ready to work" in data, f.tell()
    except OSError:
        return False, offset

def log_size(logs_dir, name):
    try:
        return os.path.getsize(os.path.join(logs_dir, name + ".log"))
    except OSError:
        return 0

def tail(path, lines=12):
    try:
        with open(path, "rb") as f:
            data = f.read().decode("utf-8", "ignore")
        data = re.sub(r"\x1b\[[0-9;]*m", "", data)
        return "\n".join(data.strip().splitlines()[-lines:])
    except OSError:
        return ""


# ---------- Ashita ----------
def sync_loader(cfg):
    """Keep a copy of the built xiloader inside Ashita's bootloader folder (where Ashita expects it)."""
    built = None
    for root, _dirs, files in os.walk(cfg.get("xiloader_dir") or ""):
        if "xiloader.exe" in files:
            built = os.path.join(root, "xiloader.exe")
            break
    dest = os.path.join(cfg["ashita_dir"], "bootloader", "xiloader.exe")
    if built and (not os.path.exists(dest) or os.path.getmtime(built) > os.path.getmtime(dest)):
        shutil.copy2(built, dest)
        return True
    return False

def list_addons(ashita_dir):
    d = os.path.join(ashita_dir, "addons")
    out = []
    if os.path.isdir(d):
        for name in sorted(os.listdir(d), key=str.lower):
            sub = os.path.join(d, name)
            if os.path.isdir(sub) and any(f.lower() == name.lower() + ".lua" for f in os.listdir(sub)):
                out.append(name)
    return out

def list_plugins(ashita_dir):
    d = os.path.join(ashita_dir, "plugins")
    out = []
    if os.path.isdir(d):
        for f in sorted(os.listdir(d), key=str.lower):
            if f.lower().endswith(".dll"):
                out.append(f[:-4])
    return out


# ---------- what an addon or plugin is (for the Addons page) ----------
OWN_ADDONS = {"gambits", "autobox", "followme", "servermenu", "squadpanel", "crystalboy", "tetramaster", "stinkshell", "autora", "vanasync",
              "gambitsrevamped", "squadsrevamped", "hcicons", "squadexp", "weather", "squadtrade", "squadpass", "craftzilla", "xitrove", "port",
              "worldmonitor", "discordpresence", "dlss5"}
PLUGIN_NOTES = {"addons": "Runs Lua addons (keep this on).", "thirdparty": "Lets third-party plugins load.",
                "screenshot": "Screenshots without the interface.", "minimap": "A minimap on screen.",
                "hardwaremouse": "Hardware mouse cursor.", "toon": "Cel-shaded look.", "winefix": "Fixes for Wine (Linux).",
                "xiuiplus": "XIUIplus: the party list, target bar and other windows (alpha).",
                "nameplate": "Clearer name plates.", "movement": "Movement helper used by AutoBot."}


# Ashita add-ons that do harm on this server; shown in red on the Addons page, and asked about before one is switched on.
# chatfix (Unleashable, PikaFox, Bigbadbill, Neet): it is for servers that send chat in the old layout and shifts every
# chat line by one letter. This server sends the new layout, so the first letter of every line is cut off, and the lines
# our Squads menu and Gambits read from the server no longer match.
ADDON_WARNINGS = {"chatfix": "Do not use here. It is for servers with the old chat layout: on XI: Forever Offline it cuts the "
                             "first letter off every chat line, and the Squads menu and Gambits stop working."}


def addon_warning(kind, name):
    """The warning for an add-on that does harm on this server, or None."""
    return ADDON_WARNINGS.get(str(name).lower()) if kind == "addon" else None


def addon_info(ashita_dir, name):
    """name, version, author and description from the addon's own lua file (addon.version = '...' and so on)."""
    info = {"name": name, "version": "", "author": "", "desc": ""}
    path = os.path.join(ashita_dir, "addons", name, name + ".lua")
    if not os.path.exists(path):
        folder = os.path.join(ashita_dir, "addons", name)
        hits = [f for f in os.listdir(folder) if f.lower() == name.lower() + ".lua"] if os.path.isdir(folder) else []
        path = os.path.join(folder, hits[0]) if hits else path
    try:
        with open(path, encoding="utf-8", errors="replace") as handle:
            head = handle.read(30000)
    except OSError:
        return info
    for key, field in (("version", "version"), ("author", "author"), ("desc", "desc")):
        found = re.search(r"addon\.%s\s*=\s*(['\"])(.*?)\1" % field, head)
        if found:
            info[key] = found.group(2).strip()
    return info


def item_origin(kind, name, thirdparty_ids=(), added=()):
    """Where it comes from, for the Addons page: ours, a third-party download, one the player added, or Ashita's own."""
    low = name.lower()
    if kind == "addon" and low in OWN_ADDONS:
        return "XI: Forever Offline"
    if low in {t.lower() for t in added}:
        return "added by you"
    if low in {t.lower() for t in thirdparty_ids}:
        return "download"
    return "Ashita"


def added_items(kit_dir):
    """Names the player added with 'Add addon or plugin' (kept in added-addons.json in the kit folder)."""
    try:
        with open(os.path.join(kit_dir, "added-addons.json"), encoding="utf-8") as handle:
            return set(json.load(handle))
    except (OSError, ValueError):
        return set()


def remember_added(kit_dir, names):
    have = added_items(kit_dir) | set(names)
    with open(os.path.join(kit_dir, "added-addons.json"), "w", encoding="utf-8") as handle:
        json.dump(sorted(have), handle, indent=1)


def forget_added(kit_dir, name):
    have = {n for n in added_items(kit_dir) if n.lower() != name.lower()}
    if have != added_items(kit_dir):
        with open(os.path.join(kit_dir, "added-addons.json"), "w", encoding="utf-8") as handle:
            json.dump(sorted(have), handle, indent=1)


# ---------- taking an addon or plugin out again (lilibun, 2026-11-22) ----------
def can_remove(kind, name, origin):
    """Only what the player got himself: a download from the list, or one he added. Ashita's own and ours stay."""
    return origin in ("download", "added by you") and not (kind == "addon" and name.lower() in OWN_ADDONS)


def item_path(ashita_dir, kind, name):
    """The addon's folder or the plugin's .dll as it is spelled on disk, or None. Never a path outside addons / plugins."""
    if not ashita_dir or not name or name in (".", "..") or any(c in name for c in "/\\:"):
        return None
    folder = os.path.join(ashita_dir, "addons" if kind == "addon" else "plugins")
    wanted = name.lower() if kind == "addon" else name.lower() + ".dll"
    try:
        for entry in os.listdir(folder):
            if entry.lower() == wanted:
                path = os.path.join(folder, entry)
                if os.path.islink(path):
                    return None
                return path if (os.path.isdir(path) if kind == "addon" else os.path.isfile(path)) else None
    except OSError:
        pass
    return None


def path_size(path):
    """Bytes in a file or in everything under a folder (0 when it is not there)."""
    if not path or not os.path.exists(path):
        return 0
    if os.path.isfile(path):
        return os.path.getsize(path)
    total = 0
    for folder, _dirs, files in os.walk(path):
        for name in files:
            try:
                total += os.path.getsize(os.path.join(folder, name))
            except OSError:
                pass
    return total


def size_text(size):
    for unit, step in (("GB", 1 << 30), ("MB", 1 << 20), ("KB", 1 << 10)):
        if size >= step:
            return f"{size / step:.1f} {unit}"
    return f"{size} bytes"


def forget_load_lines(ashita_dir, kind, name):
    """Takes the "/addon load x" or "/load x" line for it out of every script in Ashita's scripts folder, so no game
    window tries to load something that is gone. Returns the scripts it changed."""
    rx = ADDON_RE if kind == "addon" else PLUGIN_RE
    folder = os.path.join(ashita_dir, "scripts")
    changed = []
    try:
        scripts = sorted(f for f in os.listdir(folder) if f.lower().endswith(".txt"))
    except OSError:
        return changed
    for script in scripts:
        path = os.path.join(folder, script)
        try:
            with open(path, "r", encoding="utf-8-sig") as handle:
                lines = handle.read().splitlines()
        except (OSError, UnicodeDecodeError):
            continue
        kept = [line for line in lines
                if not (rx.match(line) and not line.lstrip().startswith("#") and rx.match(line).group(1).lower() == name.lower())]
        if len(kept) != len(lines):
            with open(path, "w", encoding="utf-8", newline="\r\n") as handle:
                handle.write("\n".join(kept).rstrip("\n") + "\n")
            changed.append(script)
    return changed


def remove_item(ashita_dir, kit_dir, kind, name, origin):
    """Removes an addon (its folder) or a plugin (its .dll) the player downloaded or added, and its load lines. Its
    settings (config/addons/<name>) stay, so installing it again brings them back. Returns the bytes freed."""
    if not can_remove(kind, name, origin):
        raise RuntimeError(f"{name} belongs to {origin}: it stays. Switch it off instead.")
    path = item_path(ashita_dir, kind, name)
    if path is None:
        raise RuntimeError(f"{name} was not found in Ashita's {'addons' if kind == 'addon' else 'plugins'} folder.")
    freed = path_size(path)
    try:
        if kind == "addon":
            shutil.rmtree(path)
        else:
            os.remove(path)
    except OSError as error:
        raise RuntimeError(f"{name} could not be removed ({error}). If the game is running, close it and try again.")
    forget_load_lines(ashita_dir, kind, name)
    forget_added(kit_dir, name)
    try:
        import launcher_thirdparty
        launcher_thirdparty.forget_place(kit_dir, kind, name)
    except Exception:
        pass
    return freed


def _backup(path, backups, name):
    stamp = __import__("time").strftime("%Y%m%d-%H%M%S")
    dest = os.path.join(backups, f"{name}-{stamp}")
    os.makedirs(backups, exist_ok=True)
    if os.path.isdir(path):
        shutil.copytree(path, dest)
    else:
        shutil.copy2(path, dest + os.path.splitext(path)[1])
    return dest


def install_user_item(ashita_dir, source, backups):
    """Adds an addon or plugin the player chose: a plugin .dll, an addon folder (with <name>.lua in it), or a .zip holding
    either (also the usual 'addons/<name>/...' and 'plugins/x.dll' layouts, under one top folder or not). Anything it
    replaces is copied to backups first. Returns [(kind, name)] of what was installed."""
    import tempfile
    import zipfile
    installed = []
    work = None
    try:
        if source.lower().endswith(".zip"):
            work = tempfile.mkdtemp(prefix="xifo-addon-")
            with zipfile.ZipFile(source) as archive:
                for info in archive.infolist():
                    parts = info.filename.replace("\\", "/").split("/")
                    if ".." in parts or info.filename.startswith(("/", "\\")) or ":" in info.filename:
                        raise RuntimeError("That zip has a file outside its own folders - not installed.")
                archive.extractall(work)
            root = work
            entries = [e for e in os.listdir(root) if not e.startswith((".", "__MACOSX"))]
            if len(entries) == 1 and os.path.isdir(os.path.join(root, entries[0])) and not _is_addon(os.path.join(root, entries[0])):
                root = os.path.join(root, entries[0])          # one top folder around everything (a GitHub "main" zip)
            candidates = [root]
        else:
            candidates = [source]
        for base in candidates:
            if os.path.isfile(base) and base.lower().endswith(".dll"):
                installed.append(_put(ashita_dir, "plugin", base, backups))
                continue
            if _is_addon(base):
                installed.append(_put(ashita_dir, "addon", base, backups))
                continue
            for folder, kind in (("addons", "addon"), ("plugins", "plugin")):
                sub = os.path.join(base, folder)
                if not os.path.isdir(sub):
                    continue
                for entry in sorted(os.listdir(sub)):
                    path = os.path.join(sub, entry)
                    if kind == "addon" and _is_addon(path):
                        installed.append(_put(ashita_dir, "addon", path, backups))
                    elif kind == "plugin" and entry.lower().endswith(".dll"):
                        installed.append(_put(ashita_dir, "plugin", path, backups))
            if not installed and os.path.isdir(base):     # loose: addon folders or dlls straight inside
                for entry in sorted(os.listdir(base)):
                    path = os.path.join(base, entry)
                    if _is_addon(path):
                        installed.append(_put(ashita_dir, "addon", path, backups))
                    elif entry.lower().endswith(".dll"):
                        installed.append(_put(ashita_dir, "plugin", path, backups))
    finally:
        if work:
            shutil.rmtree(work, ignore_errors=True)
    if not installed:
        raise RuntimeError("No addon (a folder with <name>.lua in it) or plugin (.dll) was found there.")
    return installed


def _is_addon(path):
    name = os.path.basename(path.rstrip("/\\"))
    return os.path.isdir(path) and any(f.lower() == name.lower() + ".lua" for f in os.listdir(path))


def _put(ashita_dir, kind, path, backups):
    name = os.path.basename(path.rstrip("/\\"))
    if kind == "addon":
        dest = os.path.join(ashita_dir, "addons", name)
        if os.path.exists(dest):
            _backup(dest, backups, "addon-" + name)
        shutil.copytree(path, dest, dirs_exist_ok=True)
        return ("addon", name)
    dest = os.path.join(ashita_dir, "plugins", name)
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    if os.path.exists(dest):
        _backup(dest, backups, "plugin-" + name[:-4])
    shutil.copy2(path, dest)
    return ("plugin", name[:-4])


class ScriptManager:
    """Owns scripts\\xiforever.txt (phoenixsolo.txt on older installs). The first time, it copies your boot script into it and points the
    boot .ini at it; after that, toggling an addon adds/removes its '/addon load' line."""

    def __init__(self, ashita_dir, boot_name, script_name=None):
        """script_name: the script this manager owns. The main window uses xiforever.txt (or phoenixsolo.txt); the second window (dualbox) uses dualbox.txt."""
        self.ashita = ashita_dir
        script_name = script_name or managed_script_name(ashita_dir)
        self.script_name = script_name
        self.boot_path = os.path.join(ashita_dir, "config", "boot", boot_name)
        self.scripts = os.path.join(ashita_dir, "scripts")
        self.path = os.path.join(self.scripts, script_name)

    def prepare(self):
        if not os.path.exists(self.boot_path):
            raise FileNotFoundError(f"Boot file not found: {self.boot_path}")
        with open(self.boot_path, "r", encoding="utf-8-sig") as f:
            ini = f.read()
        m = re.search(r"(?mi)^script\s*=\s*(.*?)\s*$", ini)
        current = m.group(1) if m else "default.txt"
        os.makedirs(self.scripts, exist_ok=True)
        if not os.path.exists(self.path):
            src = os.path.join(self.scripts, current)
            if current != self.script_name and os.path.exists(src):
                shutil.copy2(src, self.path)
            else:
                with open(self.path, "w", encoding="utf-8", newline="\r\n") as f:
                    f.write("# Managed by the XI: Forever Offline launcher\n")
        if current != self.script_name:
            bak = self.boot_path + ".bak"
            if not os.path.exists(bak):
                shutil.copy2(self.boot_path, bak)
            if m:
                ini = re.sub(r"(?mi)^script\s*=.*$", f"script      = {self.script_name}", ini, count=1)
            else:
                ini = ini.replace("[ashita.boot]", f"[ashita.boot]\nscript      = {self.script_name}", 1)
            with open(self.boot_path, "w", encoding="utf-8", newline="") as f:
                f.write(ini)

    def _lines(self):
        with open(self.path, "r", encoding="utf-8-sig") as f:
            return f.read().splitlines()

    def _write(self, lines):
        with open(self.path, "w", encoding="utf-8", newline="\r\n") as f:
            f.write("\n".join(lines).rstrip("\n") + "\n")

    @staticmethod
    def _regex(kind):
        return ADDON_RE if kind == "addon" else PLUGIN_RE

    def enabled(self, kind):
        rx = self._regex(kind)
        names = set()
        for line in self._lines():
            if line.lstrip().startswith("#"):
                continue
            m = rx.match(line)
            if m:
                names.add(m.group(1).lower())
        return names

    def set(self, kind, name, on):
        rx = self._regex(kind)
        lines = self._lines()
        kept = []
        for line in lines:
            m = rx.match(line)
            if m and not line.lstrip().startswith("#") and m.group(1).lower() == name.lower():
                continue
            kept.append(line)
        if on:
            kept.append(f"/addon load {name}" if kind == "addon" else f"/load {name}")
            # (2026-11-25, Ricc) an add-on needs Ashita's addons plugin loaded before it, or the line does nothing
            # (a second window's script could be missing it)
            if kind == "addon" and not any(re.match(r"^\s*/load\s+addons\s*$", x, re.I) for x in kept):
                first = next((i for i, x in enumerate(kept) if re.match(r"^\s*/addon\s+load\s", x, re.I)), len(kept))
                kept.insert(first, "/load addons")
        self._write(kept)

    def keep_after(self, kind, name, other):
        """Moves name's load line to right behind other's when it stands before it (Ashita runs add-ons in the order
        they were loaded). Nothing is written when either is off or the order is right. -> True when it was moved."""
        rx = self._regex(kind)
        lines = self._lines()

        def spots(wanted):
            return [i for i, line in enumerate(lines) if (m := rx.match(line)) and m.group(1).lower() == wanted.lower()]

        mine, others = spots(name), spots(other)
        if not mine or not others or mine[0] > others[-1]:
            return False
        moved = lines[mine[0]]
        kept = [line for i, line in enumerate(lines) if i not in mine]
        kept.insert(others[-1] + 1 - sum(1 for i in mine if i < others[-1]), moved)
        self._write(kept)
        return True


# ---------- draw distance (2026-11-23, Dugahst; the user: yes) ----------
# Ashita's stock drawdistance addon sets the game's world and entity draw distances (multipliers on the game's own,
# 1 = as the game draws). The launcher keeps the choice in drawdistance.json and, at PLAY, puts a small block at the end
# of its start script: load the addon, wait for the game, set both. 0 / 0 (default) leaves the game's own distances and
# writes no block.
DRAW_FILE = "drawdistance.json"
DRAW_BEGIN, DRAW_END = "# xifo-drawdistance (written by the launcher's Graphics page)", "# xifo-drawdistance end"
DRAW_LIMITS = (0.0, 10.0)


def load_draw(here):
    try:
        with open(os.path.join(here, DRAW_FILE), encoding="utf-8-sig") as handle:
            data = json.load(handle)
    except (OSError, ValueError):
        data = {}
    out = {}
    for key in ("world", "entity"):
        try:
            out[key] = max(DRAW_LIMITS[0], min(DRAW_LIMITS[1], float(data.get(key, 0) or 0)))
        except (TypeError, ValueError):
            out[key] = 0.0
    return out


def save_draw(here, values):
    with open(os.path.join(here, DRAW_FILE), "w", encoding="utf-8") as handle:
        json.dump({k: float(values.get(k, 0) or 0) for k in ("world", "entity")}, handle, indent=2)


def draw_block(values, loaded=False):
    """The start script lines for these distances ([] = leave the game's own). loaded: the script already loads the
    addon (the Addons tab), so it is not loaded twice ("already loaded" in game; 2026-11-29, Dugahst)."""
    world, entity = float(values.get("world", 0) or 0), float(values.get("entity", 0) or 0)
    if world <= 0 and entity <= 0:
        return []
    lines = [DRAW_BEGIN] + ([] if loaded else ["/addon load drawdistance"]) + ["/wait 10"]
    if world > 0:
        lines.append(f"/drawdistance setworld {world:g}")
    if entity > 0:
        lines.append(f"/drawdistance setentity {entity:g}")
    return lines + [DRAW_END]


def apply_draw(script_path, values):
    """Replaces the launcher's draw distance block at the end of the start script (adds, changes or removes it)."""
    try:
        with open(script_path, encoding="utf-8-sig") as handle:
            lines = handle.read().splitlines()
    except OSError:
        return False
    kept, inside = [], False
    for line in lines:
        if line.strip() == DRAW_BEGIN:
            inside = True
            continue
        if inside:
            if line.strip() == DRAW_END:
                inside = False
            continue
        kept.append(line)
    while kept and not kept[-1].strip():
        kept.pop()
    loaded = any(" ".join(line.lower().split()) == "/addon load drawdistance" for line in kept)
    kept += draw_block(values, loaded)
    with open(script_path, "w", encoding="utf-8", newline="\r\n") as handle:
        handle.write("\n".join(kept).rstrip("\n") + "\n")
    return True


# ---------- rates (written into the server's settings before every launch) ----------
# Each field: id, settings file, key, label, default, min, max, kind ("float" or "int")
RATE_FIELDS = [
    ("map.EXP_RATE",                    "map.lua",  "EXP_RATE",                    "Experience from monsters",              1.0, 0.0, 100.0, "float"),
    ("main.EXP_RATE",                   "main.lua", "EXP_RATE",                    "Experience from quests and scripts",    1.0, 0.0, 100.0, "float"),
    ("main.BOOK_EXP_RATE",              "main.lua", "BOOK_EXP_RATE",               "Experience from Fields/Grounds pages",  0.128, 0.0, 100.0, "float"),
    ("main.ROE_EXP_RATE",               "main.lua", "ROE_EXP_RATE",                "Experience from Records of Eminence",   1.0, 0.0, 100.0, "float"),
    ("map.CAPACITY_RATE",               "map.lua",  "CAPACITY_RATE",               "Capacity points",                       1.0, 0.0, 100.0, "float"),
    ("map.EXP_LOSS_RATE",               "map.lua",  "EXP_LOSS_RATE",               "Experience lost on death (0 = none)",   1.0, 0.0, 10.0,  "float"),
    ("map.DROP_RATE_MULTIPLIER",        "map.lua",  "DROP_RATE_MULTIPLIER",        "Monster item drop rate",                1.0, 0.0, 100.0, "float"),
    # (2026-12-06, Mike, Syfin) server: mob_entity.cpp, the Signet crystal roll
    ("map.CRYSTAL_DROP_RATE",           "map.lua",  "CRYSTAL_DROP_RATE",           "Elemental crystal drop rate",           1.0, 0.0, 10.0,  "float"),
    ("map.MOB_GIL_MULTIPLIER",          "map.lua",  "MOB_GIL_MULTIPLIER",          "Gil dropped by monsters",               1.0, 0.0, 100.0, "float"),
    ("main.GIL_RATE",                   "main.lua", "GIL_RATE",                    "Gil from quests",                       1.0, 0.0, 100.0, "float"),
    ("main.AH_PRICE_RATE",              "main.lua", "AH_PRICE_RATE",               "Auction house prices (1 = as they are)", 1.0, 0.1, 10.0, "float"),
    # (2026-11-28) Tailspin33: what NPC shops pay; Field Support (RoflPidgey, off = the era); the Dynamis wait (Art-Machine,
    # on = Phoenix's 72 hours). Keys of our own in the server's settings/default/main.lua (an older server skips them).
    ("main.NPC_SELL_RATE",              "main.lua", "NPC_SELL_RATE",               "NPC sell prices (1 = retail)",          1.0, 0.1, 20.0, "float"),
    ("main.ENABLE_FIELD_SUPPORT",       "main.lua", "ENABLE_FIELD_SUPPORT",        "Field Support from the Field Manuals (1 = on)", 0, 0, 1, "int"),
    # (2026-12-09, Hurami for a player) full page EXP as on retail, not the one-kill era cap (server: fov_no_buffs.lua)
    ("main.FOV_RETAIL_EXP",             "main.lua", "FOV_RETAIL_EXP",              "Retail page EXP for Fields/Grounds of Valor (1 = on)", 0, 0, 1, "int"),
    ("main.DYNAMIS_LOCKOUT",            "main.lua", "DYNAMIS_LOCKOUT",             "Dynamis 72-hour wait (1 = on)",          1, 0, 1, "int"),
    # (2026-11-26, Ziegh) off = the AH simulator stocks only the era's items (ah_sim.py reads it from rates.json)
    ("main.AH_OUT_OF_ERA",              "main.lua", "AH_OUT_OF_ERA",               "Out of era items on the auction house (1 = on)", 0, 0, 1, "int"),
    # (2026-12-23, Redacted, Tetsu; Hurami: "we can do a big job") the bot players' side of the auction house
    # (server: modules/custom/lua/bots_economy.lua; an older server skips them)
    ("main.BOT_AH_SHOPPING",            "main.lua", "BOT_AH_SHOPPING",             "Bots shop at the auction house (1 = on)", 1, 0, 1, "int"),
    ("main.BOT_AH_ONLY",                "main.lua", "BOT_AH_ONLY",                 "Bots buy only what is for sale (1 = on)", 0, 0, 1, "int"),
    ("main.BOT_BUY_RATE",               "main.lua", "BOT_BUY_RATE",                "How much bots buy (1 = as before)",     1.0, 0.0, 5.0, "float"),
    ("main.BOT_PAY_RATE",               "main.lua", "BOT_PAY_RATE",                "What bots will pay (1 = usual price)",  1.0, 0.5, 3.0, "float"),
    ("main.BOT_LIST_RATE",              "main.lua", "BOT_LIST_RATE",               "How much bots list (1 = as before)",    1.0, 0.0, 5.0, "float"),
    ("main.BOT_ASK_RATE",               "main.lua", "BOT_ASK_RATE",                "What bots ask (1 = usual price)",       1.0, 0.5, 3.0, "float"),
    ("main.FAME_RATE",                  "main.lua", "FAME_RATE",                   "Fame from quests (1 = retail)",         1.0, 0.1, 20.0, "float"),
    # (2026-12-04, Kusa7) modules/custom/late/assault_rate.lua: Assault points and promotion points; an older server skips it
    ("main.ASSAULT_POINT_RATE",         "main.lua", "ASSAULT_POINT_RATE",          "Assault points (1 = retail)",           1.0, 1.0, 10.0, "float"),
    # (2026-11-20) lottery NMs (Leaping Lizzy, Valkurm Emperor...): the server reads these since v0.1.49 (spawn_slot.cpp).
    # Chance: a multiplier on each NM's own chance; any negative value = the NM always comes next. 0 counts as 1%.
    # Wait: a multiplier on the time after a kill before the NM can be rolled again; 0 = none.
    ("main.NM_LOTTERY_CHANCE",          "main.lua", "NM_LOTTERY_CHANCE",           "Lottery NM spawn chance (1 = retail, -1 = always)", 1.0, -1.0, 100.0, "float"),
    ("main.NM_LOTTERY_COOLDOWN",        "main.lua", "NM_LOTTERY_COOLDOWN",         "Lottery NM wait after a kill (1 = retail, 0 = none)", 1.0, 0.0, 10.0, "float"),
    ("main.NM_TIMED_RESPAWN",           "main.lua", "NM_TIMED_RESPAWN",            "Timed NM respawn wait (1 = retail)", 1.0, 0.05, 10.0, "float"),
    # (2026-12-06, P, Syfin, Jaymz) server: spawn_handler.cpp registerForRespawn
    ("main.MOB_RESPAWN_RATE",           "main.lua", "MOB_RESPAWN_RATE",            "Monster respawn wait (1 = the era)", 1.0, 0.1, 3.0,  "float"),
    ("main.TABS_RATE",                  "main.lua", "TABS_RATE",                   "Tabs from Fields of Valor",             1.0, 0.0, 100.0, "float"),
    ("main.SPARKS_RATE",                "main.lua", "SPARKS_RATE",                 "Sparks from Records of Eminence",       1.0, 0.0, 100.0, "float"),
    ("main.CASKET_DROP_RATE",           "main.lua", "CASKET_DROP_RATE",            "Treasure casket chance (0.1 = 10%)",    0.15, 0.0, 1.0,   "float"),
    # (2026-11-21) Tetra Master (modules/custom/lua/tetramaster.lua): multipliers on tetramaster_data.lua's chances and
    # prices. The keys are ours, in the server's settings/default/main.lua (an older server skips them: 1x).
    ("main.TM_CARD_DROP_RATE",          "main.lua", "TM_CARD_DROP_RATE",           "Tetra Master cards from monsters",      1.0, 0.0, 20.0,  "float"),
    ("main.TM_CASKET_CARD_RATE",        "main.lua", "TM_CASKET_CARD_RATE",         "Tetra Master cards from caskets",       1.0, 0.0, 6.0,   "float"),
    ("main.TM_GIL_RATE",                "main.lua", "TM_GIL_RATE",                 "Tetra Master gil for a win",            1.0, 0.0, 10.0,  "float"),
    ("main.TM_PRICE_RATE",              "main.lua", "TM_PRICE_RATE",               "Tetra Master card prices",              1.0, 0.1, 5.0,   "float"),
    ("map.SKILLUP_CHANCE_MULTIPLIER",   "map.lua",  "SKILLUP_CHANCE_MULTIPLIER",   "Combat and magic skill-up chance",      1.0, 0.0, 20.0,  "float"),
    ("map.BLUE_LEARN_MULTIPLIER",       "map.lua",  "BLUE_LEARN_MULTIPLIER",       "Blue magic learning chance",            1.0, 0.0, 3.0,   "float"),
    # (2026-11-21, Yache) Sneak / Invisible / Deodorize spells (modules/custom/late/sneak_invis_duration.lua)
    ("main.SNEAK_INVIS_DURATION_MULTIPLIER", "main.lua", "SNEAK_INVIS_DURATION_MULTIPLIER", "Sneak and Invisible duration", 1.0, 0.5, 5.0, "float"),
    ("map.CRAFT_CHANCE_MULTIPLIER",     "map.lua",  "CRAFT_CHANCE_MULTIPLIER",     "Crafting skill-up chance",              1.0, 0.0, 20.0,  "float"),
    ("map.CRAFT_HQ_CHANCE_MULTIPLIER",  "map.lua",  "CRAFT_HQ_CHANCE_MULTIPLIER",  "Crafting high-quality chance",          1.0, 0.0, 20.0,  "float"),
    ("map.FISHING_SKILL_MULTIPLIER",    "map.lua",  "FISHING_SKILL_MULTIPLIER",    "Fishing skill-up chance",               1.0, 0.0, 20.0,  "float"),
    # (2026-11-23, delukard) server: custom/late/comforts.lua scales the Phoenix digging module's experience per find
    ("main.DIG_SKILL_RATE",             "main.lua", "DIG_SKILL_RATE",              "Chocobo digging skill speed",           1.0, 0.0, 20.0,  "float"),
    ("map.FISHING_MINIGAME",            "map.lua",  "FISHING_MINIGAME",            "Fishing minigame (1 = on, 0 = era fishing)", 0, 0, 1, "int"),
    ("main.MAX_LEVEL",                  "main.lua", "MAX_LEVEL",                   "Level cap",                             75,  50,  99,    "int"),
    ("main.ENABLE_COP",                 "main.lua", "ENABLE_COP",                  "Chains of Promathia (1 = on)",          1,   0,   1,     "int"),
    ("main.ENABLE_TOAU",                "main.lua", "ENABLE_TOAU",                 "Treasures of Aht Urhgan (1 = on)",      1,   0,   1,     "int"),
    ("main.ENABLE_WOTG",                "main.lua", "ENABLE_WOTG",                 "Wings of the Goddess (1 = on)",         0,   0,   1,     "int"),
    ("main.ENABLE_ACP",                 "main.lua", "ENABLE_ACP",                  "A Crystalline Prophecy (1 = on)",       0,   0,   1,     "int"),
    ("main.ENABLE_AMK",                 "main.lua", "ENABLE_AMK",                  "A Moogle Kupo d'Etat (1 = on)",         0,   0,   1,     "int"),
    ("main.ENABLE_ASA",                 "main.lua", "ENABLE_ASA",                  "A Shantotto Ascension (1 = on)",        0,   0,   1,     "int"),
    ("main.ENABLE_ABYSSEA",             "main.lua", "ENABLE_ABYSSEA",              "Abyssea (1 = on)",                      0,   0,   1,     "int"),
    ("main.ENABLE_SOA",                 "main.lua", "ENABLE_SOA",                  "Seekers of Adoulin (1 = on)",           0,   0,   1,     "int"),
    ("main.ENABLE_ROV",                 "main.lua", "ENABLE_ROV",                  "Rhapsodies of Vana'diel (1 = on)",      0,   0,   1,     "int"),
    ("main.ENABLE_VOIDWATCH",           "main.lua", "ENABLE_VOIDWATCH",            "Voidwatch NPCs (1 = on)",               0,   0,   1,     "int"),
    ("main.ENABLE_TVR",                 "main.lua", "ENABLE_TVR",                  "Voracious Resurgence (1 = on)",         0,   0,   1,     "int"),
    ("main.RESTRICT_CONTENT",           "main.lua", "RESTRICT_CONTENT",            "Hide switched-off content (1 = on)", 1, 0, 1, "int"),
    ("main.ENABLE_TRUST_QUESTS",        "main.lua", "ENABLE_TRUST_QUESTS",         "Trust quest NPCs (1 = on)", 0, 0, 1, "int"),
    ("main.ENABLE_DAILY_TALLY",         "main.lua", "ENABLE_DAILY_TALLY",          "Gobbie Mystery Box (1 = on)", 0, 0, 1, "int"),
    ("main.HALLOWEEN_2005",             "main.lua", "HALLOWEEN_2005",              "Harvest Festival (Oct 20-Nov 1, 1=on)", 1,   0,   1,     "int"),
    # (2026-11-20) off by default for now: on the November 2026 game version the opening scene stops at the map page and
    # the new character is stuck (Ste, Odeken, tarolin, shujimi): the era event files were made for October. A world
    # that already has a saved value keeps it. Put the default back to 1 once the era files match the game again.
    ("main.NEW_CHARACTER_CUTSCENE",     "main.lua", "NEW_CHARACTER_CUTSCENE",      "New-character cutscenes (1 = on)", 0, 0, 1, "int"),
    # (2026-11-22, suggestions: Dugahst, delukard, PTgamerguy, Ricc) comforts, off = the era (server: custom/late/comforts.lua,
    # merit.cpp)
    ("main.CASKET_SHOW_CODE",           "main.lua", "CASKET_SHOW_CODE",            "Caskets tell you their combination (1 = on)", 0, 0, 1, "int"),
    ("main.BLUE_CASKET_ITEMS",          "main.lua", "BLUE_CASKET_ITEMS",           "Blue caskets hold everyday items (1 = on)", 0, 0, 1, "int"),  # (2026-12-21, Xombie)
    # (2026-12-17, suggestions: Ricc, blitz; the owner) two more comforts, off = the era (server: custom/late/comforts.lua)
    ("main.LEVEL_CAPS_OFF",             "main.lua", "LEVEL_CAPS_OFF",              "Level caps off (1 = on)", 0, 0, 1, "int"),
    ("main.SIGNET_NEVER_EXPIRES",       "main.lua", "SIGNET_NEVER_EXPIRES",        "Signet, Sanction and Sigil never run out (1 = on)", 0, 0, 1, "int"),
    # (2026-12-01, the user: a comfort switch, off = as it is today) server: custom/late/comforts.lua + mob_entity.cpp
    ("main.TRADEABLE_DROPS",            "main.lua", "TRADEABLE_DROPS",             "Drops made Rare/Ex later come tradeable (1 = on)", 0, 0, 1, "int"),
    # (2026-12-21, wildthing; Hurami: "call it helm remedy under comforts") server: custom/late/helm_remedy.lua; an older server lacks the key
    ("main.HELM_REMEDY",                "main.lua", "HELM_REMEDY",                 "Gathering items as extra monster drops (1 = on)", 0, 0, 1, "int"),
    # (2026-12-23, Kiko's idea; Hurami: AscensionXI's HELM, on by default) server: custom/late/helm_skills.lua; an older server lacks the keys
    ("main.HELM_SKILLS",                "main.lua", "HELM_SKILLS",                 "Gathering skills (1 = on)",             1,   0,   1,     "int"),
    ("main.HELM_SKILL_RATE",            "main.lua", "HELM_SKILL_RATE",             "Gathering skill-up speed",              1.0, 0.0, 20.0,  "float"),
    ("main.HELM_CLUSTER_RATE",          "main.lua", "HELM_CLUSTER_RATE",           "Clusters from gathering",               1.0, 0.0, 2.0,   "float"),
    ("main.GUILD_SHOPS_ALWAYS_STOCKED", "main.lua", "GUILD_SHOPS_ALWAYS_STOCKED",  "Guild shops never run out (1 = on)",  1,   0,   1,     "int"),
    ("map.FULL_MERITS",                 "map.lua",  "FULL_MERITS",                 "Every merit starts at its maximum (1 = on)", 0,   0,   1,     "int"),
    # (2026-12-06, Penta / JDHenry86 / krazy; the user: expanded caps, earned, world-wide, hardcore always era) server: merit.cpp
    ("map.MERIT_CAPS_EXPANDED",         "map.lua",  "MERIT_CAPS_EXPANDED",         "Later merit caps, still earned (1 = on)", 0, 0, 1,  "int"),
    ("map.MAX_MERIT_POINTS",            "map.lua",  "MAX_MERIT_POINTS",            "Merit points you can hold",          30,  10,  99,    "int"),
    # (2026-11-22, Velderen; the user: yes, off by default) the auction house answers in every area, for the ahgo add-on
    ("map.AH_ANYWHERE",                 "map.lua",  "AH_ANYWHERE",                 "Auction house from anywhere (1 = on)", 1,  0,   1,     "int"),
    # (2026-11-22, sparkiie; the user: a comfort switch, off = as it is today) Fafnir, Adamantoise and Behemoth by timer
    ("main.LAND_KINGS_TIMED",           "main.lua", "LAND_KINGS_TIMED",            "Land kings on a timer (1 = on, 0 = called at the ???)", 0, 0, 1, "int"),
    # (2026-11-25, the user: a launcher switch) custom/late/nm_timers.lua: timed NMs keep their timers between sessions
    ("main.NM_TIMER_MODE",              "main.lua", "NM_TIMER_MODE",               "Timed NMs between sessions (0 = fresh at every start, 1 = paused while off, 2 = real time)", 1, 0, 2, "int"),
    # (2026-11-27, shamwow_guy; the user: yes) server: custom/late/guild_all_contracts.lua; an older server lacks the key
    ("main.GUILD_ALL_CONTRACTS",        "main.lua", "GUILD_ALL_CONTRACTS",         "Guild points from every guild each day (1 = on, 0 = one contract)", 0, 0, 1, "int"),
    # (2026-11-22, suggestions: Dugahst; the user: on by default) server: custom/late/comforts.lua
    ("main.GUILD_SHOPS_ALWAYS_OPEN",    "main.lua", "GUILD_SHOPS_ALWAYS_OPEN",     "Guild shops always open (1 = on, 0 = era hours)", 1, 0, 1, "int"),
    ("main.CONQUEST_OWN_FIRST",         "main.lua", "CONQUEST_OWN_FIRST",          "Your nation counts as 1st in Conquest (1 = on)", 0, 0, 1, "int"),
    # (2026-11-23, Gilder, stanky kong; the user: on by default) Seekers of Adoulin's crystal storage at the crafting guilds
    # (server: zoneutils.cpp InsertNPCs); an older server without the key ignores it
    # (2026-11-23, Yenkei; the user: a switch, off by default) server: zoneutils.cpp, custom/late/comforts.lua
    ("main.ANCESTRY_MOOGLES",           "main.lua", "ANCESTRY_MOOGLES",            "Ancestry Moogles: free race change (1 = on)", 1, 0, 1, "int"),
    # (2026-11-23, Rysan, Frost) server: custom/late/comforts.lua scales the chest/coffer "illusion" wait
    ("main.TREASURE_WAIT_MULTIPLIER",   "main.lua", "TREASURE_WAIT_MULTIPLIER",    "Chest and coffer wait (1 = the era, 0 = none)", 1.0, 0.0, 2.0, "float"),
    ("main.EPHEMERAL_MOOGLES",          "main.lua", "EPHEMERAL_MOOGLES",           "Ephemeral Moogles keep your crystals (1 = on)", 1, 0, 1, "int"),
    # (2026-12-23, Minx, Dexee; Hurami: like the Ephemeral Moogles) the towns' Porter Moogles keep gear on Moogle Storage
    # Slips (Abyssea era; server: zoneutils.cpp InsertNPCs); an older server lacks the key
    ("main.PORTER_MOOGLES",             "main.lua", "PORTER_MOOGLES",              "Porter Moogles keep gear on storage slips (1 = on)", 1, 0, 1, "int"),
    # (2026-12-19) main.SQUAD_FALLEN_RECALL ("Call fallen mates anytime") is no longer written: folded into the call/death
    # timer (squad_call_cooldown, 0 = no wait). The server keeps the key at its default for Classic squadmates only; a
    # main.lua written with it on goes back to the default at the next PLAY (it was the launcher's value, not a hand edit).
    # FALLEN_RECALL_MERGED below moves a player who had it on to a timer of 0, once.
    # (2026-12-11, Tetsu) server: squad.lua xi.squad.quiet (squad lines) and xi.squad.quietBots (BotChat, BotEmote)
    ("main.QUIET_CHATTER",              "main.lua", "QUIET_CHATTER",               "No squad or bot chatter (1 = on)", 0, 0, 1, "int"),
    # (2026-12-14) the master switch of alliances, a test feature (server: squad.lua xi.squad.alliancesOn); off = the squad as
    # before them. An older server without the key ignores it
    ("main.SQUAD_ALLIANCES",            "main.lua", "SQUAD_ALLIANCES",             "Alliances (test): up to three parties (1 = on)", 0, 0, 1, "int"),
    ("main.MOUNTS",                     "main.lua", "MOUNTS",                      "Mounts: earned in classic content, ridden with /mount (1 = on)", 1, 0, 1, "int"),
    ("main.CHOCOBO_RAISING_PACE",       "main.lua", "CHOCOBO_RAISING_PACE",        "Chocobo raising pace (0 = the era: a real day, 1 = a Vana'diel week, 2 = a Vana'diel day)", 0, 0, 2, "int"),
    ("main.ZONE_AUTO_DISMOUNT",         "main.lua", "ZONE_AUTO_DISMOUNT",          "Get off a rented chocobo at town zone lines (1 = on)", 0, 0, 1, "int"),
    # (2026-11-22, suggestions: Hexblood, VRTRA, Poptart, Gilder) out of era, so the era's value by default. All but the
    # chain time are the server's own settings (LandSandBoat), which had no line here; the chain time is ours
    # (scripts/globals/experience_points.lua). The server reads the HP and MP multipliers from 0.1 to 2.
    ("main.EXP_CHAIN_TIME_MULTIPLIER",  "main.lua", "EXP_CHAIN_TIME_MULTIPLIER",   "Experience chain time",              1.0, 1.0, 5.0,   "float"),
    ("map.ALL_MOBS_GIL_BONUS",          "map.lua",  "ALL_MOBS_GIL_BONUS",          "Gil every monster drops, per level (0 = off)", 0, 0, 50, "int"),
    # (2026-11-22, delukard) minutes a party waits between two seals (server: mob_entity.cpp specialDropCooldown)
    ("main.SEAL_DROP_MINUTES",          "main.lua", "SEAL_DROP_MINUTES",           "Wait between seals, minutes (5 = as it was, 0 = none)", 3, 0, 5, "int"),
    ("map.SUBJOB_RATIO",                "map.lua",  "SUBJOB_RATIO",                "Support job level (1 = half, 2 = two thirds, 3 = equal)", 1, 1, 3, "int"),
    # (2026-11-22, delukard) your own HP and MP; squad mates follow (charutils.cpp, trustutils.cpp)
    ("map.PLAYER_HP_MULTIPLIER",        "map.lua",  "PLAYER_HP_MULTIPLIER",        "Your HP: you and your squad",        1.0, 0.5, 3.0,   "float"),
    ("map.PLAYER_MP_MULTIPLIER",        "map.lua",  "PLAYER_MP_MULTIPLIER",        "Your MP: you and your squad",        1.0, 0.5, 3.0,   "float"),
    ("map.MOB_HP_MULTIPLIER",           "map.lua",  "MOB_HP_MULTIPLIER",           "Monster HP",                         1.0, 0.1, 2.0,   "float"),
    ("map.NM_HP_MULTIPLIER",            "map.lua",  "NM_HP_MULTIPLIER",            "Notorious monster HP",               1.0, 0.1, 2.0,   "float"),
    ("map.MOB_MP_MULTIPLIER",           "map.lua",  "MOB_MP_MULTIPLIER",           "Monster MP",                         1.0, 0.1, 2.0,   "float"),
    ("map.NM_MP_MULTIPLIER",            "map.lua",  "NM_MP_MULTIPLIER",            "Notorious monster MP",               1.0, 0.1, 2.0,   "float"),
    ("map.PLAYER_TP_MULTIPLIER",        "map.lua",  "PLAYER_TP_MULTIPLIER",        "TP gain: you, your squad and pets",  1.0, 0.25, 3.0,  "float"),
    ("map.MOB_TP_MULTIPLIER",           "map.lua",  "MOB_TP_MULTIPLIER",           "TP gain: monsters",                  1.0, 0.25, 3.0,  "float"),
    # (2026-11-22, Poptart; the user: the one "damage taken" rule and the per-type ones as well) The damage taken rule
    # is ours (server: custom/late/comforts.lua); the five powers are the server's own settings.
    ("main.PLAYER_DAMAGE_TAKEN_MULTIPLIER", "main.lua", "PLAYER_DAMAGE_TAKEN_MULTIPLIER", "Damage you and your squad take", 1.0, 0.5, 2.0, "float"),
    ("main.WEAPON_SKILL_POWER",         "main.lua", "WEAPON_SKILL_POWER",          "Weapon skill damage",                1.0, 0.25, 3.0,  "float"),
    ("main.ELEMENTAL_POWER",            "main.lua", "ELEMENTAL_POWER",             "Elemental magic damage",             1.0, 0.25, 3.0,  "float"),
    ("main.DIVINE_POWER",               "main.lua", "DIVINE_POWER",                "Divine magic damage",                1.0, 0.25, 3.0,  "float"),
    ("main.NINJUTSU_POWER",             "main.lua", "NINJUTSU_POWER",              "Ninjutsu damage",                    1.0, 0.25, 3.0,  "float"),
    ("main.BLUE_POWER",                 "main.lua", "BLUE_POWER",                  "Blue magic damage",                  1.0, 0.25, 3.0,  "float"),
    ("main.DARK_POWER",                 "main.lua", "DARK_POWER",                  "Dark magic damage",                  1.0, 0.25, 3.0,  "float"),
    ("main.HOMEPOINT_TELEPORT",         "main.lua", "HOMEPOINT_TELEPORT",          "Home Point teleports (1 = on, 0 = classic)", 1, 0, 1, "int"),
    ("main.ENABLE_SURVIVAL_GUIDE",      "main.lua", "ENABLE_SURVIVAL_GUIDE",       "Survival Guide teleports (1 = on, 0 = classic)", 1, 0, 1, "int"),
    ("main.JEUNO_OP_WARP",              "main.lua", "JEUNO_OP_WARP",               "Outpost warp NPC in Lower Jeuno (1 = on)", 0, 0, 1, "int"),
    ("main.AF_UPGRADE_MIDNIGHT",        "main.lua", "AF_UPGRADE_MIDNIGHT",         "AF/relic armor +1 ready at the next Vana'diel midnight (1 = on)", 0, 0, 1, "int"),
    ("map.BASE_SPEED",                  "map.lua",  "BASE_SPEED",                  "Run speed (40 = the era, 50 = retail)", 40,  40,  120,   "int"),
    ("map.MOUNT_SPEED",                 "map.lua",  "MOUNT_SPEED",                 "Chocobo and mount speed (80 = retail)", 80,  50,  150,   "int"),
]
RATE_DEFAULTS = {f[0]: f[4] for f in RATE_FIELDS}
# (2026-11-23, the user: the "eradefault" profile is the new default for NEW installs; v3) seven RATE_FIELDS defaults above
# (pages exp 0.128, caskets 15%, era fishing, guild shops stocked, AH from anywhere, Ancestry Moogles, seals 3 min), the AH
# simulator on, training dummies off and bots 300 / 180. An existing rates.json keeps what it says (load_rates).
RATE_DEFAULTS.update({"all_crafts": True, "ah_sim": True, "era_exp": True, "conquest_sim": True, "claim_shield": False,
                      "defaults_version": 4})
RATE_DEFAULTS.update({"crowds": True, "crowds_per_zone": 15})   # ambient crowds (modules/custom/lua/crowds.lua)
# XITrove (account-wide item storage, server module xitrove.cpp): OFF unless the player switches it on. The switch
# alone is not enough: main.XITROVE_ENABLED is written true only when launcher_trove.preflight passed in this very
# launch (apply_rates, "xitrove_ok"). Not part of rate profiles: it belongs to one PC's world, not to a set of rates.
RATE_DEFAULTS.update({"xitrove": False})
# (2026-12-03 evening) Level 3, squad bags for the whole world (squad-bags-levels-plan-2026-12-03.md): written to
# main.XITROVE_SQUAD_BAGS only together with XITROVE_ENABLED (so the trove off = bags off, D1). Per PC like "xitrove".
RATE_DEFAULTS.update({"xitrove_squad_bags": False})
# (2026-12-26, wildthing) Port, the travel window (addons-src/Port, launcher_port.py): only whether the add-on loads with
# the game on this PC, nothing for the server. Off unless the player switches it on; never in a shared profile.
RATE_DEFAULTS.update({"port_window": False})
XITROVE_CAPACITY = 1000          # stored stacks per account
RATE_DEFAULTS.update({"crowds_chat": True, "crowds_chat_amount": "normal", "crowds_chat_ai": True})   # crowd chat (crowds_chat.lua)
RATE_DEFAULTS.update({"crowds_field": True, "crowds_field_parties": 1})   # field parties (crowds_field.lua)
RATE_DEFAULTS.update({"bots": True, "bots_roster": 300, "bots_online": 180})   # bot players (bots.lua, bots_life.lua)
# (2026-11-23, Meli; the user: allowed, with a warning) the usual top values, and how far a strong PC may go past them
BOTS_ROSTER_SAFE, BOTS_ONLINE_SAFE = 600, 550
BOTS_ROSTER_MAX, BOTS_ONLINE_MAX = 2000, 1500
RATE_DEFAULTS.update({"bots_growth": "realistic"})
BUFF_RANGES = ("retail", "extended")   # party buffs on trusts, squad mates and pets: inside the effect's radius, or at any distance
RATE_DEFAULTS.update({"buff_range": "retail"})   # map.lua TRUST_AOE_RANGE (newer servers only; older ones skip it)
# (2026-12-14, the owner; Discord tealeah) the perks of a squad mate that comes as a character (Squadmates New), one switch
# each for the whole world (design 3.3), all on by default. They were one choice before (squad_perks: "comforts" = all on,
# "normal" = all off): old_squad_perks reads it from an older rates.json or saved build. The names are the server's
# (modules/custom/v2/member.lua M.PERKS), which reads modules/custom/lua/perks_config.lua. Its other two have settings of
# their own: sharedGear (Squad gear) and unseen (squad_aggro).
# (alliances) the server's alliance entry waivers (member.lua M.WAIVERS) follow these switches: all off = "Normal rules",
# anything else = the "Squadmate comforts" values (a GM sets one apart with !recruit perk).
SQUAD_PERKS = ("supplies", "spells", "maxSkills", "keepLevel", "callBack", "fastRest", "noShare", "ownerMerits",
               "ownerProgress", "jobAnywhere", "levelLimit", "noAfflictor")
SQUAD_PERK_KEYS = {"squad_perk_" + name: name for name in SQUAD_PERKS}
RATE_DEFAULTS.update({key: True for key in SQUAD_PERK_KEYS})


def old_squad_perks(saved):
    """What the one choice of before (squad_perks) comes to as switches: {} when there is none, or the switches are there."""
    word = saved.get("squad_perks")
    if word not in ("comforts", "normal") or any(key in saved for key in SQUAD_PERK_KEYS):
        return {}
    out = {key: word == "comforts" for key in SQUAD_PERK_KEYS}
    if word == "normal":
        out["squad_aggro"] = True        # (with Normal rules monsters always noticed them, whatever the switch said)
    return out


RATE_DEFAULTS.update({"squad_aggro": False})   # (2026-12-11, Hurami) on = monsters notice squad mates that are characters
RATE_DEFAULTS.update({"bots_head_start": False, "bots_head_start_done": False})   # one-time bot head start (bots_growth.lua)
RATE_DEFAULTS.update({"squad_all_gear": False})   # (Yache) every piece of gear counts as given to the squad (squad.lua squadAllGear)
RATE_DEFAULTS.update({"bots_pass_loot": True})   # (delukard) bot players in your party pass every drop at once (bots.cpp)
# (2026-11-21) crowd members through the gates / stopping for each other, bot players' emotes, death memory, life
# stories, gate travel and (2026-12-01) Signet (modules/custom/lua/extras.lua reads extras_config.lua; in game: !extras). All on by default.
EXTRAS_KEYS = ("crowd_gates", "crowd_meet", "bot_social", "bot_memory", "bot_story", "bot_gates", "bot_signet")
RATE_DEFAULTS.update({key: True for key in EXTRAS_KEYS})
RATE_DEFAULTS.update({"training_dummies": False, "training_dummies_explicit": False})   # (Jon Tanta) !sandbox training dummies in Rolanberry Fields (squad_sandbox.lua). On by default since 0.3.3a; _explicit = the player chose the switch himself, so only then is a saved False kept
RATE_DEFAULTS.update({"squad_keep_gear": False})   # gear given to the squad is unlocked and you keep the piece (squad.lua squadKeepGear)
RATE_DEFAULTS.update({"spell_scrolls": False})  # squad mates need scrolls for spells of level 18+ (blue magic from monsters) (squad.lua)
RATE_DEFAULTS.update({"weddings": True})   # (2026-11-27) the 2009 wedding service (modules/wedding, from KiplingFFXI); dev-only switch on the Era page
RATE_DEFAULTS.update({"pankration": True})   # (2026-12-12) Pankration (modules/pankration, Sept 2007, in era); Rules > Expansions
RATE_DEFAULTS.update({"wotg_nms": False})   # (2026-12-20) the WotG-era NMs in older areas (modules/custom/data/wotg_nms) and their recipes; RULES > Notorious monsters
RATE_DEFAULTS.update({"short_quest_waits": True})   # Chocobo's Wounds 1 minute, Forge Your Destiny 1 hour (late/quest_waits.lua)
RATE_DEFAULTS.update({"dyna_currency_ah": False})   # (2026-12-08, Torvo) on = Dynamis currency can go on the auction house (dyna_ah.py clears NoAuction in the game's item file)
RATE_DEFAULTS.update({"defense_skillups_always": False})   # (2026-12-14, Darkroot) on = parry, shield and guard skill up on every hit (map.DEFENSIVE_OLD_SKILLUP_STYLE false); off = the era: only when it happens
RATE_DEFAULTS.update({"gear_scaling_sync": False})   # (2026-12-07, UnNamedKiller) on = gear above your synced level stays on, its stats scaled down (map.DISABLE_GEAR_SCALING false)
RATE_DEFAULTS.update({"event_harvest": True, "event_starlight": True, "event_egg_hunt": True, "event_horro": True, "event_doll": True, "event_new_year": True})   # one switch per seasonal event (events_mode.lua)
RATE_DEFAULTS.update({"events": "date"})   # seasonal events: "date" (their own dates), "on" (all year), "off" (events_mode.lua)
RATE_DEFAULTS.update({"modern_stacks": True})   # item stacks as in today's game (12 / 99); off = Phoenix's era stacks (stack_mode.py)
RATE_DEFAULTS.update({"full_bags": True})   # every bag (inventory, Mog Safe, Satchel, Sack, Case, Wardrobes) at 80 from the start (crystalboy_quests.lua)
RATE_DEFAULTS.update({"squad_call_cooldown": 5})   # the call/death timer: minutes before a squadmate or bot player can come after its call or its fall (squad_config.lua call_cooldown_min)
FALLEN_RECALL_MERGED = "fallen_recall_merged"   # (2026-12-19) every rates.json this launcher writes says the Q8 move has run (fallen_recall_was_on)
RATE_DEFAULTS[FALLEN_RECALL_MERGED] = True
RATE_DEFAULTS.update({"squad_chat": True, "squad_chat_written": False})   # squad mates answer in party chat with the local AI (squad-chat/squad_chat.py)

# ---------- the world: install-time choice, also on the Rates tab ----------
# Each world is a set of the switches above. Picking one only fills them in; any switch can still be changed by hand
# (the Rates tab then shows "Custom").
WORLDS = {
    "quiet": ("Quiet world", "No town crowds or bot players. Squad mates use their built-in lines, and nothing uses the "
                             "AI. Best for slower PCs."),
    "living": ("Living world", "Town crowds, parties in the field, bot players who level, craft and chat with "
                               "built-in lines, and a stocked auction house. No AI download."),
    "living_ai": ("Living world + AI chat", "The living world, plus AI-written crowd chatter, bot players who answer "
                                            "you, and squad mates who talk. Needs Ollama and a model (about 8 GB of "
                                            "video memory); best on strong PCs."),
}
WORLD_SWITCHES = {
    "quiet": {"crowds": False, "crowds_chat": False, "crowds_chat_ai": False, "crowds_field": False, "bots": False, "squad_chat": False},
    "living": {"crowds": True, "crowds_chat": True, "crowds_chat_ai": False, "crowds_field": True, "bots": True, "squad_chat": False},
    "living_ai": {"crowds": True, "crowds_chat": True, "crowds_chat_ai": True, "crowds_field": True, "bots": True, "squad_chat": True},
}
# worlds that also switch the auction house simulator on (it stays the player's own switch afterwards)
LIVING_AH = ("living", "living_ai")
# crowd size per town, bot players in the roster, bot players online at once
POPULATIONS = {"small": ("Small", 10, 100, 40), "medium": ("Medium", 20, 200, 150), "large": ("Large", 30, 300, 500)}


def apply_world(rates, world=None, population=None):
    """The rates with a world's switches and a population's sizes filled in (either can be None to leave it)."""
    out = dict(rates)
    if world in WORLD_SWITCHES:
        out.update(WORLD_SWITCHES[world])
        if world in LIVING_AH:
            out["ah_sim"] = True    # a living world starts with a stocked auction house (not part of world_of)
    if population in POPULATIONS:
        _label, crowd, roster, online = POPULATIONS[population]
        out.update({"crowds_per_zone": crowd, "bots_roster": roster, "bots_online": online})
    return out


def world_of(rates):
    """Which world the switches match, or "custom"."""
    for key, switches in WORLD_SWITCHES.items():
        if all(bool(rates.get(k, RATE_DEFAULTS.get(k))) == v for k, v in switches.items()):
            return key
    return "custom"


def population_of(rates):
    for key, (_label, crowd, roster, online) in POPULATIONS.items():
        if (rates.get("crowds_per_zone"), rates.get("bots_roster"), rates.get("bots_online")) == (crowd, roster, online):
            return key
    return "custom"


def needs_ai(rates):
    """True when something in this world talks through the local AI (Ollama)."""
    chat_ai = rates.get("crowds_chat_ai", True) and (rates.get("crowds", True) or rates.get("bots", True))
    # (2026-12-11) squad mates on written lines need no model (squad_chat.py --stub)
    squad_ai = rates.get("squad_chat", True) and not rates.get("squad_chat_written", False)
    if int(rates.get("main.QUIET_CHATTER", 0) or 0) == 1:      # (2026-12-11) nobody in the squad talks: no model for it
        squad_ai = False
    return bool(squad_ai or chat_ai)


# ---------- the interface: XIUI (an addon, stable) or XIUIplus (a plugin, alpha) ----------
INTERFACES = {"xiui": ("XIUI", "addon", "xiui"), "xiuiplus": ("XIUIplus", "plugin", "XIUIplus")}


def interface_of(manager):
    """"xiui", "xiuiplus", "both" or "none", from what the managed script loads."""
    addons, plugins = manager.enabled("addon"), manager.enabled("plugin")
    have = [key for key, (_label, kind, name) in INTERFACES.items() if name.lower() in (addons if kind == "addon" else plugins)]
    return have[0] if len(have) == 1 else ("both" if have else "none")


def set_interface(manager, choice):
    """Loads one interface and unloads the other (they draw the same windows)."""
    for key, (_label, kind, name) in INTERFACES.items():
        manager.set(kind, name, key == choice)

EXPANSION_IDS = ["main.ENABLE_COP", "main.ENABLE_TOAU", "main.ENABLE_WOTG", "main.ENABLE_ACP", "main.ENABLE_AMK", "main.ENABLE_ASA",
                 "main.ENABLE_ABYSSEA", "main.ENABLE_SOA", "main.ENABLE_ROV", "main.ENABLE_VOIDWATCH", "main.ENABLE_TVR"]

RATE_PRESETS = {
    "Classic (retail rates)": {"era_exp": False},
    "All expansions on": {fid: 1 for fid in EXPANSION_IDS},
    # The real pre-2011 tables: the base exp table and the per-monster caps (200 / 250 / 300) from the Classic FFXI wiki.
    # The exp rate goes back to 1.0, because the tables themselves carry the era pace.
    "Aht Urhgan era (real exp tables)": {"era_exp": True},
    "Relaxed solo": {"era_exp": False, "map.EXP_RATE": 2.0, "main.EXP_RATE": 2.0, "main.BOOK_EXP_RATE": 2.0, "main.ROE_EXP_RATE": 2.0, "map.CAPACITY_RATE": 2.0,
                     "map.DROP_RATE_MULTIPLIER": 1.5, "map.MOB_GIL_MULTIPLIER": 1.5, "main.GIL_RATE": 1.5, "main.CASKET_DROP_RATE": 0.15,
                     "map.SKILLUP_CHANCE_MULTIPLIER": 2.0, "map.CRAFT_CHANCE_MULTIPLIER": 2.0, "map.FISHING_SKILL_MULTIPLIER": 2.0, "main.DIG_SKILL_RATE": 2.0,
                     "main.HELM_SKILL_RATE": 2.0},
    "Fast": {"era_exp": False, "map.EXP_RATE": 5.0, "main.EXP_RATE": 5.0, "main.BOOK_EXP_RATE": 5.0, "main.ROE_EXP_RATE": 5.0, "map.CAPACITY_RATE": 5.0,
             "map.EXP_LOSS_RATE": 0.5, "map.DROP_RATE_MULTIPLIER": 2.0, "map.MOB_GIL_MULTIPLIER": 3.0, "main.GIL_RATE": 3.0,
             "main.TABS_RATE": 3.0, "main.CASKET_DROP_RATE": 0.25, "map.SKILLUP_CHANCE_MULTIPLIER": 4.0, "map.CRAFT_CHANCE_MULTIPLIER": 4.0,
             "map.CRAFT_HQ_CHANCE_MULTIPLIER": 1.5, "map.FISHING_SKILL_MULTIPLIER": 4.0, "main.DIG_SKILL_RATE": 4.0,
             "main.HELM_SKILL_RATE": 4.0},
}

# Player installs (first-run setup) only see the options that fit this era project. The rest stay at their era values
# (the RATE_DEFAULTS above): level cap 75, everything after Aht Urhgan off, switched-off content hidden, no Trust quests
# or Gobbie Mystery Box, the Harvest Festival as set, and the Aht Urhgan-era exp tables on. The dev launcher shows all of it.
PLAYER_HIDDEN_RATES = {"map.CAPACITY_RATE", "main.SPARKS_RATE", "main.MAX_LEVEL", "main.ENABLE_WOTG", "main.ENABLE_ACP",
                       "main.ENABLE_AMK", "main.ENABLE_ASA", "main.ENABLE_ABYSSEA", "main.ENABLE_SOA", "main.ENABLE_ROV",
                       "main.ENABLE_VOIDWATCH", "main.ENABLE_TVR", "main.RESTRICT_CONTENT", "main.ENABLE_TRUST_QUESTS",
                       "main.ENABLE_DAILY_TALLY", "main.HALLOWEEN_2005",
                       "main.ROE_EXP_RATE"}   # (Records of Eminence are not in this era: Senna, 2026-11-18)
# (2026-12-04, Hurami) the three presets are his builds: Era+ (our default), Era Classic and Easy mode (launcher_presets.py).
# Era+ is the default for NEW installs (v5); an existing rates.json keeps what it says: a key it never saved keeps the
# v4 default it had (V4_DEFAULTS, load_rates). The world's population (bots, crowds) is the World page's, not a preset's.
import launcher_presets as _presets   # noqa: E402
V4_DEFAULTS = {k: RATE_DEFAULTS[k] for k in _presets.preset("Era+") if k in RATE_DEFAULTS and RATE_DEFAULTS[k] != _presets.ERA_PLUS[k]}
RATE_DEFAULTS.update(_presets.preset("Era+"))
RATE_DEFAULTS["defaults_version"] = 6
# V2 only. Keep the value for older readers of rates.json, outside the editable fields.
RATE_DEFAULTS["main.SQUAD_BODIES"] = 2
for _name in _presets.NAMES:
    RATE_PRESETS[_name] = _presets.preset(_name)
RATE_PRESETS["Era default"] = {}                       # (the old name: the defaults, which are Era+ now)
PLAYER_RATE_PRESETS = list(_presets.NAMES)
# (2026-12-14, 35Mill_: Guardian used to edit this file to add its profiles) mods that are on bring their own rate profiles
# and can show settings the player launcher hides (their mod.json "presets" and "show_rates", launcher_mods.py). Read once,
# when the launcher starts; a mod's profile never replaces one of ours, and only known settings are taken.
try:
    import launcher_mods as _mods
    for _name, _rates in _mods.extra_presets(KIT_DIR).items():
        if _name not in RATE_PRESETS:
            RATE_PRESETS[_name] = {k: v for k, v in _rates.items() if k in RATE_DEFAULTS and k != "main.SQUAD_BODIES"}
            PLAYER_RATE_PRESETS.append(_name)
    PLAYER_HIDDEN_RATES = PLAYER_HIDDEN_RATES - _mods.extra_shown_rates(KIT_DIR)
except Exception as _problem:      # never let a mod stop the launcher
    print("Mods' rate profiles not loaded:", _problem)


def lock_player_rates(rates):
    """A player's rates with the hidden options back at their era values (a preset or an old rates.json can't change them)."""
    out = dict(rates)
    for key in PLAYER_HIDDEN_RATES:
        out[key] = RATE_DEFAULTS[key]
    out["era_exp"] = True
    out["main.SQUAD_BODIES"] = 2
    return out


def rates_path(here):
    return os.path.join(here, "rates.json")


def clean_rate(field, value):
    """Turn whatever was typed into a valid number for that field (falls back to the default)."""
    _id, _file, _key, _label, default, lo, hi, kind = field
    try:
        number = float(str(value).strip().replace(",", "."))
    except ValueError:
        return default
    number = max(lo, min(hi, number))
    return int(round(number)) if kind in ("int", "bool") else round(number, 3)


def write_kit_paths(server_dir, kit_dir=None, ashita_dir=None):
    """Where the kit and Ashita are, for the server's Lua (squad chat bridge, Crystal Boy claims).
    modules/custom/lua/kit_paths.lua, rewritten every launch; the Lua falls back to C:/FFXISOLO and
    C:/Ashita-v4beta-main when it is missing."""
    def lua_path(p):
        p = str(p).replace("\\", "/")
        return (p if p.endswith("/") else p + "/").replace("'", "\\'")
    module_dir = os.path.join(server_dir, "modules", "custom", "lua")
    os.makedirs(module_dir, exist_ok=True)
    parts = ["kit = '%s'" % lua_path(kit_dir or KIT_DIR)]
    if ashita_dir:
        parts.append("ashita = '%s'" % lua_path(ashita_dir))
    with open(os.path.join(module_dir, "kit_paths.lua"), "w", encoding="utf-8", newline="\n") as f:
        f.write("-- Written by the XI: Forever Offline launcher. Do not edit: it is rewritten every launch.\n")
        f.write("return { " + ", ".join(parts) + " }\n")


def write_crowds_config(server_dir, rates):
    """Ambient crowds + chat settings for modules/custom/lua/crowds.lua (rewritten every launch)."""
    amount = rates.get("crowds_chat_amount", "normal")
    amount = amount if amount in ("quiet", "normal", "busy") else "normal"
    module_dir = os.path.join(server_dir, "modules", "custom", "lua")
    os.makedirs(module_dir, exist_ok=True)
    with open(os.path.join(module_dir, "crowds_config.lua"), "w", encoding="utf-8", newline="\n") as f:
        f.write("-- Written by the XI: Forever Offline launcher (Rates tab). Do not edit: it is rewritten every launch.\n")
        f.write("return { enabled = %s, per_zone = %d, chat = %s, chat_amount = '%s', chat_ai = %s, field = %s, field_parties = %d }\n" % (
            "true" if rates.get("crowds", True) else "false", clean_crowd_size(rates.get("crowds_per_zone", 30)),
            "true" if rates.get("crowds_chat", True) else "false", amount,
            "true" if rates.get("crowds_chat_ai", True) else "false",
            "true" if rates.get("crowds_field", True) else "false", max(0, min(3, int(rates.get("crowds_field_parties", 1) or 0)))))
    with open(os.path.join(module_dir, "bots_config.lua"), "w", encoding="utf-8", newline="\n") as f:
        f.write("-- Written by the XI: Forever Offline launcher (Rates tab). Do not edit: it is rewritten every launch.\n")
        growth = rates.get("bots_growth", "realistic")
        growth = growth if growth in ("off", "realistic", "fast") else "realistic"
        head_start = bool(rates.get("bots_head_start")) and not rates.get("bots_head_start_done")
        f.write("return { enabled = %s, roster = %d, online = %d, growth = '%s', head_start = %s, pass_loot = %s }\n" % (
            "true" if rates.get("bots", True) else "false", max(0, min(BOTS_ROSTER_MAX, int(rates.get("bots_roster", 100) or 0))),
            max(0, min(BOTS_ONLINE_MAX, int(rates.get("bots_online", 50) or 0))), growth, "true" if head_start else "false",
            "true" if rates.get("bots_pass_loot", True) else "false"))
    with open(os.path.join(module_dir, "extras_config.lua"), "w", encoding="utf-8", newline="\n") as f:
        f.write("-- Written by the XI: Forever Offline launcher (Rates tab). Do not edit: it is rewritten every launch.\n")
        f.write("return { %s }\n" % ", ".join(
            "%s = %s" % (key, "true" if rates.get(key, True) else "false") for key in EXTRAS_KEYS))
    with open(os.path.join(module_dir, "squad_config.lua"), "w", encoding="utf-8", newline="\n") as f:
        f.write("-- Written by the XI: Forever Offline launcher (Rates tab). Do not edit: it is rewritten every launch.\n")
        f.write("return { call_cooldown_min = %d, spell_scrolls = %s, keep_gear = %s, training_dummies = %s, all_gear = %s }\n" % (
            clean_call_cooldown(rates.get("squad_call_cooldown", 5)), "true" if rates.get("spell_scrolls", False) else "false",
            "true" if rates.get("squad_keep_gear", False) else "false", "true" if rates.get("training_dummies", True) else "false",
            "true" if rates.get("squad_all_gear", False) else "false"))
    with open(os.path.join(module_dir, "perks_config.lua"), "w", encoding="utf-8", newline="\n") as f:
        perks = {name: bool(rates.get(key, True)) for key, name in SQUAD_PERK_KEYS.items()}
        f.write("-- Written by the XI: Forever Offline launcher (Rules page). Do not edit: it is rewritten every launch.\n")
        # (2026-12-11, Hurami) notice = true: the perk "Monsters don't notice it" is off whatever the rest says.
        # preset: for an older server, which knows the two words only
        f.write("return { preset = '%s', notice = %s, perks = { %s } }\n" % (
            "comforts" if any(perks.values()) else "normal", "true" if rates.get("squad_aggro", False) else "false",
            ", ".join("%s = %s" % (name, "true" if on else "false") for name, on in perks.items())))
    with open(os.path.join(module_dir, "storage_config.lua"), "w", encoding="utf-8", newline="\n") as f:
        f.write("-- Written by the XI: Forever Offline launcher (Rates tab). Do not edit: it is rewritten every launch.\n")
        f.write("return { full_bags = %s }\n" % ("true" if rates.get("full_bags", True) else "false"))
    with open(os.path.join(module_dir, "quest_waits_config.lua"), "w", encoding="utf-8", newline="\n") as f:
        f.write("-- Written by the XI: Forever Offline launcher (Rates tab). Do not edit: it is rewritten every launch.\n")
        f.write("return { short = %s }\n" % ("true" if rates.get("short_quest_waits", True) else "false"))
    with open(os.path.join(module_dir, "events_config.lua"), "w", encoding="utf-8", newline="\n") as f:
        f.write("-- Written by the XI: Forever Offline launcher (Rates tab). Do not edit: it is rewritten every launch.\n")
        f.write("return { mode = '%s', harvest = %s, starlight = %s, egg_hunt = %s, horro = %s, doll_festival = %s, new_year = %s }\n" % (
            clean_events(rates.get("events", "date")),
            *("true" if rates.get(k, True) else "false" for k in ("event_harvest", "event_starlight", "event_egg_hunt", "event_horro", "event_doll", "event_new_year"))))


EVENTS_MODES = ("date", "on", "off")


def clean_events(value):
    """Seasonal events setting: "date", "on" or "off" (anything else falls back to "date")."""
    return value if value in EVENTS_MODES else "date"


def clean_call_cooldown(value):
    """The call/death timer: minutes before a squadmate or bot player can come to you after its last call or its fall,
    0-30 (anything else falls back to 5). Written as squad_config.lua call_cooldown_min."""
    try:
        return max(0, min(30, int(round(float(str(value).strip().replace(",", "."))))))
    except ValueError:
        return 5


def fallen_recall_was_on(saved):
    """(2026-12-19, the owner, Q8) "Call fallen mates anytime" (main.SQUAD_FALLEN_RECALL) is folded into the call/death
    timer: a player who had it on gets the timer at 0. True only for settings written before that change (a rates.json
    or a rate profile without FALLEN_RECALL_MERGED) that have the comfort on. Every rates.json this launcher writes has
    FALLEN_RECALL_MERGED and no longer the old key, so the move happens once."""
    if not isinstance(saved, dict) or saved.get(FALLEN_RECALL_MERGED):
        return False
    try:
        return int(float(saved.get("main.SQUAD_FALLEN_RECALL", 0) or 0)) == 1
    except (TypeError, ValueError, OverflowError):     # ("1e999", Infinity, NaN: not on)
        return False


_SETTING_LINE = re.compile(r"""(?m)^(\s*)([A-Z][A-Z0-9_]*)(\s*=\s*)(-?\d[\d.]*|true|false|'[^'\n]*'|"[^"\n]*")""")


def carry_hand_edits(text, base, old, managed):
    """Settings the player changed by hand in a launcher-written file (old differs from base, what the launcher wrote
    then) are put into the new text. Simple values only (numbers, true/false, quoted text); keys in managed are the
    launcher's own and are never carried. Returns (new text, list of the keys kept)."""
    before = {m.group(2): m.group(4) for m in _SETTING_LINE.finditer(base)}
    now = {m.group(2): m.group(4) for m in _SETTING_LINE.finditer(old)}
    kept = []
    for key, value in now.items():
        if key in managed or key not in before or before[key] == value:
            continue
        pattern = re.compile(r"(?m)^(\s*" + re.escape(key) + r"\s*=\s*)(-?\d[\d.]*|true|false|'[^'\n]*'|\"[^\"\n]*\")")
        text, count = pattern.subn(lambda m, v=value: m.group(1) + v, text, count=1)
        if count:
            kept.append(key)
    return text, kept


def clean_crowd_size(value):
    """Ambient crowds: adventurers per area, 0-40 (anything else falls back to 15)."""
    try:
        return max(0, min(40, int(round(float(str(value).strip().replace(",", "."))))))
    except ValueError:
        return 15


# Settings that players set by hand in settings/main.lua before the launcher had a box for them. The first time the
# launcher sees no saved value for one, it takes the value from that file instead of the default, so an update does not
# quietly undo a hand edit (the launcher writes its own value over the file from then on).
ADOPTED_RATES = ("main.NM_LOTTERY_CHANCE", "main.NM_LOTTERY_COOLDOWN")


def _adopt_hand_edits(here, rates, saved):
    try:
        missing = [f for f in RATE_FIELDS if f[0] in ADOPTED_RATES and f[0] not in saved]
        if not missing:
            return
        with open(os.path.join(here, "config.json"), "r", encoding="utf-8-sig") as f:
            server_dir = json.load(f).get("server_dir") or ""
        for field in missing:
            path = os.path.join(server_dir, "settings", field[1])
            if not os.path.exists(path):
                continue
            with open(path, "r", encoding="utf-8-sig", errors="replace") as f:
                found = re.search(r"(?m)^\s*" + re.escape(field[2]) + r"\s*=\s*(-?\d+(?:\.\d+)?)\s*,", f.read())
            if found:
                rates[field[0]] = clean_rate(field, found.group(1))
    except Exception:
        pass      # (no config.json yet, an unreadable file: the defaults stand)


def plays_era_classic(saved):
    """True for a saved rates.json with the three comforts off that Era Classic's card names: classic bags, classic stacks
    and no Home Point teleports. A new rule that is on by default but off in Era Classic stays off for such an install."""
    return (saved.get("full_bags") is False and saved.get("modern_stacks") is False
            and saved.get("main.HOMEPOINT_TELEPORT") == 0)


def load_rates(here):
    rates = dict(RATE_DEFAULTS)
    try:
        with open(rates_path(here), "r", encoding="utf-8-sig") as f:
            saved = json.load(f)
        for field in RATE_FIELDS:
            if field[0] in saved:
                rates[field[0]] = clean_rate(field, saved[field[0]])
        _adopt_hand_edits(here, rates, saved)
        for flag in ("all_crafts", "ah_sim", "era_exp", "conquest_sim", "xitrove", "xitrove_squad_bags", "port_window"):
            if flag in saved:
                rates[flag] = bool(saved[flag])
        if "ah_sim" not in saved:
            rates["ah_sim"] = False     # (an older rates.json without the key had it off: the v3 default is for new installs)
        if int(saved.get("defaults_version", 1) or 1) < 3 and "main.ANCESTRY_MOOGLES" not in saved:
            rates["main.ANCESTRY_MOOGLES"] = 0   # (new in v0.3.5: on for a new install, off for one that was already there)
        if int(saved.get("defaults_version", 1) or 1) < 4 and rates.get("map.BASE_SPEED") == 50:
            rates["map.BASE_SPEED"] = 40   # (2026-11-28, the user: run speed 40, the Aht Urhgan era, as Phoenix) the old default moves once
        if int(saved.get("defaults_version", 1) or 1) < 5:
            # (2026-12-04) Era+ became the default; what this install never saved keeps the default it had
            for key, value in V4_DEFAULTS.items():
                if key not in saved:
                    rates[key] = value
        if "main.HELM_SKILLS" not in saved and plays_era_classic(saved):
            rates["main.HELM_SKILLS"] = 0   # (2026-12-23, Hurami: on by default) Era Classic is the game as it was: off there
        if "main.PORTER_MOOGLES" not in saved and plays_era_classic(saved):
            rates["main.PORTER_MOOGLES"] = 0   # (2026-12-23) the same for the Porter Moogles: off in Era Classic, as its Ephemeral Moogles are
        if int(saved.get("defaults_version", 1) or 1) < 2:
            # launcher 1.3.1: era exp tables and the conquest simulator are on by default; switch them on once for older settings
            rates["era_exp"], rates["conquest_sim"] = True, True
        rates["claim_shield"] = False  # the claim shield stays off on this solo server (its switch was removed)
        if "crowds" in saved:
            rates["crowds"] = bool(saved["crowds"])
        if "crowds_per_zone" in saved:
            rates["crowds_per_zone"] = clean_crowd_size(saved["crowds_per_zone"])
        for key in ("crowds_chat", "crowds_chat_ai"):
            if key in saved:
                rates[key] = bool(saved[key])
        if saved.get("crowds_chat_amount") in ("quiet", "normal", "busy"):
            rates["crowds_chat_amount"] = saved["crowds_chat_amount"]
        if "crowds_field" in saved:
            rates["crowds_field"] = bool(saved["crowds_field"])
        if "crowds_field_parties" in saved:
            try:
                rates["crowds_field_parties"] = max(0, min(3, int(saved["crowds_field_parties"])))
            except (TypeError, ValueError):
                pass
        if "bots" in saved:
            rates["bots"] = bool(saved["bots"])
        if "squad_chat" in saved:
            rates["squad_chat"] = bool(saved["squad_chat"])
        if saved.get("bots_growth") in ("off", "realistic", "fast"):
            rates["bots_growth"] = saved["bots_growth"]
        # (2026-12-14) squad_aggro and squad_chat_written were saved but never read back: off again at every start
        for key in ("squad_aggro", "squad_chat_written") + tuple(SQUAD_PERK_KEYS):
            if key in saved:
                rates[key] = bool(saved[key])
        rates.update(old_squad_perks(saved))
        if saved.get("buff_range") in BUFF_RANGES:
            rates["buff_range"] = saved["buff_range"]
        for key in ("bots_head_start", "bots_head_start_done"):
            if key in saved:
                rates[key] = bool(saved[key])
        if "squad_call_cooldown" in saved:
            rates["squad_call_cooldown"] = clean_call_cooldown(saved["squad_call_cooldown"])
        if fallen_recall_was_on(saved):
            rates["squad_call_cooldown"] = 0     # (Q8) the comfort they had: no wait once the fight is over
        if "full_bags" in saved:
            rates["full_bags"] = bool(saved["full_bags"])
        if "modern_stacks" in saved:
            rates["modern_stacks"] = bool(saved["modern_stacks"])
        if "spell_scrolls" in saved:
            rates["spell_scrolls"] = bool(saved["spell_scrolls"])
        if "squad_keep_gear" in saved:
            rates["squad_keep_gear"] = bool(saved["squad_keep_gear"])
        # on by default; a saved value only counts when the player chose it (an older rates.json holds the old default False without a choice)
        if saved.get("training_dummies_explicit") is True and "training_dummies" in saved:
            rates["training_dummies"] = bool(saved["training_dummies"])
            rates["training_dummies_explicit"] = True
        elif int(saved.get("defaults_version", 1) or 1) >= 3 and "training_dummies" in saved:
            rates["training_dummies"] = bool(saved["training_dummies"])     # (v3: off by default; a saved value counts)
        elif "training_dummies" in saved:
            rates["training_dummies"] = True    # (an install from before v3 keeps the dummies it had by default)
        if "bots_pass_loot" in saved:
            rates["bots_pass_loot"] = bool(saved["bots_pass_loot"])
        for key in EXTRAS_KEYS:
            if key in saved:
                rates[key] = bool(saved[key])
        if "squad_all_gear" in saved:
            rates["squad_all_gear"] = bool(saved["squad_all_gear"])
        if "short_quest_waits" in saved:
            rates["short_quest_waits"] = bool(saved["short_quest_waits"])
        if "dyna_currency_ah" in saved:
            rates["dyna_currency_ah"] = bool(saved["dyna_currency_ah"])
        if "gear_scaling_sync" in saved:
            rates["gear_scaling_sync"] = bool(saved["gear_scaling_sync"])
        if "defense_skillups_always" in saved:
            rates["defense_skillups_always"] = bool(saved["defense_skillups_always"])
        if "weddings" in saved:
            rates["weddings"] = bool(saved["weddings"])
        if "pankration" in saved:
            rates["pankration"] = bool(saved["pankration"])
        if "wotg_nms" in saved:
            rates["wotg_nms"] = bool(saved["wotg_nms"])
        if "events" in saved:
            rates["events"] = clean_events(saved["events"])
        for k in ("event_harvest", "event_starlight", "event_egg_hunt", "event_horro", "event_doll", "event_new_year"):
            if k in saved:
                rates[k] = bool(saved[k])
        for key, lo, hi in (("bots_roster", 0, BOTS_ROSTER_MAX), ("bots_online", 0, BOTS_ONLINE_MAX)):
            if key in saved:
                try:
                    rates[key] = max(lo, min(hi, int(saved[key])))
                except (TypeError, ValueError):
                    pass
    except (OSError, ValueError):
        pass
    return rates


def save_rates(here, rates):
    data = dict(rates)
    data["main.SQUAD_BODIES"] = 2
    data.pop("main.SQUAD_MATES_RAISABLE", None)
    with open(rates_path(here), "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2)


# --- Rate profiles (2026-11-18): save the Rates tab under a name, load it later, share it as a .txt file -----------
PROFILE_DIR = "rate-profiles"
PROFILE_SKIP = {"bots_head_start", "bots_head_start_done", "defaults_version", "training_dummies_explicit", FALLEN_RECALL_MERGED,   # (this PC's own one-time state)
                "main.SQUAD_BODIES",                                                          # (2026-12-16: how this world's squadmates come is not a rate)
                "main.SQUAD_ALLIANCES",                                                       # (2026-12-17: nor is whether it has alliances)
                "port_window",                                                                # (an add-on on this PC)
                "xitrove", "xitrove_ok", "xitrove_squad_bags"}                    # (XITrove is switched on per PC, never by a shared profile)


def profile_dir(here):
    return os.path.join(here, PROFILE_DIR)


def profile_name_ok(name):
    return bool(re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9 _\-()'.,!]{0,39}", (name or "").strip()))


def list_profiles(here):
    folder = profile_dir(here)
    if not os.path.isdir(folder):
        return []
    return sorted(os.path.splitext(n)[0] for n in os.listdir(folder) if n.lower().endswith(".txt"))


def profile_text(name, rates):
    """The shareable form: a short header plus the settings as JSON (only the known settings)."""
    data = {k: v for k, v in rates.items() if k in RATE_DEFAULTS and k not in PROFILE_SKIP}
    return ("# XI: Forever Offline rate profile: %s\n# Load it in the launcher: RULES > My builds > Import.\n" % name
            + json.dumps({"name": name, "rates": data}, indent=2) + "\n")


def parse_profile(text):
    """(name, rates) from a profile file; only known settings, each checked like a hand-edited rates.json."""
    body = "\n".join(l for l in text.splitlines() if not l.lstrip().startswith("#"))
    data = json.loads(body)
    name, raw = str(data.get("name") or "Imported"), data.get("rates") or {}
    if not isinstance(raw, dict):
        raise ValueError("not a rate profile")
    fields = {f[0]: f for f in RATE_FIELDS}
    rates = {}
    for key, value in raw.items():
        if key not in RATE_DEFAULTS or key in PROFILE_SKIP:
            continue
        default = RATE_DEFAULTS[key]
        if key in fields:
            rates[key] = clean_rate(fields[key], value)
        elif isinstance(default, bool):
            rates[key] = bool(value)
        elif isinstance(default, int):
            try:
                rates[key] = int(value)
            except (TypeError, ValueError):
                pass
        elif isinstance(default, str) and isinstance(value, str):
            rates[key] = value[:20]
    rates.update(old_squad_perks(raw))
    if fallen_recall_was_on(raw):
        rates["squad_call_cooldown"] = 0     # (Q8) a build saved with "Call fallen mates anytime" on
    return name, rates


def save_profile(here, name, rates):
    if not profile_name_ok(name):
        raise ValueError("Use letters, numbers and spaces for the name (up to 40).")
    os.makedirs(profile_dir(here), exist_ok=True)
    path = os.path.join(profile_dir(here), name.strip() + ".txt")
    with open(path, "w", encoding="utf-8") as f:
        f.write(profile_text(name.strip(), rates))
    return path


def load_profile(here, name):
    with open(os.path.join(profile_dir(here), name + ".txt"), encoding="utf-8") as f:
        return parse_profile(f.read())[1]


def import_profile(here, path):
    with open(path, encoding="utf-8") as f:
        name, rates = parse_profile(f.read())
    name = re.sub(r"[^A-Za-z0-9 _\-()'.,!]", "", name)
    name = re.sub(r"^[^A-Za-z0-9]+", "", name).strip()[:40] or "Imported"
    save_profile(here, name, rates)
    return name


def apply_preset(rates, name):
    out = dict(RATE_DEFAULTS)
    out["ah_sim"], out["all_crafts"] = rates.get("ah_sim", True), True
    out["conquest_sim"] = rates.get("conquest_sim", True)
    out["crowds"] = rates.get("crowds", True)
    for key, default in (("crowds_chat", True), ("crowds_chat_amount", "normal"), ("crowds_chat_ai", True),
                         ("crowds_field", True), ("crowds_field_parties", 1),
                         ("bots", True), ("bots_roster", 300), ("bots_online", 180), ("bots_growth", "realistic"), ("buff_range", "retail"),
                         ("squad_aggro", False), ("main.SQUAD_ALLIANCES", 0), ("squad_chat_written", False), ("squad_chat", True), ("bots_head_start", False), ("bots_head_start_done", False),
                         ("squad_call_cooldown", 5), ("full_bags", True), ("modern_stacks", True), ("spell_scrolls", False), ("squad_keep_gear", False), ("training_dummies", False), ("training_dummies_explicit", False), ("bots_pass_loot", True), ("squad_all_gear", False),
                         ("xitrove", False),      # (a preset never switches XITrove on or off: it keeps what this PC has)
                         ("xitrove_squad_bags", False),
                         ("port_window", False),  # (nor does it touch Port: also what this PC has)
                         ("short_quest_waits", True), ("gear_scaling_sync", False), ("defense_skillups_always", False), ("dyna_currency_ah", False), ("weddings", True), ("pankration", True), ("wotg_nms", False), ("events", "date"), ("event_harvest", True), ("event_starlight", True), ("event_egg_hunt", True), ("event_horro", True), ("event_doll", True), ("event_new_year", True)):
        out[key] = rates.get(key, default)
    out["crowds_per_zone"] = rates.get("crowds_per_zone", 15)
    if out["buff_range"] not in BUFF_RANGES:
        out["buff_range"] = "retail"
    for key in SQUAD_PERK_KEYS:
        out[key] = bool(rates.get(key, True))
    for key in EXTRAS_KEYS:
        out[key] = rates.get(key, True)
    out["main.MAX_LEVEL"] = rates.get("main.MAX_LEVEL", 75)
    out.update(RATE_PRESETS.get(name, {}))
    out["main.SQUAD_BODIES"] = 2
    return out


LOGIN_EXPANSION_KEYS = {
    "main.ENABLE_COP":     ["CHAINS_OF_PROMATHIA"],
    "main.ENABLE_TOAU":    ["TREASURES_OF_AHT_URGHAN", "TREASURES_OF_AHT_URHGAN"],   # the server's own file spells it "URGHAN"
    "main.ENABLE_WOTG":    ["WINGS_OF_THE_GODDESS"],
    "main.ENABLE_ACP":     ["A_CRYSTALLINE_PROPHECY"],
    "main.ENABLE_AMK":     ["A_MOOGLE_KUPOD_ETAT"],
    "main.ENABLE_ASA":     ["A_SHANTOTTO_ASCENSION"],
    "main.ENABLE_ABYSSEA": ["VISIONS_OF_ABYSSEA", "SCARS_OF_ABYSSEA", "HEROES_OF_ABYSSEA"],
    "main.ENABLE_SOA":     ["SEEKERS_OF_ADOULIN"],
}

LOGIN_OPTIONAL_KEYS = {"TREASURES_OF_AHT_URGHAN", "TREASURES_OF_AHT_URHGAN"}   # two spellings: whichever the file has is used, no complaint about the other

MAP_OPTIONAL_KEYS = {"TRUST_AOE_RANGE"}   # only in newer servers' settings/default/map.lua: skipped without a message when missing
MAIN_OPTIONAL_KEYS = {"SQUAD_BODIES"}   # older servers may not have this key
MAIN_OPTIONAL_KEYS |= {"ENABLE_WOTG_NMS"}   # (2026-12-20) only in servers with the WotG-era NMs switch

RATES_MARKER = "-- Generated by the XI: Forever Offline launcher (Rates tab) from settings/default/"
OLD_RATES_MARKER = ("-- Generated by the FFXI Solo launcher (Rates tab) from settings/default/",
                    "-- Generated by the Phoenix Solo launcher (Rates tab) from settings/default/")   # files written by earlier versions


def _format_number(value, kind):
    if kind == "bool":
        return "true" if value else "false"
    if kind == "str":
        return "'" + re.sub(r"[^A-Za-z0-9_ .-]", "", str(value)) + "'"
    return str(int(value)) if kind == "int" else ("%.3f" % value).rstrip("0").rstrip(".") if value != int(value) else "%d.0" % int(value)


CLAIM_SHIELD_ENTRY = "custom/lua/claim_shield.lua"
WEDDING_ENTRY = "wedding"            # modules/wedding: the 2009 wedding NPCs and the Matrimony ring recipes
WEDDING_COMMENT = "# Weddings (2009 wedding service, out of era on purpose; ported from KiplingFFXI). Dev launcher: Era > Out-of-era content"
PANKRATION_ENTRY = "pankration"      # modules/pankration: the Pit door in Whitegate, Zandjarl's jettons (Sept 2007, in era)
PANKRATION_COMMENT = "# Pankration (Sept 2007, in era): The Colosseum's Pit (modules/pankration/README.md). Launcher: Rules > Expansions"


def set_module(server_dir, entry, enabled):
    """Switches one module on or off in modules/init.txt by commenting out its own line (or restoring it). Only a line that is exactly the
    module's entry is touched, never the comments that merely mention it. Returns a message when something changed or looks wrong, else None."""
    path = os.path.join(server_dir, "modules", "init.txt")
    try:
        with open(path, "r", encoding="utf-8-sig", newline="") as f:
            text = f.read()
    except OSError:
        return f"modules/init.txt could not be read - {entry} left as it is"
    pattern = re.compile(r"(?m)^([ \t]*)(#[ \t]*)?(" + re.escape(entry) + r")[ \t]*(\r?)$")
    found = pattern.search(text)
    if not found:
        return f"{entry} was not found in modules/init.txt - nothing changed"
    is_off = found.group(2) is not None
    if is_off == (not enabled):
        return None                                                         # already the way it should be
    replacement = (lambda m: m.group(1) + m.group(3) + m.group(4)) if enabled else (lambda m: m.group(1) + "# " + m.group(3) + m.group(4))
    new_text = pattern.sub(replacement, text, count=1)
    with open(path, "w", encoding="utf-8", newline="") as f:
        f.write(new_text)
    return f"{entry}: switched {'on' if enabled else 'off'}"


def ensure_listed_module(server_dir, entry, comment, enabled):
    """A module folder on or off (modules/init.txt). An init.txt without the line (an older server, or one whose init.txt
    git leaves alone) gets it, above the "Loaded LAST" block, when the module is on. Returns a message when something
    changed, else None."""
    if not os.path.isdir(os.path.join(server_dir, "modules", entry)):
        return None                                                     # a server without the module: nothing to switch
    note = set_module(server_dir, entry, enabled)
    if not (note and "was not found" in note):
        return note
    if not enabled:
        return None
    path = os.path.join(server_dir, "modules", "init.txt")
    with open(path, "r", encoding="utf-8-sig", newline="") as f:
        text = f.read()
    newline = "\r\n" if "\r\n" in text else "\n"
    lines = text.splitlines()
    at = next((i for i, l in enumerate(lines) if l.strip().startswith("# Loaded LAST")), len(lines))
    lines[at:at] = [comment, entry, ""]
    with open(path, "w", encoding="utf-8", newline="") as f:
        f.write(newline.join(lines) + newline)
    return f"{entry}: added to modules/init.txt"


def ensure_weddings(server_dir, enabled):
    """Weddings on or off (modules/init.txt), added when missing and on."""
    return ensure_listed_module(server_dir, WEDDING_ENTRY, WEDDING_COMMENT, enabled)


WOTG_NMS_ENTRY = "custom/data/wotg_nms"   # (2026-12-20) data patch: the WotG-era NMs of older areas lose their content: wotg gate
WOTG_NMS_COMMENT = ("# WotG-era notorious monsters in older areas (Nov 2009), with their recipes (main.ENABLE_WOTG_NMS). "
                    "Launcher: Rules > Expansions")


def wotg_nms_missing_templates(server_dir):
    """The templates the WotG-era NM patch names that the server's own data no longer has, as "zone/Name". Merged onto
    a zone without its template, the patch would make a half template and stop the map server at start, so the
    switch stays off while this list is not empty (a server update that renamed one, before the list is regenerated)."""
    import re
    patch_dir = os.path.join(server_dir, "modules", *WOTG_NMS_ENTRY.split("/"), "zones")
    missing = []
    for zone in sorted(os.listdir(patch_dir)) if os.path.isdir(patch_dir) else ():
        patch = os.path.join(patch_dir, zone, "mobs.yaml")
        if not os.path.isfile(patch):
            continue
        with open(patch, encoding="utf-8-sig", errors="replace") as f:
            names = re.findall(r"(?m)^  ([^\s#][^:]*):\s*(?:#.*)?$", f.read())
        try:
            with open(os.path.join(server_dir, "data", "zones", zone, "mobs.yaml"), encoding="utf-8-sig", errors="replace") as f:
                have = set(re.findall(r"(?m)^  ([^\s#][^:]*):\s*(?:#.*)?$", f.read()))
        except OSError:
            have = set()
        missing += [f"{zone}/{name}" for name in names if name not in have]
    return missing


def ensure_wotg_nms(server_dir, enabled):
    """The WotG-era NMs in older areas on or off (modules/init.txt line custom/data/wotg_nms; servers ship it commented
    out). Off by default: an off switch never adds the line. Kept off, with a message, while the patch names a template
    the server data lacks. Returns a message when something changed or was refused, else None."""
    if enabled:
        missing = wotg_nms_missing_templates(server_dir)
        if missing:
            note = ensure_listed_module(server_dir, WOTG_NMS_ENTRY, WOTG_NMS_COMMENT, False)
            return ("WotG-era NMs: left off, the server data no longer has " + ", ".join(missing[:5]) +
                    (" and %d more" % (len(missing) - 5) if len(missing) > 5 else "") + (f" ({note})" if note else ""))
    return ensure_listed_module(server_dir, WOTG_NMS_ENTRY, WOTG_NMS_COMMENT, enabled)


def ensure_pankration(server_dir, enabled):
    """Pankration on or off (modules/init.txt). On by default: only a player who turns it off loses the line (commented
    out), and an init.txt without it gets it."""
    return ensure_listed_module(server_dir, PANKRATION_ENTRY, PANKRATION_COMMENT, enabled)


FAST_TRAVEL_DIR_ENTRY = "custom/late"
FAST_TRAVEL_OLD_ENTRY = "custom/lua/fast_travel.lua"


def ensure_fast_travel(server_dir, kit_dir=None):
    """Fast travel on the Home Point crystals is always on. It must load AFTER Phoenix's era folder (whose "set your home point only"
    menu would otherwise replace it), so it lives in modules/custom/late, listed as the last folder entry of modules/init.txt.
    Run before every start: puts the file and the line back if an update or anything else moved them. Returns a list of messages."""
    messages = []
    kit_dir = kit_dir or KIT_DIR
    modules = os.path.join(server_dir, "modules")
    late = os.path.join(modules, "custom", "late", "fast_travel.lua")
    old = os.path.join(modules, "custom", "lua", "fast_travel.lua")
    kit = os.path.join(kit_dir, "travel", "fast_travel.lua")
    if not os.path.isfile(late):
        os.makedirs(os.path.dirname(late), exist_ok=True)
        if os.path.isfile(old):
            shutil.move(old, late)
            messages.append("fast travel: moved to modules/custom/late")
        elif os.path.isfile(kit):
            shutil.copy2(kit, late)
            messages.append("fast travel: restored from the kit")
        else:
            messages.append("fast travel: fast_travel.lua not found anywhere - teleporting from crystals is off")
            return messages
    path = os.path.join(modules, "init.txt")
    with open(path, "r", encoding="utf-8-sig", newline="") as f:
        text = f.read()
    newline = "\r\n" if "\r\n" in text else "\n"
    lines = text.splitlines()
    changed = False
    out = []
    for line in lines:
        bare = line.strip()
        if bare == FAST_TRAVEL_OLD_ENTRY:                       # the old place: would load it a second time, before the era folder
            out.append("# " + bare + "   (fast travel now loads from custom/late, at the end)")
            changed = True
        elif bare == FAST_TRAVEL_DIR_ENTRY or bare.startswith("# Loaded LAST: overrides here win"):
            changed = True                                       # taken out here, put back at the very end below
        else:
            out.append(line)
    active = [l.strip() for l in lines if l.strip() and not l.strip().startswith("#")]
    if active and active[-1] == FAST_TRAVEL_DIR_ENTRY and FAST_TRAVEL_OLD_ENTRY not in active:
        return messages                                          # already right: leave the file alone
    while out and out[-1].strip() == "":
        out.pop()
    out += ["", "# Loaded LAST: overrides here win over the era/phoenix folders above (fast travel, always on)", FAST_TRAVEL_DIR_ENTRY]
    with open(path, "w", encoding="utf-8", newline="") as f:
        f.write(newline.join(out) + newline)
    messages.append("fast travel: modules/init.txt put right (custom/late is the last entry)")
    return messages


def apply_rates(server_dir, rates):
    """Writes settings/main.lua and settings/map.lua: a copy of the defaults with the chosen values filled in.
    A fresh copy is made every launch, so server updates to the defaults are never missed. Returns a list of messages."""
    messages = []
    settings_dir = os.path.join(server_dir, "settings")
    # Both PLAY and headless worlds pass through here, including sessions with custom profiles.
    wanted = {"main.lua": [("SQUAD_BODIES", 2, "int")], "map.lua": [], "login.lua": []}
    for field in RATE_FIELDS:
        wanted[field[1]].append((field[2], rates.get(field[0], field[4]), field[7]))
    # The character screen's expansion icons come from the login server's own settings. They follow the same switches.
    for switch, login_keys in LOGIN_EXPANSION_KEYS.items():
        for login_key in login_keys:
            wanted["login.lua"].append((login_key, bool(rates.get(switch, 1)), "bool"))
    wanted["login.lua"].append(("RISE_OF_ZILART", True, "bool"))          # always part of the base setup
    wanted["login.lua"].append(("MOG_WARDROBE_3", True, "bool"))          # the character screen offers Mog Wardrobe 3 and 4
    wanted["login.lua"].append(("MOG_WARDROBE_4", True, "bool"))
    # Phoenix's defaults only let the newest retail client in (FFXI-3331 "The game's data has been updated"); this is an
    # offline server, so any client version may log in
    wanted["login.lua"].append(("VER_LOCK", 0, "int"))
    # co-op: while friends can reach this server, nobody makes accounts on it from the game's log in screen
    # (a visitor gets its account from the launcher's CO-OP page)
    if rates.get("coop_hosting"):
        wanted["login.lua"].append(("ACCOUNT_CREATION", False, "bool"))
    # crafting: 600 = the 75-era point where the shared pool starts; 3200 lets all eight crafts reach the top
    wanted["map.lua"].append(("CRAFT_COMMON_CAP", 600, "int"))
    wanted["map.lua"].append(("CRAFT_SPECIALIZATION_POINTS", 3200 if rates.get("all_crafts", True) else 400, "int"))
    # auction house: no limit on your own listings (the ah_pagination module shows them 6 per page)
    wanted["map.lua"].append(("AH_LIST_LIMIT", 0, "int"))
    # (2026-11-21, Bob Roberts) the core caps a player's speed at map.SPEED_LIMIT (80), so a "Run speed" above 50 was cut
    # back as soon as Flee or movement gear added to it, and above 80 it did nothing at all. The limit keeps the retail
    # ratio (80 for 50: room for Flee and gear) and never drops below the mount speed or 80.
    try:
        _base = int(float(rates.get("map.BASE_SPEED", 50)))
        _mount = int(float(rates.get("map.MOUNT_SPEED", 80)))
    except (TypeError, ValueError):
        _base, _mount = 50, 80
    wanted["map.lua"].append(("SPEED_LIMIT", max(80, _mount, min(255, round(_base * 1.6))), "int"))
    # (2026-11-23, Ricc: faster running looked like sliding) the game plays the running animation at speed / animation
    # base, and the server makes the base BASE_SPEED / ANIMATION_SPEED_DIVISOR. Keeping the base at the retail 50 makes
    # the legs move faster along with a higher Run speed, the way Flee or movement gear do.
    wanted["map.lua"].append(("ANIMATION_SPEED_DIVISOR", round(max(40, _base) / 50.0, 3), "float"))
    # (2026-11-20, Trinity: "Is fishing disabled?") the server default switches all fishing off (a guard against fishing
    # bots on public servers, "enable at your own risk"); there is no such risk on your own world
    # (2026-11-22, Ricc: skill-ups at 20x still slow) a high skill-up rate also raises how much each skill-up gives:
    # SKILLUP_AMOUNT_MULTIPLIER = rate / 5, which the server uses from 2 up: 10x = three times as much, 20x = five times
    try:
        _skill = float(rates.get("map.SKILLUP_CHANCE_MULTIPLIER", 1.0))
    except (TypeError, ValueError):
        _skill = 1.0
    wanted["map.lua"].append(("SKILLUP_AMOUNT_MULTIPLIER", max(1, int(_skill // 5)), "int"))
    wanted["map.lua"].append(("FISHING_ENABLE", True, "bool"))
    # (2026-12-07, UnNamedKiller) RULES > Comforts "Gear scaling under level sync": off = gear above your synced or capped level comes off (as Phoenix)
    wanted["map.lua"].append(("DISABLE_GEAR_SCALING", not rates.get("gear_scaling_sync", False), "bool"))
    # (2026-12-14, Darkroot) RULES > Skills and crafting "Defensive skill-ups on every hit": off = the era (the server's
    # "old style": parry, shield and guard skill up only when you parry, block or guard)
    wanted["map.lua"].append(("DEFENSIVE_OLD_SKILLUP_STYLE", not rates.get("defense_skillups_always", False), "bool"))
    # (2026-11-22, Poptart) "TP gain: you, your squad and pets" is one rule: squad mates (the server's trusts), pets and
    # an adventuring fellow follow your own multiplier
    try:
        _tp = float(rates.get("map.PLAYER_TP_MULTIPLIER", 1.0))
    except (TypeError, ValueError):
        _tp = 1.0
    for _key in ("TRUST_TP_MULTIPLIER", "PET_TP_MULTIPLIER", "FELLOW_TP_MULTIPLIER"):
        wanted["map.lua"].append((_key, _tp, "float"))
    # (2026-11-20, the user: "there is no reason for a limit here") no daily limits on your own world: fishing (200
    # catches a day and the fatigue meter; needs the server from this release on, older ones skip the key) and
    # chocobo digging (100 finds a day)
    wanted["map.lua"].append(("FISHING_DAILY_LIMITS", False, "bool"))
    wanted["main.lua"].append(("DIG_FATIGUE", 0, "int"))
    # (2026-11-23) party buffs on trusts, squad mates and pets: 'retail' = inside the effect's radius, 'extended' = any
    # distance. Servers from the release that added the key have it; older ones don't, and it is skipped without a message.
    _buff = rates.get("buff_range")
    wanted["map.lua"].append(("TRUST_AOE_RANGE", _buff if _buff in BUFF_RANGES else "retail", "str"))
    # (2026-11-20, Yumainai: the rank 2-3 dragon was not capped) the server default lifts the level cap of every mission
    # fight to the max level; on, they keep their era caps (era/lua/battlefields/mission_level_caps.lua: rank 2-3 at 25,
    # rank 5-1 at 50, Promathia 30 / 40 / 50 / 60 / 75), like every other capped battlefield
    wanted["map.lua"].append(("LV_CAP_MISSION_BCNM", True, "bool"))
    # Keep crash dumps on: settings/main.lua is rebuilt from the defaults every launch, so a hand edit
    # there is lost. With dumps on, a crash writes a minidump and a tombstone that names the function.
    # (2026-11-20, Yumainai: "Explorer Moogles" standing in the middle of Northern San d'Oria, Bastok Mines and Mhaura that
    # do nothing) they are Wings of the Goddess content, so the server parks them at 0,0,0 and hides them; but the zone
    # scripts un-hide them whenever this level is not 0 (xi.server.setExplorerMoogles). 0 = no Explorer Moogles.
    wanted["main.lua"].append(("EXPLORER_MOOGLE_LV", 0, "int"))
    # (2026-11-27, shamwow_guy: trapped in the Mog Garden) the Mog Garden is Seekers of Adoulin content. Without that
    # expansion its Moogle vanishes and nothing in it works, but the Mog House's exit menu still offers it. With this
    # off, the server takes "Mog Garden" as the way out to the area you came in from.
    wanted["main.lua"].append(("ENABLE_MOG_GARDEN", 1 if int(rates.get("main.ENABLE_SOA", 0) or 0) else 0, "int"))
    # (2026-12-20) RULES > Notorious monsters "WotG-era NMs in older areas": their recipes are tagged WOTG_NMS
    # (modules/custom/sql/wotg_nms_recipes.sql), so they open with the switch, and with Wings of the Goddess itself, as
    # they did under WOTG. The monsters are the custom/data/wotg_nms line of modules/init.txt (ensure_wotg_nms, below).
    # While the monsters are refused (the server data lost one of their templates), their recipes stay closed too.
    try:
        _wotg_nms = bool(rates.get("wotg_nms", False)) and not wotg_nms_missing_templates(server_dir)
    except OSError:
        _wotg_nms = False
    wanted["main.lua"].append(("ENABLE_WOTG_NMS", 1 if _wotg_nms or int(rates.get("main.ENABLE_WOTG", 0) or 0) else 0, "int"))
    wanted["main.lua"].append(("GENERATE_CORE_DUMP", True, "bool"))
    # The watchdog kills the map server when one tick takes 2 s. On slower PCs a log in (the bots logging in with you and
    # catching up on their history) can take longer; that's fine offline, so allow 15 s before it counts as a hang.
    wanted["main.lua"].append(("INACTIVITY_WATCHDOG_PERIOD", 15000, "int"))
    # Full bags (default): new characters start at 80 and crystalboy_quests.lua opens every other bag at 80 on log in.
    # Off = the usual Phoenix bags: 30 slots, the Gobbiebag quests add space (and still give the Crystal Boy items)
    wanted["main.lua"].append(("START_INVENTORY", 80 if rates.get("full_bags", True) else 30, "int"))
    # XITrove: on only when the switch is on AND this launch's safety check passed ("xitrove_ok", set by the launcher
    # right before this call from launcher_trove.start_gate; missing = not checked = off). Both keys are written by the
    # launcher every time, so a hand edit of XITROVE_ENABLED never survives a launch. Servers from before XITrove do
    # not have the keys: nothing is written and nothing is reported for them.
    try:
        with open(os.path.join(settings_dir, "default", "main.lua"), "r", encoding="utf-8-sig") as f:
            _main_text = f.read()
        _has_xitrove = re.search(r"(?m)^\s*XITROVE_ENABLED\s*=", _main_text) is not None
        _has_squad_bags = re.search(r"(?m)^\s*XITROVE_SQUAD_BAGS\s*=", _main_text) is not None
    except OSError:
        _has_xitrove = _has_squad_bags = False
    if _has_xitrove:
        _trove_on = bool(rates.get("xitrove")) and rates.get("xitrove_ok") is True
        wanted["main.lua"].append(("XITROVE_ENABLED", _trove_on, "bool"))
        wanted["main.lua"].append(("XITROVE_CAPACITY", XITROVE_CAPACITY, "int"))
        if _has_squad_bags:   # (level 3 only with the trove on: D1)
            wanted["main.lua"].append(("XITROVE_SQUAD_BAGS", _trove_on and bool(rates.get("xitrove_squad_bags")), "bool"))

    for filename, entries in wanted.items():
        default_path = os.path.join(settings_dir, "default", filename)
        if not os.path.exists(default_path):
            messages.append(f"{filename}: default settings file not found - skipped")
            continue
        with open(default_path, "r", encoding="utf-8-sig") as f:
            text = f.read()
        for key, value, kind in entries:
            pattern = re.compile(r"(?m)^(\s*" + re.escape(key) + r"\s*=\s*)(-?\d[\d.]*|true|false|'[^'\n]*'|\"[^\"\n]*\")")
            text, count = pattern.subn(lambda m: m.group(1) + _format_number(value, kind), text, count=1)
            if count == 0 and not (filename == "login.lua" and key in LOGIN_OPTIONAL_KEYS) and not (filename == "map.lua" and key in MAP_OPTIONAL_KEYS) \
                    and not (filename == "main.lua" and key in MAIN_OPTIONAL_KEYS):
                messages.append(f"{filename}: setting {key} not found - left at the default")
        target = os.path.join(settings_dir, filename)
        base = os.path.join(settings_dir, ".launcher-base", filename)
        base_text = f"{RATES_MARKER}{filename}\n" + text          # what the launcher alone writes (before your own edits)
        if os.path.exists(target):
            with open(target, "r", encoding="utf-8-sig", errors="replace") as f:
                old = f.read()
            if not old.startswith((RATES_MARKER,) + OLD_RATES_MARKER):
                shutil.copy2(target, target + ".before-launcher")  # keep a hand-made override safe, once
            elif os.path.exists(base):
                # your own edits in this file (SERVER_NAME and the like) are carried over: whatever differs from what the
                # launcher wrote last time, except the values the Rates tab itself sets
                with open(base, "r", encoding="utf-8-sig", errors="replace") as f:
                    text, kept = carry_hand_edits(text, f.read(), old, {key for key, _v, _k in entries})
                if kept:
                    messages.append(f"{filename}: kept your own changes ({', '.join(kept)})")
        out_text = f"{RATES_MARKER}{filename}\n" + text
        with open(target, "w", encoding="utf-8", newline="\n") as f:
            f.write(out_text)
        try:
            os.makedirs(os.path.dirname(base), exist_ok=True)
            with open(base, "w", encoding="utf-8", newline="\n") as f:
                f.write(base_text)
        except OSError:
            pass

    # The era experience module (modules/custom/lua/era_exp.lua) reads its on/off switch from this small file
    try:
        module_dir = os.path.join(server_dir, "modules", "custom", "lua")
        os.makedirs(module_dir, exist_ok=True)
        with open(os.path.join(module_dir, "era_exp_config.lua"), "w", encoding="utf-8", newline="\n") as f:
            f.write("-- Written by the XI: Forever Offline launcher (Rates tab). Do not edit: it is rewritten every launch.\n")
            f.write("return { enabled = " + ("true" if rates.get("era_exp", False) else "false") + " }\n")
    except OSError as problem:
        messages.append(f"era_exp_config.lua: could not be written ({problem})")
    # Ambient crowds (modules/custom/lua/crowds.lua) read their switch and size from this small file
    try:
        module_dir = os.path.join(server_dir, "modules", "custom", "lua")
        os.makedirs(module_dir, exist_ok=True)
        with open(os.path.join(module_dir, "crowds_config.lua"), "w", encoding="utf-8", newline="\n") as f:
            f.write("-- Written by the XI: Forever Offline launcher (Rates tab). Do not edit: it is rewritten every launch.\n")
            f.write("return { enabled = %s, per_zone = %d }\n" % ("true" if rates.get("crowds", True) else "false",
                                                             clean_crowd_size(rates.get("crowds_per_zone", 15))))
    except OSError as problem:
        messages.append(f"crowds_config.lua: could not be written ({problem})")
    try:
        write_crowds_config(server_dir, rates)   # the full file, with the chat settings
    except OSError as problem:
        messages.append(f"crowds_config.lua (chat): could not be written ({problem})")
    # Fast travel from the Home Point crystals: always on, whatever an update did to init.txt
    try:
        messages.extend(ensure_fast_travel(server_dir))
    except OSError as problem:
        messages.append(f"fast travel: could not be checked ({problem})")
    # NM claim shield: only useful with other players competing for NMs, so it stays off on this solo server. (2026-12-10) It is
    # switched off inside modules/custom/lua/claim_shield.lua (Module:new('claim_shield', false)); its init.txt line is kept as
    # Phoenix has it, uncommented, so Phoenix updates and team updates merge cleanly (commenting it out made them clash).
    try:
        note = set_module(server_dir, CLAIM_SHIELD_ENTRY, True)
        if note:
            messages.append(note)
    except OSError as problem:
        messages.append(f"claim shield: modules/init.txt could not be changed ({problem})")
    # Weddings (2009, out of era on purpose): on for everyone; only the dev launcher shows the switch
    try:
        note = ensure_weddings(server_dir, bool(rates.get("weddings", True)))
        if note:
            messages.append(note)
    except OSError as problem:
        messages.append(f"weddings: modules/init.txt could not be changed ({problem})")
    # (2026-12-20) WotG-era NMs in older areas: off unless the player turns them on (RULES > Notorious monsters)
    try:
        note = ensure_wotg_nms(server_dir, bool(rates.get("wotg_nms", False)))
        if note:
            messages.append(note)
    except OSError as problem:
        messages.append(f"WotG-era NMs: modules/init.txt could not be changed ({problem})")
    # Pankration (Sept 2007, in era): on unless the player turns it off (RULES > Notorious monsters)
    try:
        note = ensure_pankration(server_dir, bool(rates.get("pankration", True)))
        if note:
            messages.append(note)
    except OSError as problem:
        messages.append(f"pankration: modules/init.txt could not be changed ({problem})")
    return messages


# ---------- graphics (the [ffxi.registry] section of the Ashita boot file) ----------
# id: (registry key, default, min, max)   keys and meanings from the community registry guides
GRAPHICS_KEYS = {
    "screen_w":    ("0001", 1920, 640, 7680),
    "screen_h":    ("0002", 1080, 480, 4320),
    "bg_w":        ("0003", 4096, 512, 8192),
    "bg_h":        ("0004", 4096, 512, 8192),
    "mip":         ("0000", 6,    0,   6),
    "bump":        ("0017", 0,    0,   1),
    "textures":    ("0018", 2,    0,   2),     # 0 = most compressed, 1 = low compression, 2 = uncompressed
    "window_mode": ("0034", 1,    0,   3),     # 0 = fullscreen, 1 = window, 3 = borderless window
    "bg_sound":    ("0035", 1,    0,   1),     # keep playing sound when the window is not in front
    "fonts":       ("0036", 2,    0,   2),     # 0 = compressed, 1 = uncompressed, 2 = high quality
    "menu_w":      ("0037", 1920, 320, 7680),
    "menu_h":      ("0038", 1080, 240, 4320),
    "stab":        ("0040", 0,    0,   1),     # graphics stabilization
}
GRAPHICS_DEFAULTS = {k: v[1] for k, v in GRAPHICS_KEYS.items()}
WINDOW_MODES = {0: "Fullscreen", 1: "Windowed", 3: "Borderless window"}
TEXTURE_LEVELS = {0: "Compressed (smallest)", 1: "Low compression", 2: "Uncompressed (best)"}
FONT_LEVELS = {0: "Compressed", 1: "Uncompressed", 2: "High quality"}
GRAPHICS_PRESETS = {
    "Low (weak PC)":          {"bg_w": 1024, "bg_h": 1024, "textures": 0, "fonts": 0, "mip": 0, "bump": 0},
    "Balanced":               {"bg_w": 2048, "bg_h": 2048, "textures": 2, "fonts": 2, "mip": 6, "bump": 0},
    "Sharp (Ashita default)": {"bg_w": 4096, "bg_h": 4096, "textures": 2, "fonts": 2, "mip": 6, "bump": 0},
}
REGISTRY_SECTION = "ffxi.registry"


def clean_graphics(values):
    out = {}
    for gid, (_key, default, lo, hi) in GRAPHICS_KEYS.items():
        try:
            number = int(round(float(str(values.get(gid, default)).strip())))
        except ValueError:
            number = default
        out[gid] = max(lo, min(hi, number))
    if out["window_mode"] not in WINDOW_MODES:
        out["window_mode"] = GRAPHICS_DEFAULTS["window_mode"]
    return out


def graphics_choices(values):
    """Two empty Screen boxes mean automatic in Borderless. Keep that choice across launches."""
    out = clean_graphics(values)
    if out["window_mode"] == 3 and all(not str(values.get(k, None)).strip() for k in ("screen_w", "screen_h")):
        out["screen_w"] = out["screen_h"] = ""
        if all(not str(values.get(k, None)).strip() for k in ("menu_w", "menu_h")):
            out["menu_w"] = out["menu_h"] = ""
    return out


def borderless_size(fallback):
    """Ask again at PLAY. A Linux launcher left open across docking can have an old Tk screen size."""
    if IS_LINUX:
        try:
            info = subprocess.run(["/usr/bin/xrandr", "--current"], timeout=0.75, capture_output=True,
                                  text=True, errors="replace", check=True).stdout
            # Borderless windows start at (0, 0). Avoid the combined width of an extended desktop.
            output = re.search(r"^\S+ connected (?:primary )?(\d+)x(\d+)\+0\+0(?:\s|$)", info, re.MULTILINE)
            if output:
                return int(output[1]), int(output[2])
        except (OSError, subprocess.SubprocessError):
            pass
    return fallback


def display_graphics(choices, size):
    """Resolve the size for the boot file only. Explicit menu dimensions stay independent."""
    values = dict(choices)
    if values["screen_w"] == "":
        width, height = size
        if width >= 640 and height >= 480:
            values["screen_w"], values["screen_h"] = width, height
            if values["menu_w"] == "":
                values["menu_w"], values["menu_h"] = width, height
    return clean_graphics(values)


def _section_bounds(lines):
    start = end = None
    for i, line in enumerate(lines):
        m = re.match(r"^\s*\[(.+?)\]", line)
        if m:
            if start is not None:
                end = i
                break
            if m.group(1).strip().lower() == REGISTRY_SECTION:
                start = i
    if start is not None and end is None:
        end = len(lines)
    return start, end


def read_boot_graphics(ini_path):
    """What the boot file currently says (values it does not mention, or marks -1, fall back to the defaults)."""
    values = dict(GRAPHICS_DEFAULTS)
    try:
        with open(ini_path, "r", encoding="utf-8-sig") as f:
            lines = f.read().splitlines()
    except OSError:
        return values
    start, end = _section_bounds(lines)
    if start is None:
        return values
    found = {}
    for line in lines[start + 1:end]:
        m = re.match(r"^\s*(\d{4})\s*=\s*(-?\d+)", line)
        if m:
            found[m.group(1)] = int(m.group(2))
    for gid, (key, _d, _lo, _hi) in GRAPHICS_KEYS.items():
        if key in found and found[key] >= 0:
            values[gid] = found[key]
    return clean_graphics(values)


def game_dir_value(game_dir):
    """Registry 0042 (the game's install folder, where PrintScreen saves screenshots) as the game sees it: on Linux the
    Proton Z: path. None when the folder is not known or missing."""
    if not game_dir or not os.path.isdir(game_dir):
        return None
    if os.name == "nt":
        return os.path.abspath(game_dir)
    import launcher_linux
    return launcher_linux.windows_path(game_dir)


def apply_graphics(ini_path, values, game_dir=None):
    """Writes the chosen display values into [ffxi.registry]; every other line in the file stays exactly as it was.
    With game_dir, key 0042 is pointed at the real game folder too (Ashita's example file says C:\\Program Files (x86),
    and the game crashed on PrintScreen when that folder did not exist).
    The original file is saved once as <file>.before-graphics."""
    values = clean_graphics(values)
    shot_dir = game_dir_value(game_dir)
    with open(ini_path, "r", encoding="utf-8-sig", newline="") as f:   # newline="" keeps the file's own line endings
        text = f.read()
    newline = "\r\n" if "\r\n" in text else "\n"
    lines = text.splitlines()
    start, end = _section_bounds(lines)
    if start is None:
        raise RuntimeError("The boot file has no [ffxi.registry] section.")
    backup = ini_path + ".before-graphics"
    if not os.path.exists(backup):
        shutil.copy2(ini_path, backup)
    pending = {key: values[gid] for gid, (key, _d, _lo, _hi) in GRAPHICS_KEYS.items()}
    for i in range(start + 1, end):
        m = re.match(r"^(\s*)(\d{4})(\s*=\s*)(-?\d+)(.*)$", lines[i])
        if m and m.group(2) in pending:
            lines[i] = f"{m.group(1)}{m.group(2)}{m.group(3)}{pending.pop(m.group(2))}{m.group(5)}"
        elif shot_dir and re.match(r"^\s*0042\s*=", lines[i]):
            lines[i] = f"0042 = {shot_dir}"
            shot_dir = None
    if shot_dir:
        pending["0042"] = shot_dir
    insert_at = end
    while insert_at > start + 1 and not lines[insert_at - 1].strip():
        insert_at -= 1   # keep blank lines before the next section where they were
    for key in sorted(pending):
        lines.insert(insert_at, f"{key} = {pending[key]}")
        insert_at += 1
    lines = _borderless_startpos(lines, values["window_mode"] == 3)
    with open(ini_path, "w", encoding="utf-8", newline="") as f:
        f.write(newline.join(lines) + newline)


def apply_shot_dir(ini_path, game_dir):
    """Only key 0042 (the game folder, where PrintScreen saves) in a boot file's [ffxi.registry]; nothing else changes.
    For the boot files that do not get the Graphics page's values: the GM game and the second character (Abbot,
    2026-11-19: PrintScreen still froze the game on his GM account). True when the file was changed."""
    shot_dir = game_dir_value(game_dir)
    if not shot_dir or not ini_path or not os.path.exists(ini_path):
        return False
    with open(ini_path, "r", encoding="utf-8-sig", newline="") as f:
        text = f.read()
    newline = "\r\n" if "\r\n" in text else "\n"
    lines = text.splitlines()
    start, end = _section_bounds(lines)
    if start is None:
        return False
    want = f"0042 = {shot_dir}"
    for i in range(start + 1, end):
        if re.match(r"^\s*0042\s*=", lines[i]):
            if lines[i].strip() == want:
                return False
            lines[i] = want
            break
    else:
        insert_at = end
        while insert_at > start + 1 and not lines[insert_at - 1].strip():
            insert_at -= 1
        lines.insert(insert_at, want)
    with open(ini_path, "w", encoding="utf-8", newline="") as f:
        f.write(newline.join(lines) + newline)
    return True


def _borderless_startpos(lines, borderless):
    """A borderless window starts at the screen's top-left corner (x = 0, y = 0 in [ashita.window.startpos]); otherwise
    Ashita's default (-1: centred). Only the launcher's own values (-1 or 0) are changed, never a position someone set."""
    want = "0" if borderless else "-1"
    inside = False
    for i, line in enumerate(lines):
        head = line.strip().lower()
        if head.startswith("["):
            inside = head == "[ashita.window.startpos]"
            continue
        m = re.match(r"^(\s*)([xy])(\s*=\s*)(-?\d+)(.*)$", line) if inside else None
        if m and m.group(4) in ("-1", "0"):
            lines[i] = f"{m.group(1)}{m.group(2)}{m.group(3)}{want}{m.group(5)}"
    return lines


def restore_graphics(ini_path):
    backup = ini_path + ".before-graphics"
    if not os.path.exists(backup):
        return False
    shutil.copy2(backup, ini_path)
    return True


def aspect_warning(values):
    """The menu and the screen should have the same shape, or the game can crash or look stretched."""
    try:
        screen = values["screen_w"] / values["screen_h"]
        menu = values["menu_w"] / values["menu_h"]
    except (KeyError, ZeroDivisionError):
        return ""
    if abs(screen - menu) > 0.02:
        return "The menu resolution is a different shape from the screen resolution. That can make the game crash or look stretched."
    return ""


def graphics_path(here):
    return os.path.join(here, "graphics.json")


# (2026-12-17, Kiltnodi: one install on an SD card, moved between a Steam Machine and a Steam Deck, "without having to
# manually change graphics settings each time") the graphics choices are kept per device as well: graphics-devices.json
# holds one set for every PC this folder has been used on. A PC that has a set gets it back; a PC seen for the first
# time starts from the last choices made (graphics.json, as before) and has its own from its first save on.
def graphics_devices_path(here):
    return os.path.join(here, "graphics-devices.json")


def device_id():
    """A name for the PC this runs on: its model and board (Linux: 'Jupiter' and 'Galileo' are the Steam Decks) and its
    network name. Only used to tell this folder's PCs apart."""
    parts = []
    for path in ("/sys/class/dmi/id/product_name", "/sys/class/dmi/id/board_name"):
        try:
            with open(path, "r", encoding="utf-8", errors="replace") as f:
                text = f.read().strip()
        except OSError:
            text = ""
        if text and text not in parts:
            parts.append(text)
    try:
        import platform
        host = platform.node().strip()
    except Exception:
        host = ""
    if host and host not in parts:
        parts.append(host)
    return " / ".join(parts)[:120] or "this PC"


def _load_graphics_devices(here):
    try:
        with open(graphics_devices_path(here), "r", encoding="utf-8-sig") as f:
            data = json.load(f)
        return data if isinstance(data, dict) else {}
    except (OSError, ValueError):
        return {}


def load_graphics(here, ini_path=None):
    """This PC's saved choices if it has any, otherwise the last saved ones, otherwise whatever the boot file says now."""
    mine = _load_graphics_devices(here).get(device_id())
    if isinstance(mine, dict):
        return graphics_choices(mine)
    try:
        with open(graphics_path(here), "r", encoding="utf-8-sig") as f:
            return graphics_choices(json.load(f))
    except (OSError, ValueError):
        return read_boot_graphics(ini_path) if ini_path else dict(GRAPHICS_DEFAULTS)


def save_graphics(here, values):
    values = graphics_choices(values)
    with open(graphics_path(here), "w", encoding="utf-8") as f:
        json.dump(values, f, indent=2)
    try:                                    # (this PC's own set; never worth losing the save above over)
        devices = _load_graphics_devices(here)
        devices[device_id()] = values
        with open(graphics_devices_path(here), "w", encoding="utf-8") as f:
            json.dump(devices, f, indent=2, sort_keys=True)
    except OSError:
        pass


# ---------- graphics mod: dgVoodoo + ReShade, installed next to pol.exe ----------
GFX_DGVOODOO_FILES = ("D3D8.dll", "D3DImm.dll", "DDraw.dll", "dgVoodoo.conf", "dgVoodooCpl.exe")   # the last one is dgVoodoo's own settings window
GFX_RESHADE_FILES = ("dxgi.dll", "ReShade.ini", "ReShadePreset.ini", "DefaultPreset.ini")
GFX_RESHADE_DIRS = ("reshade-shaders", "reshade-presets")
GFX_HOOK_DLLS = ("D3D8.dll", "D3DImm.dll", "DDraw.dll", "dxgi.dll")     # the ones switched off/on by renaming
GFX_SETTINGS_EXT = (".ini", ".conf")                                     # never overwritten on a plain update
POL_FOLDER_DEFAULT = r"C:\Program Files (x86)\PlayOnline\SquareEnix\PlayOnlineViewer"


def gfx_state_path(here):
    return os.path.join(here, "gfxmod.json")


def gfx_default_state():
    return {"dgvoodoo": "", "reshade": "", "target": "", "installed": {"files": [], "dirs": []}, "backups": {}}


def gfx_load(here):
    state = gfx_default_state()
    try:
        with open(gfx_state_path(here), "r", encoding="utf-8-sig") as f:
            saved = json.load(f)
        for key in ("dgvoodoo", "reshade", "target"):
            state[key] = str(saved.get(key, ""))
        installed = saved.get("installed", {})
        state["installed"] = {"files": list(installed.get("files", [])), "dirs": list(installed.get("dirs", []))}
        state["backups"] = dict(saved.get("backups", {}))
    except (OSError, ValueError):
        pass
    return state


def gfx_save(here, state):
    with open(gfx_state_path(here), "w", encoding="utf-8") as f:
        json.dump(state, f, indent=2)


def gfx_find_target(cfg_target="", ashita_dir=""):
    """The folder of the loader that starts the game (xiloader.exe / pol.exe): the game loads dgVoodoo and ReShade from there.
    With Ashita that is Ashita's own bootloader folder, the same layout HorizonXI uses."""
    candidates = [cfg_target]
    if ashita_dir:
        candidates.append(os.path.join(ashita_dir, "bootloader"))
    candidates.append(POL_FOLDER_DEFAULT)
    for candidate in candidates:
        if candidate and (os.path.exists(os.path.join(candidate, "xiloader.exe")) or os.path.exists(os.path.join(candidate, "pol.exe"))):
            return candidate
    return cfg_target or ""


def gfx_dgvoodoo_sources(folder):
    """Where each dgVoodoo file is: the folder itself, or the official package's MS\\x86 folder for the DLLs."""
    found = {}
    for name in GFX_DGVOODOO_FILES:
        for sub in ("", os.path.join("MS", "x86")):
            path = os.path.join(folder, sub, name)
            if folder and os.path.isfile(path):
                found[name] = path
                break
    return found


GFX_OUTPUT_APIS = {
    "bestavailable": "best available (usually Direct3D 11)",
    "direct3d11_fl10_0": "Direct3D 11 (feature level 10.0)",
    "direct3d11_fl11_0": "Direct3D 11 (feature level 11.0)",
    "direct3d12_fl11_0": "Direct3D 12 (feature level 11.0)",
    "direct3d12_fl12_0": "Direct3D 12 (feature level 12.0)",
}


def gfx_read_output_api(folder):
    """What dgVoodoo.conf in that folder says dgVoodoo draws with. Returns readable text, or '' if the file or the setting is not there."""
    try:
        with open(os.path.join(folder, "dgVoodoo.conf"), "r", encoding="utf-8-sig", errors="replace") as f:
            for line in f:
                m = re.match(r"^\s*OutputAPI\s*=\s*([A-Za-z0-9_]+)", line)
                if m:
                    return GFX_OUTPUT_APIS.get(m.group(1).lower(), m.group(1))
    except OSError:
        pass
    return ""


def gfx_guess_sources():
    """Looks for the usual places a dgVoodoo or ReShade folder gets left (Desktop). Returns (dgvoodoo, reshade) or empty strings."""
    home = os.path.expanduser("~")
    desktops = [os.path.join(home, "Desktop"), os.path.join(home, "OneDrive", "Desktop")]
    dg, rs = "", ""
    # a HorizonXI install keeps the finished set in its bootloader folder: the best place to copy from
    for horizon in (os.path.join("C:\\", "Games", "Horizonxi", "HorizonXI", "Game", "bootloader"),
                    os.path.join(home, "Games", "Horizonxi", "HorizonXI", "Game", "bootloader")):
        if os.path.isfile(os.path.join(horizon, "D3D8.dll")) and os.path.isfile(os.path.join(horizon, "dxgi.dll")):
            return horizon, horizon
    for desktop in desktops:
        for name in ("dgvoodoo", "dgvoodoo2"):
            folder = os.path.join(desktop, name)
            if not dg and "D3D8.dll" in gfx_dgvoodoo_sources(folder):
                dg = folder
        for name in ("reshadesetup", "reshade"):
            folder = os.path.join(desktop, name)
            if not rs and os.path.isfile(os.path.join(folder, "dxgi.dll")):
                rs = folder
    return dg, rs


def _off(path):
    return path + ".off"


def gfx_install(here, state, reset_settings=False):
    """Copies the chosen dgVoodoo and ReShade files next to pol.exe. Anything of yours that would be overwritten is saved
    first. Your current settings files (.ini, .conf) are kept unless reset_settings is True. Returns a list of messages."""
    target = state["target"]
    if not target or not os.path.isdir(target):
        raise RuntimeError("The game folder (the one with pol.exe) was not found.")
    notes = []
    backup_dir = os.path.join(here, "gfxmod-backup")
    os.makedirs(backup_dir, exist_ok=True)
    installed_files, installed_dirs = state["installed"]["files"], state["installed"]["dirs"]

    plan = []   # (destination name, source path)
    if state["dgvoodoo"]:
        sources = gfx_dgvoodoo_sources(state["dgvoodoo"])
        if "D3D8.dll" not in sources:
            raise RuntimeError("No D3D8.dll in the dgVoodoo folder (looked in the folder and its MS\\x86 subfolder).")
        plan += list(sources.items())
    if state["reshade"]:
        if not os.path.isfile(os.path.join(state["reshade"], "dxgi.dll")):
            raise RuntimeError("No dxgi.dll (ReShade) in the ReShade folder.")
        for name in GFX_RESHADE_FILES:
            path = os.path.join(state["reshade"], name)
            if os.path.isfile(path):
                plan.append((name, path))
    if not plan:
        raise RuntimeError("Choose a dgVoodoo folder, a ReShade folder, or both.")

    for name, source in plan:
        if os.path.normcase(os.path.dirname(source)) == os.path.normcase(target):
            continue
        dest = os.path.join(target, name)
        is_settings = name.lower().endswith(GFX_SETTINGS_EXT)
        if os.path.exists(_off(dest)) and name in GFX_HOOK_DLLS:
            os.remove(_off(dest))                      # installing turns it on
        if os.path.exists(dest):
            if name not in installed_files and name not in state["backups"]:
                shutil.copy2(dest, os.path.join(backup_dir, name))
                state["backups"][name] = name
                notes.append(f"Saved your existing {name} to the backup folder.")
            elif is_settings and not reset_settings:
                notes.append(f"Kept your current {name}.")
                if name not in installed_files:
                    installed_files.append(name)
                continue
        shutil.copy2(source, dest)
        if name not in installed_files:
            installed_files.append(name)
        notes.append(f"Copied {name}.")

    if state["reshade"]:
        for dirname in GFX_RESHADE_DIRS:
            source = os.path.join(state["reshade"], dirname)
            if not os.path.isdir(source):
                continue
            dest = os.path.join(target, dirname)
            if os.path.exists(dest) and dirname not in installed_dirs and not os.path.exists(dest + ".before-launcher"):
                os.rename(dest, dest + ".before-launcher")
                notes.append(f"Moved your existing {dirname} folder to {dirname}.before-launcher.")
            shutil.copytree(source, dest, dirs_exist_ok=True)
            if dirname not in installed_dirs:
                installed_dirs.append(dirname)
            notes.append(f"Copied the {dirname} folder.")
        if not os.path.isdir(os.path.join(state["reshade"], "reshade-shaders")) and not os.path.isdir(os.path.join(target, "reshade-shaders")):
            notes.append("There is no reshade-shaders folder, so the effects in your preset may not load. "
                         "Put the shader files in a folder named reshade-shaders next to your ReShade files and install again.")
    return notes


def gfx_set_enabled(state, enabled):
    """Turns the mod on or off by renaming the DLLs (nothing is deleted)."""
    target = state["target"]
    changed = 0
    for name in state["installed"]["files"]:
        if name not in GFX_HOOK_DLLS:
            continue
        on, off = os.path.join(target, name), _off(os.path.join(target, name))
        if enabled and os.path.exists(off):
            if os.path.exists(on):
                os.remove(on)
            os.rename(off, on)
            changed += 1
        elif not enabled and os.path.exists(on):
            if os.path.exists(off):
                os.remove(off)
            os.rename(on, off)
            changed += 1
    return changed


def gfx_status(state):
    files = state["installed"]["files"]
    if not files:
        return "Not installed"
    hooks = [n for n in files if n in GFX_HOOK_DLLS]
    on = sum(os.path.exists(os.path.join(state["target"], n)) for n in hooks)
    off = sum(os.path.exists(_off(os.path.join(state["target"], n))) for n in hooks)
    if on and not off:
        return "Installed - ON"
    if off and not on:
        return "Installed - OFF"
    if on and off:
        return "Installed - partly on (use Turn ON or Turn OFF)"
    return "Installed, but the files are missing - install again"


def gfx_uninstall(here, state):
    """Removes only what the launcher added and puts your own files back."""
    target = state["target"]
    notes = []
    backup_dir = os.path.join(here, "gfxmod-backup")
    for name in state["installed"]["files"]:
        for path in (os.path.join(target, name), _off(os.path.join(target, name))):
            if os.path.exists(path):
                os.remove(path)
        if name in state["backups"]:
            saved = os.path.join(backup_dir, state["backups"][name])
            if os.path.exists(saved):
                shutil.copy2(saved, os.path.join(target, name))
                notes.append(f"Put your original {name} back.")
        notes.append(f"Removed {name}.")
    for dirname in state["installed"]["dirs"]:
        path = os.path.join(target, dirname)
        if os.path.isdir(path):
            shutil.rmtree(path)
        if os.path.isdir(path + ".before-launcher"):
            os.rename(path + ".before-launcher", path)
            notes.append(f"Put your original {dirname} folder back.")
        notes.append(f"Removed the {dirname} folder.")
    state["installed"] = {"files": [], "dirs": []}
    state["backups"] = {}
    return notes


def gfx_check_shaders(target):
    """Compares the shader folders ReShade.ini looks in with what is really there.
    Returns None if there is no ReShade.ini, else (folders_found, folders_total, missing_names, fx_file_count)."""
    ini = os.path.join(target, "ReShade.ini")
    try:
        with open(ini, "r", encoding="utf-8-sig", errors="replace") as f:
            text = f.read()
    except OSError:
        return None
    m = re.search(r"(?mi)^EffectSearchPaths\s*=\s*(.*)$", text)
    if not m:
        return (0, 0, [], 0)
    found, missing, fx = 0, [], 0
    entries = [e.strip() for e in m.group(1).split(",") if e.strip()]
    for entry in entries:
        path = entry.replace("\\", "/").rstrip("*").rstrip("/")
        if path.startswith("./"):
            path = path[2:]
        full = path if os.path.isabs(path) else os.path.join(target, *path.split("/"))
        if os.path.isdir(full):
            found += 1
            fx += sum(1 for name in os.listdir(full) if name.lower().endswith(".fx"))
        else:
            missing.append(path.split("/")[-1] or path)
    return (found, len(entries), missing, fx)


def gfx_ini_add_paths(target, effect_paths=(), texture_paths=()):
    """Makes sure ReShade.ini searches the given folders (a backup is saved once as ReShade.ini.before-launcher)."""
    ini = os.path.join(target, "ReShade.ini")
    if not os.path.isfile(ini):
        return False
    with open(ini, "r", encoding="utf-8-sig", newline="") as f:
        text = f.read()
    newline = "\r\n" if "\r\n" in text else "\n"
    lines = text.splitlines()
    if not os.path.exists(ini + ".before-launcher"):
        shutil.copy2(ini, ini + ".before-launcher")

    def merge(key, wanted):
        for i, line in enumerate(lines):
            m = re.match(r"^" + key + r"=(.*)$", line)
            if m:
                have = [e for e in m.group(1).split(",") if e.strip()]
                norm = {e.strip().rstrip("\\*").lower() for e in have}
                for path in wanted:
                    if path.rstrip("\\*").lower() not in norm and path.lower() not in {e.strip().lower() for e in have}:
                        have.append(path)
                lines[i] = key + "=" + ",".join(have)
                return
        for i, line in enumerate(lines):          # key missing: add it under [GENERAL]
            if line.strip().upper() == "[GENERAL]":
                lines.insert(i + 1, key + "=" + ",".join(wanted))
                return
        lines.append(key + "=" + ",".join(wanted))

    if effect_paths:
        merge("EffectSearchPaths", list(effect_paths))
    if texture_paths:
        merge("TextureSearchPaths", list(texture_paths))
    with open(ini, "w", encoding="utf-8", newline="") as f:
        f.write(newline.join(lines) + newline)
    return True


def _count_files(folder, extensions=None):
    total = 0
    for _root, _dirs, files in os.walk(folder):
        total += sum(1 for n in files if not extensions or n.lower().endswith(extensions))
    return total


def gfx_add_shaders(state, folder):
    """Adds shaders from a folder. Two kinds of folder work:
    - a reshade-shaders folder (it has Shaders and Textures inside): merged into the game's reshade-shaders folder;
    - a loose folder of .fx files: copied to reshade-shaders\\Shaders\\<folder name>, and ReShade.ini is told to search it.
    Nothing already there is deleted. Returns a list of messages."""
    target = state["target"]
    if not target or not os.path.isdir(target):
        raise RuntimeError("The loader folder was not found.")
    if not folder or not os.path.isdir(folder):
        raise RuntimeError("Choose a folder that holds shaders.")
    dest = os.path.join(target, "reshade-shaders")
    existed = os.path.isdir(dest)
    before = _count_files(dest) if existed else 0

    source = folder
    if not os.path.isdir(os.path.join(source, "Shaders")):
        inner = os.path.join(folder, "reshade-shaders")
        if os.path.isdir(os.path.join(inner, "Shaders")):
            source = inner
    if os.path.isdir(os.path.join(source, "Shaders")):
        if os.path.normcase(os.path.abspath(source)) == os.path.normcase(os.path.abspath(dest)):
            raise RuntimeError("That is already the game's own reshade-shaders folder.")
        shutil.copytree(source, dest, dirs_exist_ok=True)
        notes = [f"Added the shaders from {source}."]
    else:
        fx = _count_files(folder, (".fx", ".fxh"))
        if fx == 0:
            raise RuntimeError("No shader files (.fx) were found in that folder.")
        name = os.path.basename(os.path.normpath(folder)) or "Added"
        loose_shaders = os.path.join(dest, "Shaders", name)
        if os.path.normcase(os.path.abspath(folder)) == os.path.normcase(os.path.abspath(loose_shaders)):
            raise RuntimeError("That folder is already inside the game's reshade-shaders folder.")
        os.makedirs(os.path.dirname(loose_shaders), exist_ok=True)
        shutil.copytree(folder, loose_shaders, dirs_exist_ok=True)
        effect_paths = [".\\reshade-shaders\\Shaders\\" + name + "\\**"]
        texture_paths = []
        textures = os.path.join(os.path.dirname(os.path.normpath(folder)), "Textures")
        if os.path.isdir(textures) and os.path.normcase(os.path.basename(os.path.normpath(folder))) == os.path.normcase("Shaders"):
            shutil.copytree(textures, os.path.join(dest, "Textures", name), dirs_exist_ok=True)
            texture_paths.append(".\\reshade-shaders\\Textures\\" + name + "\\**")
        updated = gfx_ini_add_paths(target, effect_paths, texture_paths)
        notes = [f"Copied {fx} shader file(s) from {folder} into reshade-shaders\\Shaders\\{name}."]
        notes.append("ReShade.ini now searches that folder." if updated else "There is no ReShade.ini yet, so ReShade is not told about the new folder.")
    after = _count_files(dest)
    if not existed and "reshade-shaders" not in state["installed"]["dirs"]:
        state["installed"]["dirs"].append("reshade-shaders")
    notes.append(f"The game's reshade-shaders folder now holds {after} files ({after - before} new).")
    return notes


def gfx_unsearched_shader_folders(target):
    """Shader folders that exist under reshade-shaders but that ReShade.ini does not search, so their effects never show up.
    Returns a list of (folder name, shader file count)."""
    shaders = os.path.join(target, "reshade-shaders", "Shaders")
    if not os.path.isdir(shaders):
        return []
    searched, recursive = set(), set()
    try:
        with open(os.path.join(target, "ReShade.ini"), "r", encoding="utf-8-sig", errors="replace") as f:
            m = re.search(r"(?mi)^EffectSearchPaths\s*=\s*(.*)$", f.read())
        if m:
            for entry in m.group(1).split(","):
                raw = entry.strip().replace("\\", "/")
                path = raw.rstrip("*").rstrip("/").lower()
                if path.startswith("./"):
                    path = path[2:]
                searched.add(path)
                if raw.endswith("**"):
                    recursive.add(path)       # a "folder\**" entry also covers everything inside that folder
    except OSError:
        return []
    result = []
    for name in sorted(os.listdir(shaders)):
        folder = os.path.join(shaders, name)
        if not os.path.isdir(folder):
            continue
        key = "reshade-shaders/shaders/" + name.lower()
        covered = key in searched or any(key.startswith(root + "/") for root in recursive)
        count = _count_files(folder, (".fx",))
        if not covered and count:
            result.append((name, count))
    return result


def gfx_fix_search_paths(target):
    """Adds every shader and texture folder that exists to the search lists in ReShade.ini. Returns the list of folders added."""
    unsearched = gfx_unsearched_shader_folders(target)
    effect_paths = [".\\reshade-shaders\\Shaders\\" + name + "\\**" for name, _count in unsearched]
    texture_paths = []
    textures = os.path.join(target, "reshade-shaders", "Textures")
    if os.path.isdir(textures):
        try:
            with open(os.path.join(target, "ReShade.ini"), "r", encoding="utf-8-sig", errors="replace") as f:
                m = re.search(r"(?mi)^TextureSearchPaths\s*=\s*(.*)$", f.read())
            have = {e.strip().replace("\\", "/").rstrip("*").rstrip("/").lower().lstrip("./") for e in (m.group(1).split(",") if m else [])}
        except OSError:
            have = set()
        for name in sorted(os.listdir(textures)):
            if os.path.isdir(os.path.join(textures, name)) and ("reshade-shaders/textures/" + name.lower()) not in have:
                texture_paths.append(".\\reshade-shaders\\Textures\\" + name + "\\**")
    if effect_paths or texture_paths:
        if not gfx_ini_add_paths(target, effect_paths, texture_paths):
            raise RuntimeError("There is no ReShade.ini in the loader folder.")
    return [p.rstrip("\\*") for p in effect_paths + texture_paths]


def polplugin_on(boot_ini, name):
    """True when Ashita's boot file loads the PlayOnline-stage plugin `name` ([ashita.polplugins] name = 1)."""
    try:
        with open(boot_ini, encoding="utf-8-sig", errors="replace") as handle:
            text = handle.read()
    except OSError:
        return False
    section = re.search(r"(?ms)^\[ashita\.polplugins\]\s*$(.*?)(?=^\[|\Z)", text)
    if not section:
        return False
    m = re.search(r"(?mi)^\s*" + re.escape(name) + r"\s*=\s*(\S+)", section.group(1))
    return bool(m) and m.group(1) not in ("0", "false", "False")


def set_polplugin(boot_ini, name, on):
    """Turns a PlayOnline-stage plugin (XIPivot = 'pivot') on or off in Ashita's boot file. Other lines untouched."""
    with open(boot_ini, encoding="utf-8-sig", errors="replace") as handle:
        text = handle.read()
    value = "1" if on else "0"
    section = re.search(r"(?ms)^\[ashita\.polplugins\]\s*$(.*?)(?=^\[|\Z)", text)
    if not section:
        text = text.rstrip("\n") + f"\n\n[ashita.polplugins]\n{name} = {value}\n"
    else:
        body = section.group(1)
        pattern = r"(?mi)^(\s*" + re.escape(name) + r"\s*=\s*)\S*"
        if re.search(pattern, body):
            body = re.sub(pattern, lambda m: m.group(1) + value, body, count=1)
        else:
            body = f"\n{name} = {value}" + body if not body.startswith("\n") else f"\n{name} = {value}" + body
        text = text[:section.start(1)] + body + text[section.end(1):]
    with open(boot_ini, "w", encoding="utf-8", newline="\r\n") as handle:
        handle.write(text)


def pivot_first_config(ashita_dir):
    """XIPivot's README: the first time, config/pivot/pivot.sample.ini becomes pivot.ini. Never replaces a pivot.ini."""
    folder = os.path.join(ashita_dir, "config", "pivot")
    target, sample = os.path.join(folder, "pivot.ini"), os.path.join(folder, "pivot.sample.ini")
    if os.path.exists(sample) and not os.path.exists(target):
        shutil.copyfile(sample, target)
        return True
    return False
