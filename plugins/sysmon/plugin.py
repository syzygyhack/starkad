#!/usr/bin/env python3
"""Starkad system monitor plugin. Reads /proc and reports load over stdio."""
import json
import sys
import threading
import time

contexts = {}
lock = threading.Lock()
running = True
last_cpu = None


def emit(payload):
    sys.stdout.write(json.dumps(payload) + "\n")
    sys.stdout.flush()


def cpu_times():
    with open("/proc/stat") as f:
        parts = f.readline().split()
    values = [int(x) for x in parts[1:]]
    idle = values[3] + (values[4] if len(values) > 4 else 0)
    total = sum(values)
    return idle, total


def mem_percent():
    total = available = 0
    with open("/proc/meminfo") as f:
        for line in f:
            if line.startswith("MemTotal:"):
                total = int(line.split()[1])
            elif line.startswith("MemAvailable:"):
                available = int(line.split()[1])
    if total == 0:
        return 0
    return int(round((1.0 - available / total) * 100))


def update_loop():
    global last_cpu
    while running:
        idle, total = cpu_times()
        if last_cpu is None:
            last_cpu = (idle, total)
            time.sleep(2)
            continue
        didle = idle - last_cpu[0]
        dtotal = total - last_cpu[1]
        last_cpu = (idle, total)
        cpu = 0 if dtotal <= 0 else int(round((1.0 - didle / dtotal) * 100))
        mem = mem_percent()
        with lock:
            items = list(contexts.items())
        for ctx, mode in items:
            if mode == "mem":
                emit({"type": "set_title", "context": ctx, "title": f"{mem}%"})
                emit({"type": "set_subtitle", "context": ctx, "subtitle": "memory used"})
            else:
                emit({"type": "set_title", "context": ctx, "title": f"{cpu}%"})
                emit({"type": "set_subtitle", "context": ctx, "subtitle": f"cpu · {mem}% mem"})
        time.sleep(2)


def main():
    global running
    worker = None
    for raw in sys.stdin:
        raw = raw.strip()
        if not raw:
            continue
        try:
            msg = json.loads(raw)
        except json.JSONDecodeError:
            continue
        kind = msg.get("type")
        if kind == "hello":
            emit({"type": "log", "message": "sysmon plugin ready"})
        elif kind == "will_appear":
            ctx = msg.get("context", "")
            with lock:
                contexts[ctx] = "cpu"
            if worker is None or not worker.is_alive():
                worker = threading.Thread(target=update_loop, daemon=True)
                worker.start()
        elif kind == "will_disappear":
            with lock:
                contexts.pop(msg.get("context", ""), None)
        elif kind == "key_down":
            ctx = msg.get("context", "")
            with lock:
                if ctx in contexts:
                    contexts[ctx] = "mem" if contexts[ctx] == "cpu" else "cpu"
    running = False


if __name__ == "__main__":
    main()
