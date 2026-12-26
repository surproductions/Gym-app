"""busy.py FILE: while tests run, writes every 20 s how busy the Mac and the app are, and what the app's main thread is doing.
Tells an app that hangs from a Mac that's too slow. (Started by run_tests when WATCH_APP is set, shown when a test fails.)"""
import os, re, subprocess, sys, time


def run(*command, wait=60):
    try:
        return subprocess.run(command, capture_output=True, text=True, errors="replace", timeout=wait).stdout
    except (subprocess.TimeoutExpired, OSError):
        return ""


def sampled(pid):
    path = sys.argv[1] + ".sample"
    if os.path.exists(path):
        os.remove(path)
    run("sample", pid, "1", "-mayDie", "-file", path)
    try:
        return open(path, errors="replace").read()
    except OSError:
        return ""


def doing(report):
    """The main thread in what `sample` wrote: where most of the time went, the app's own functions and the innermost ones."""
    lines = report.split("Call graph:")[-1].splitlines()
    start = next((i for i, l in enumerate(lines) if re.search(r"\d+ Thread_", l) and "main-thread" in l), None)
    if start is None:
        return "no main thread to be seen"
    total = int(re.search(r"(\d+) Thread_", lines[start]).group(1))
    path, depth = [], -1
    for line in lines[start + 1:]:
        found = re.match(r"([\s+!:|]*)(\d+) (.+?)  \(in ([^)]+)\)", line)
        if not found or re.search(r"\d+ Thread_", line):
            break
        at, count = len(found.group(1)), int(found.group(2))
        if at > depth and count * 2 >= total:
            path.append((found.group(3)[:110], found.group(4)))
            depth = at
    ours = [name for name, library in path if library.startswith("GymLog")]
    return "in " + " < ".join(name for name, _ in reversed(path[-4:])) + (" | app: " + " < ".join(reversed(ours[-4:])) if ours else "")


if __name__ == "__main__":
    out = open(sys.argv[1], "a", buffering=1)
    while True:
        load = os.getloadavg()[0]
        apps = [l.split(None, 2) for l in run("ps", "-axo", "pid=,%cpu=,command=").splitlines() if re.search(r"/GymLog\.app/GymLog( |$)", l)]
        now = time.strftime("%H:%M:%S", time.gmtime())
        if not apps:
            print(f"{now} load {load:.0f}, the app isn't running", file=out)
        for pid, cpu, _ in apps:
            print(f"{now} load {load:.0f}, app {cpu}% {doing(sampled(pid))}"[:900], file=out)
        time.sleep(20)
