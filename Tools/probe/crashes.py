#!/usr/bin/env python3
"""crashes.py LABEL SINCE: prints what the crash reports written since SINCE (seconds since 1970) say, briefly."""
import glob, json, os, sys

label, since = sys.argv[1], float(sys.argv[2])
folder = os.path.expanduser("~/Library/Logs/DiagnosticReports")
reports = [p for p in glob.glob(folder + "/**/GymLog*.ips", recursive=True) if os.path.getmtime(p) >= since]
for path in sorted(reports, key=os.path.getmtime)[:4]:
    def say(text):
        print(f"[{label}] CRASH {text}"[:300])
    say(os.path.basename(path))
    try:
        with open(path, errors="replace") as f:
            f.readline()                      # a line about the report itself
            report = json.loads(f.read())
        say(json.dumps(report.get("exception", {})))
        for image, lines in (report.get("asi") or {}).items():
            for line in lines:
                say(f"{image}: {line}")
        images = report.get("usedImages", [])
        thread = report["threads"][report.get("faultingThread", 0)]
        for i, frame in enumerate(thread.get("frames", [])[:45]):
            image = images[frame["imageIndex"]].get("name", "?") if frame.get("imageIndex", -1) < len(images) else "?"
            where = f" ({frame['sourceFile']}:{frame.get('sourceLine', '?')})" if "sourceFile" in frame else ""
            say(f"  #{i} {image}  {frame.get('symbol', hex(frame.get('imageOffset', 0)))}{where}")
    except (OSError, ValueError, KeyError, IndexError) as error:
        say(f"couldn't be read: {error!r}")
