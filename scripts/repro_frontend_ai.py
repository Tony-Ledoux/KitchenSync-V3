#!/usr/bin/env python3
"""Reproduce the frontend AI-generate call (post f489c55):
- X-Request-Id header (client-chosen, timestamp-hex)
- possibly empty body {}
through the gateway, with a fresh account + AI setting.
"""
import json
import time
import urllib.request
import urllib.error
import uuid

BASE = "http://localhost:8080"
LLM_BASE = "http://192.168.0.116:12357"
LLM_KEY = "nocookies"
LLM_MODEL = "qwen3.8-27b"
EMAIL = f"repro-{int(time.time())}@voorbeeld.be"
PASSWORD = "Wachtwoord!123"


def call(method, path, body=None, token=None, headers=None, timeout=120):
    url = BASE + path
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(url, data=data, method=method)
    req.add_header("Content-Type", "application/json")
    if token:
        req.add_header("Authorization", "Bearer " + token)
    for k, v in (headers or {}).items():
        req.add_header(k, v)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            raw = r.read().decode()
            return r.status, json.loads(raw) if raw else None
    except urllib.error.HTTPError as e:
        raw = e.read().decode()
        try:
            return e.code, json.loads(raw)
        except Exception:
            return e.code, raw


def main():
    s, r = call("POST", "/auth/register", {"email": EMAIL, "password": PASSWORD})
    if s not in (200, 201):
        print(f"[!!] register {s}: {r}")
    s, r = call("POST", "/auth/login", {"email": EMAIL, "password": PASSWORD})
    setup_token = r["accessToken"]
    s, r = call("POST", "/auth/households", {"name": "Repro-testhuis"},
                token=setup_token)
    token = r["accessToken"]
    hh = r["households"][0]["householdId"]
    print(f"[ok] account {EMAIL}, huishouden {hh}")

    s, r = call("PUT", "/ai/settings",
                {"baseUrl": LLM_BASE, "apiKey": LLM_KEY, "model": LLM_MODEL},
                token=token)
    print(f"[ok] settings {s}: {r}")

    # exact frontend shape: X-Request-Id + possibly-empty body
    rid = f"{int(time.time() * 1_000_000)}-a1b2c3d4"
    t0 = time.time()
    s, r = call("POST", "/ai/generate-recipe", {},
                token=token, headers={"X-Request-Id": rid}, timeout=180)
    dt = time.time() - t0
    print(f"[result] empty body + X-Request-Id={rid} -> HTTP {s} in {dt:.1f}s")
    print(json.dumps(r, ensure_ascii=False, indent=2)[:2000])

    # and with a description (like user typing something)
    t0 = time.time()
    rid2 = f"{int(time.time() * 1_000_000)}-deadbeef"
    s, r = call("POST", "/ai/generate-recipe",
                {"description": "snelle lunch"},
                token=token, headers={"X-Request-Id": rid2}, timeout=180)
    dt = time.time() - t0
    print(f"[result] description + X-Request-Id={rid2} -> HTTP {s} in {dt:.1f}s")
    print(json.dumps(r, ensure_ascii=False, indent=2)[:2000])


if __name__ == "__main__":
    main()
