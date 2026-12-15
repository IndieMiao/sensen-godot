#!/usr/bin/env python3
"""SEN-C-813 (audio/spec §0, owner SEN-C-809): asks ElevenLabs' sound-effects model for the takes a batch's recipe
(tools/audio/eleven_batch2.json) describes, and keeps each take's record — prompt, parameters, model, time and the
SHA-256 of the file that came back — so the shipped files can be traced to what was generated (audio/spec §5.7).

    python3 -I tools/audio/eleven_sfx.py RECIPE WORK sfx_cook_tick:a sfx_cook_plop:a ...   # those takes
    python3 -I tools/audio/eleven_sfx.py RECIPE WORK --missing                             # every take not yet in WORK
    python3 -I tools/audio/eleven_sfx.py RECIPE WORK --count                               # generations used so far

WORK (outside the repository) gets raw/<name>__<take>.wav as it came, and takes.jsonl with one line per request made,
failed ones too: every request counts against the card's cap (the recipe's `cap`), which this refuses to pass.
The key is read from ~/.local/state/sensen-godot/elevenlabs.json in here and only ever goes into the request header.
"""
import concurrent.futures
import datetime
import hashlib
import json
import os
import sys
import urllib.error
import urllib.request

API = "https://api.elevenlabs.io/v1/sound-generation?output_format=wav_44100"
KEY_FILE = os.path.expanduser("~/.local/state/sensen-godot/elevenlabs.json")
MODEL = "eleven_text_to_sound_v2"
TRIES = 3   # the first attempt and two retries (audio.elevenlabs usage note)


def load(path: str) -> dict:
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def log_lines(work: str) -> list:
    path = os.path.join(work, "takes.jsonl")
    if not os.path.isfile(path): return []
    with open(path, encoding="utf-8") as f:
        return [json.loads(line) for line in f if line.strip()]


def body_of(take: dict) -> dict:
    """The request's JSON: the take's text and whichever of the model's parameters it sets."""
    body = {"text": take["text"], "model_id": take.get("model_id", MODEL)}
    for k in ("duration_seconds", "prompt_influence", "loop"):
        if k in take: body[k] = take[k]
    return body


def generate(key: str, name: str, take_id: str, take: dict, work: str) -> dict:
    body = body_of(take)
    record = {"sound": name, "take": take_id, "request": body,
              "generated_at": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds")}
    req = urllib.request.Request(API, data=json.dumps(body).encode("utf-8"), method="POST",
                                 headers={"xi-api-key": key, "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=180) as r:
            data = r.read()
    except urllib.error.HTTPError as e:
        record["error"] = "HTTP %d: %s" % (e.code, e.read()[:300].decode("utf-8", "replace"))
        return record
    except (urllib.error.URLError, TimeoutError, OSError) as e:
        record["error"] = "%s: %s" % (type(e).__name__, e)
        return record
    rel = os.path.join("raw", "%s__%s.wav" % (name, take_id))
    with open(os.path.join(work, rel), "wb") as f:
        f.write(data)
    record.update({"file": rel, "bytes": len(data), "sha256": hashlib.sha256(data).hexdigest()})
    return record


def main() -> int:
    args = sys.argv[1:]
    if len(args) < 3:
        print(__doc__)
        return 2
    recipe, work, wanted = load(args[0]), args[1], args[2:]
    os.makedirs(os.path.join(work, "raw"), exist_ok=True)
    done = log_lines(work)
    used = len(done)
    if wanted == ["--count"]:
        print("%d of %d generations used" % (used, recipe["cap"]))
        return 0
    have = {(r["sound"], r["take"]) for r in done if "sha256" in r}
    if wanted == ["--missing"]:
        wanted = ["%s:%s" % (n, t) for n, s in recipe["sounds"].items() for t in s.get("takes", {})
                  if (n, t) not in have]
    jobs = []
    for w in wanted:
        name, _, take_id = w.partition(":")
        take = recipe["sounds"].get(name, {}).get("takes", {}).get(take_id)
        if take is None:
            print("no take %s in the recipe" % w)
            return 2
        jobs.append((name, take_id, take))
    if used + len(jobs) > recipe["cap"]:
        print("%d takes asked, %d of %d used: over the card's cap, nothing generated" % (len(jobs), used, recipe["cap"]))
        return 3
    key = load(KEY_FILE)["elevenlabs_api_key"]
    failed, made = 0, 0
    with open(os.path.join(work, "takes.jsonl"), "a", encoding="utf-8") as log, \
            concurrent.futures.ThreadPoolExecutor(max_workers=3) as pool:
        pending = {pool.submit(generate, key, n, t, take, work): (n, t, take, 1) for n, t, take in jobs}
        while pending:
            fut = next(concurrent.futures.as_completed(pending))
            n, t, take, attempt = pending.pop(fut)
            rec = fut.result()
            rec["attempt"] = attempt
            made += 1
            log.write(json.dumps(rec, ensure_ascii=False) + "\n")
            log.flush()
            if "error" in rec:
                print("%s:%s attempt %d failed: %s" % (n, t, attempt, rec["error"]))
                quota = "quota" in rec["error"].lower() or "credits" in rec["error"].lower()
                room = used + made + len(pending) < recipe["cap"]   # a retry is a generation too
                if attempt < TRIES and not quota and room:
                    pending[pool.submit(generate, key, n, t, take, work)] = (n, t, take, attempt + 1)
                else:
                    failed += 1
            else:
                print("%s:%s %d bytes %s" % (n, t, rec["bytes"], rec["sha256"][:12]))
    print("%d generations used of %d" % (len(log_lines(work)), recipe["cap"]))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
