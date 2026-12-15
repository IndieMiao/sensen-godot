#!/usr/bin/env python3
"""SEN-C-729, used again by SEN-C-812 (audio spec: project memory audio/spec §五.7): one ElevenLabs Sound Effects
generation, with its source record. --cap is the card's generation limit (SEN-C-812: 60).

    python3 -I tools/audio/elevenlabs_sfx.py --out DIR --name NAME --text "PROMPT" [--seconds 20] [--loop]
                                             [--influence 0.4] [--model eleven_text_to_sound_v2] [--cap 10]

Writes DIR/NAME.raw.wav (the response body, untouched) and DIR/NAME.source.json (prompt, parameters, model, UTC time,
byte size and SHA-256 of the raw file, estimated credits), and appends one line to DIR/ledger.jsonl. Before calling it
counts the ledger: with --cap generations already made (the card's limit, set by PM) it stops without calling, since
more would be spending. One request, no automatic retry; a failure is reported and counted as an attempt.

The key is read from ~/.local/state/sensen-godot/elevenlabs.json (capability audio.elevenlabs) only into the request
header: never printed, logged, passed on a command line or written to a file. Credits: 40 per second when a duration
is given, 200 otherwise (capability note, 2026-12-11).
"""
import argparse
import datetime
import hashlib
import json
import os
import sys
import urllib.error
import urllib.request

KEY_FILE = os.path.expanduser("~/.local/state/sensen-godot/elevenlabs.json")
URL = "https://api.elevenlabs.io/v1/sound-generation?output_format=wav_44100"


def ledger_count(path: str) -> int:
    if not os.path.exists(path): return 0
    with open(path, encoding="utf-8") as f:
        return sum(1 for line in f if line.strip())


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", required=True)
    ap.add_argument("--name", required=True)
    ap.add_argument("--text", required=True)
    ap.add_argument("--seconds", type=float)
    ap.add_argument("--loop", action="store_true")
    ap.add_argument("--influence", type=float, default=0.3)
    ap.add_argument("--model", default="eleven_text_to_sound_v2")
    ap.add_argument("--cap", type=int, default=10)
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    ledger = os.path.join(a.out, "ledger.jsonl")
    used = ledger_count(ledger)
    if used >= a.cap:
        print("stopped: %d of %d generations already used; more needs PM (spending)" % (used, a.cap))
        return 2
    raw_path = os.path.join(a.out, a.name + ".raw.wav")
    if os.path.exists(raw_path):
        print("stopped: %s exists; pick another --name" % raw_path)
        return 2
    params = {"text": a.text, "prompt_influence": a.influence, "model_id": a.model, "loop": a.loop}
    if a.seconds is not None: params["duration_seconds"] = a.seconds
    with open(KEY_FILE, encoding="utf-8") as f:
        key = json.load(f)["elevenlabs_api_key"]
    req = urllib.request.Request(URL, data=json.dumps(params).encode(), method="POST",
                                 headers={"xi-api-key": key, "Content-Type": "application/json"})
    del key
    when = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    record = {"name": a.name, "endpoint": URL, "params": params, "generated_at": when,
              "estimated_credits": round(40 * a.seconds) if a.seconds is not None else 200}
    try:
        with urllib.request.urlopen(req, timeout=180) as r:
            body = r.read()
            record["content_type"] = r.headers.get("Content-Type")
            cost = r.headers.get("character-cost") or r.headers.get("x-character-cost")
            if cost: record["reported_cost"] = cost
    except urllib.error.HTTPError as e:
        detail = e.read()[:400].decode("utf-8", "replace")
        record.update(status="failed", http_status=e.code, error=detail)
        with open(ledger, "a", encoding="utf-8") as f: f.write(json.dumps(record, ensure_ascii=False) + "\n")
        print("failed: HTTP %d %s" % (e.code, detail))
        return 1
    except Exception as e:  # network
        record.update(status="failed", error=type(e).__name__ + ": " + str(e)[:200])
        with open(ledger, "a", encoding="utf-8") as f: f.write(json.dumps(record, ensure_ascii=False) + "\n")
        print("failed: " + record["error"])
        return 1
    with open(raw_path, "wb") as f: f.write(body)
    record.update(status="ok", raw_file=os.path.basename(raw_path), bytes=len(body),
                  sha256=hashlib.sha256(body).hexdigest())
    with open(os.path.join(a.out, a.name + ".source.json"), "w", encoding="utf-8") as f:
        json.dump(record, f, indent=1, ensure_ascii=False)
        f.write("\n")
    with open(ledger, "a", encoding="utf-8") as f: f.write(json.dumps(record, ensure_ascii=False) + "\n")
    print("ok: %s %d bytes sha256 %s (generation %d of %d)" % (raw_path, len(body), record["sha256"], used + 1, a.cap))
    return 0


if __name__ == "__main__":
    sys.exit(main())
