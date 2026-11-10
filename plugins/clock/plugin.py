#!/usr/bin/env python3
"""Starkad clock plugin. Speaks newline-delimited JSON over stdio."""
import json
import sys
import threading
import time
from datetime import datetime

contexts = {}
lock = threading.Lock()
running = True


def emit(payload):
    sys.stdout.write(json.dumps(payload) + "\n")
    sys.stdout.flush()


def tick():
    while running:
        now = datetime.now()
        with lock:
            items = list(contexts.items())
        for ctx, use_24h in items:
            if use_24h:
                title = now.strftime("%H:%M")
                subtitle = now.strftime("%a %d %b")
            else:
                title = now.strftime("%I:%M").lstrip("0")
                subtitle = now.strftime("%a %d %b") + " " + now.strftime("%p")
            emit({"type": "set_title", "context": ctx, "title": title})
            emit({"type": "set_subtitle", "context": ctx, "subtitle": subtitle})
        time.sleep(1.0)


def main():
    global running
    updater = None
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
            emit({"type": "log", "message": "clock plugin ready"})
        elif kind == "will_appear":
            ctx = msg.get("context", "")
            with lock:
                contexts[ctx] = True
            if updater is None or not updater.is_alive():
                updater = threading.Thread(target=tick, daemon=True)
                updater.start()
        elif kind == "will_disappear":
            with lock:
                contexts.pop(msg.get("context", ""), None)
        elif kind == "key_down":
            ctx = msg.get("context", "")
            with lock:
                if ctx in contexts:
                    contexts[ctx] = not contexts[ctx]
    running = False


if __name__ == "__main__":
    main()
