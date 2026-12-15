#!/usr/bin/env python3
"""End-to-end test: POST /ai/generate-recipe (API.md §8, v0.1.26).

Flow:
  1. nieuw testaccount + huishouden
  2. AI-instelling opslaan (PUT /ai/settings) met de lokale LLM
  3. eigen allergeen zetten (PATCH /auth/me) → moet in de context zitten
  4. POST /ai/generate-recipe → voorstel (201)
  5. goedkeuren: nieuwe producten aanmaken, dan recept opslaan (als de app)
  6. check: recept staat in GET /recipes met categorie
"""
import json
import sys
import time
import urllib.request
import urllib.error

import os

BASE = "http://localhost:8080"
# Lokale test-LLM (llama-server, OpenAI-compatibel). Dev-defaults; override
# via environment voor andere providers.
LLM_BASE = os.environ.get("E2E_LLM_BASE", "http://192.168.0.116:12357")
LLM_KEY = os.environ.get("E2E_LLM_KEY", "nocookies")
LLM_MODEL = os.environ.get("E2E_LLM_MODEL", "qwen3.8-27b")
EMAIL = f"e2e-{int(time.time())}@voorbeeld.be"
PASSWORD = "Wachtwoord!123"
STAMP = int(time.time())


def call(method, path, body=None, token=None, timeout=60):
    url = BASE + path
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(url, data=data, method=method)
    req.add_header("Content-Type", "application/json")
    if token:
        req.add_header("Authorization", "Bearer " + token)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            raw = r.read().decode()
            return r.status, json.loads(raw) if raw else None
    except urllib.error.HTTPError as e:
        raw = e.read().decode()
        try:
            return e.code, json.loads(raw)
        except json.JSONDecodeError:
            return e.code, raw


