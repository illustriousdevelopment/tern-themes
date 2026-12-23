"""Local status for the powerline widgets.

Reading (`metrics`, `music`) never contacts a Kubernetes API or changes anything. Two explicit
controls exist for the widgets' hover-card buttons: `spotify playpause|next|previous` and
`use-context NAME` (which edits the kubeconfig, as `kubectl config use-context` does).
"""

import ctypes
import ctypes.util
import datetime
import json
import os
import shutil
import socket
import subprocess
import sys
import time


def command(argv, timeout=2):
    result = subprocess.run(argv, capture_output=True, text=True, timeout=timeout)
    if result.returncode:
        raise RuntimeError(result.stderr.strip() or f"Exit {result.returncode}")
    return result.stdout.strip()


def cpu_ticks():
    if sys.platform == "darwin":
        library = ctypes.CDLL(ctypes.util.find_library("System"))
        library.mach_host_self.restype = ctypes.c_uint32
        library.host_statistics.argtypes = [
            ctypes.c_uint32, ctypes.c_int, ctypes.POINTER(ctypes.c_uint32),
            ctypes.POINTER(ctypes.c_uint32),
        ]
        ticks = (ctypes.c_uint32 * 4)()
        count = ctypes.c_uint32(4)
        if library.host_statistics(library.mach_host_self(), 3, ticks, ctypes.byref(count)):
            raise RuntimeError("Cannot read host CPU counters")
        return tuple(ticks), 2
    if sys.platform.startswith("linux"):
        with open("/proc/stat", encoding="utf-8") as source:
            # Linux guest counters are already included in user/nice.
            ticks = tuple(map(int, source.readline().split()[1:9]))
        return ticks, 3
    raise RuntimeError("CPU collection supports macOS and Linux")


def cpu_percent():
    before, idle = cpu_ticks()
    time.sleep(0.25)
    after, _ = cpu_ticks()
    delta = [((end - start) & 0xFFFFFFFF) if sys.platform == "darwin" else end - start
             for start, end in zip(before, after)]
    total = sum(delta)
    idle_ticks = delta[idle] + (delta[4] if sys.platform.startswith("linux") else 0)
    return round(100 * (total - idle_ticks) / total, 1) if total else 0.0


def find_kubectl():
    # GUI launches omit Homebrew from PATH; don't require loading an interactive shell.
    search_path = os.pathsep.join([os.environ.get("PATH", ""), "/opt/homebrew/bin", "/usr/local/bin"])
    return shutil.which("kubectl", path=search_path)


def metrics():
    now = datetime.datetime.now()
    result = {
        "host": socket.gethostname().split(".")[0],
        "date": now.strftime("%Y-%m-%d"),
        "clock": now.strftime("%H:%M"),
        "weekday": now.strftime("%A, %B %-d"),
        "zone": now.astimezone().strftime("%Z (UTC%z)"),
        "sampled_at": now.isoformat(timespec="seconds"),
    }
    try:
        result["cpu"] = cpu_percent()
    except (OSError, RuntimeError) as error:
        result["cpu_error"] = str(error)
    kubectl = find_kubectl()
    if not kubectl:
        result["kube_error"] = "kubectl not found on PATH or in Homebrew"
    else:
        try:
            result["kube"] = command([kubectl, "config", "current-context"])
            result["kube_contexts"] = command([kubectl, "config", "get-contexts", "-o", "name"]).splitlines()
        except (OSError, RuntimeError, subprocess.TimeoutExpired) as error:
            result["kube_error"] = str(error)
    return result


def music():
    if sys.platform != "darwin":
        return {"state": "unsupported"}
    script = '''
if application "Spotify" is running then
    tell application "Spotify"
        if player state is playing or player state is paused then
            return (player state as text) & character id 9 & artist of current track & character id 9 & name of current track & character id 9 & album of current track
        end if
    end tell
end if
return "stopped"
'''
    try:
        parts = command(["/usr/bin/osascript", "-e", script]).split("\t", 3)
        if len(parts) == 4:
            return {"state": parts[0], "artist": parts[1], "title": parts[2], "album": parts[3]}
        return {"state": "stopped"}
    except (OSError, RuntimeError, subprocess.TimeoutExpired) as error:
        return {"state": "unavailable", "error": str(error)}


SPOTIFY = {"playpause": "playpause", "next": "next track", "previous": "previous track"}


def spotify(action):
    command(["/usr/bin/osascript", "-e", f'tell application "Spotify" to {SPOTIFY[action]}'])
    return music()


def use_context(name):
    kubectl = find_kubectl()
    if not kubectl:
        raise SystemExit("kubectl not found on PATH or in Homebrew")
    command([kubectl, "config", "use-context", name])
    return metrics()


if __name__ == "__main__":
    mode, args = sys.argv[1], sys.argv[2:]
    if mode == "metrics":
        out = metrics()
    elif mode == "music":
        out = music()
    elif mode == "spotify" and len(args) == 1 and args[0] in SPOTIFY:
        out = spotify(args[0])
    elif mode == "use-context" and len(args) == 1:
        out = use_context(args[0])
    else:
        raise SystemExit("Expected metrics, music, spotify playpause|next|previous or use-context NAME")
    print(json.dumps(out, ensure_ascii=False))