def main():
    # 1. account + huishouden -------------------------------------------
    s, r = call("POST", "/auth/register", {"email": EMAIL, "password": PASSWORD})
    assert s in (200, 201), f"register: {s} {r}"
    s, r = call("POST", "/auth/login", {"email": EMAIL, "password": PASSWORD})
    assert s == 200, f"login: {s} {r}"
    setup_token = r["accessToken"]
    s, r = call("POST", "/auth/households", {"name": "E2E-testhuis"}, token=setup_token)
    assert s == 200, f"households: {s} {r}"
    token = r["accessToken"]
    household_id = r["households"][0]["householdId"]
    print(f"[ok] account {EMAIL}, huishouden {household_id}")

    # 2. AI-instelling -----------------------------------------------------
    s, r = call("PUT", "/ai/settings",
                {"baseUrl": LLM_BASE, "apiKey": LLM_KEY, "model": LLM_MODEL},
                token=token)
    assert s in (200, 201), f"ai settings: {s} {r}"
    s, r = call("GET", "/ai/settings", token=token)
    assert s == 200 and r.get("configured"), f"ai settings get: {s} {r}"
    assert "nocookies" not in json.dumps(r), "key mag nooit in het antwoord"
    print(f"[ok] AI-instelling: {r.get('baseUrl')} model={r.get('model')} keyPreview={r.get('keyPreview')}")

    # 3. eigen allergeen + te-voorkomend product ---------------------------
    s, r = call("GET", "/recipes/allergens", token=token)
    assert s == 200 and r, f"allergens: {s} {r}"
    allergens = [a["id"] for a in r]
    print(f"[ok] allergen-slugs ({len(allergens)}): {', '.join(allergens)}")
    nut = next((a for a in allergens if "noot" in a), allergens[0])
    s, r = call("PATCH", "/auth/me", {"allergens": [nut]}, token=token)
    assert s in (200, 204), f"me allergens: {s} {r}"
    print(f"[ok] eigen allergeen gezet: {nut}")

    # context-check: de leden-endpoint moet allergens + avoidProducts dragen
    s, r = call("GET", f"/auth/households/{household_id}/members", token=token)
    assert s == 200, f"members: {s} {r}"
    me = r["members"][0]
    assert me.get("allergens") == [nut], f"members.allergens: {me}"
    assert "avoidProducts" in me, f"members.avoidProducts ontbreekt: {me}"
    print(f"[ok] members: allergens={me['allergens']} avoidProducts={me['avoidProducts']}")

    # 4. genereren (de LLM-duur kan oplopen) -------------------------------
    s, r = call("POST", "/ai/generate-recipe",
                {"description": "vlot en gezond, vooral groenten",
                 "category": "hoofdmaaltijd", "portions": 2},
                token=token, timeout=300)
    print(f"[..] generate-recipe → HTTP {s}")
    if s != 200:
        print(json.dumps(r, ensure_ascii=False, indent=2))
        sys.exit("generate-recipe failed")
    p = r
    print(f"[ok] voorstel: {p['name']!r} (categorie={p.get('category')!r}, "
          f"{p.get('portions')} porties)")
    for i, ing in enumerate(p["ingredients"]):
        tag = "bestaand " + ing["productId"] if ing.get("productId") else "NIEUW"
        print(f"     {i+1}. {ing['name']} — {ing['quantity']} {ing['unit']}  ({tag})")
    for step in p["steps"]:
        print(f"     > {step}")
    for np in p.get("newProducts", []):
        print(f"     + nieuw product: {np['name']} ({np['unit']}, "
              f"cat={np.get('category')!r}, opslag={json.dumps(np.get('storage'), ensure_ascii=False)}")

    # allergen-safety: het voorstel mag het te-voorkomende allergeen niet
    # bevatten (de server weigert anders — hier alleen informatief).
    names = [i["name"].lower() for i in p["ingredients"]] + \
            [n["name"].lower() for n in p.get("newProducts", [])]
    hits = [n for n in names if nut.lower() in n]
    print(f"[..] allergencheck '{nut}': {'BEVAT (verwacht: geweigerd)' if hits else ' schoon'}"
          f" {hits if hits else ''}")

    # 5. goedkeuren — exact wat de app doet --------------------------------
    created = {}  # naam (lower) → id
    for np in p.get("newProducts", []):
        body = {"name": np["name"], "category": np["category"], "unit": np["unit"]}
        if np.get("units"):
            body["units"] = np["units"]
        if np.get("allergens"):
            body["allergens"] = np["allergens"]
        if np.get("storage"):
            body["storage"] = np["storage"]
        s, r = call("POST", "/recipes/products", body, token=token)
        assert s in (200, 201), f"product create {np['name']}: {s} {r}"
        created[np["name"].lower()] = r["id"]
        print(f"[ok] product aangemaakt: {np['name']} → {r['id']}")

    ingredients = []
    for ing in p["ingredients"]:
        item = {"name": ing["name"], "quantity": ing["quantity"], "unit": ing["unit"]}
        if ing.get("productId"):
            item["productId"] = ing["productId"]
        else:
            cid = created.get(ing["name"].lower())
            assert cid, f"nieuw product niet aangemaakt: {ing['name']}"
            item["productId"] = cid
        ingredients.append(item)

    body = {
        "name": p["name"],
        "description": p.get("description"),
        "category": p.get("category"),
        "portions": p["portions"],
        "prepMinutes": p.get("prepMinutes"),
        "cookMinutes": p.get("cookMinutes"),
        "ingredients": ingredients,
        "steps": p["steps"],
    }
    s, r = call("POST", "/recipes", body, token=token)
    assert s in (200, 201), f"recipe create: {s} {r}"
    recipe_id = r["id"]
    print(f"[ok] recept opgeslagen: {r['name']!r} id={recipe_id} category={r.get('category')!r}")

    # 6. check -------------------------------------------------------------
    s, r = call("GET", "/recipes", token=token)
    items = r["content"] if isinstance(r, dict) else r
    mine = [x for x in items if x["id"] == recipe_id]
    assert mine, "nieuwe recept ontbreekt in de lijst"
    print(f"[ok] GET /recipes toont het recept (categorie={mine[0].get('category')!r})")

    print("\nE2E OK — volledige flow geslaagd.")


if __name__ == "__main__":
    main()
