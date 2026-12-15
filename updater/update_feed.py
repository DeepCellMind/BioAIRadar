#!/usr/bin/env python3
"""Daily updater for the BioAI Radar feed.

1. Collects new items from public sources (bioRxiv, arXiv, PubMed, GitHub releases).
2. Optionally (if ANTHROPIC_API_KEY is set) asks Claude to pick the significant items,
   write the daily summary, and move capabilities between
   routine / works / emerging / notYet with evidence.
3. Writes feed/feed.json. The GitHub workflow commits it; the apps download it.

Standard library only. Run:  python3 updater/update_feed.py --feed feed/feed.json
"""
from __future__ import annotations

import argparse
import datetime as dt
import json
import os
import re
import sys
import urllib.error
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET

STATUSES = ("routine", "works", "emerging", "notYet")
USER_AGENT = "BioAIRadar-feed-updater/1.0"
MAX_DIGEST = 500
MAX_CHANGES = 300
MAX_CANDIDATES = 40

AI_TERMS = re.compile(
    r"\b(deep learning|neural network|transformer|foundation model|language model|LLM|"
    r"diffusion model|generative|machine learning|AI agent|agentic|AlphaFold|ESM|Evo ?2|"
    r"virtual cell|zero-shot|graph neural|self-supervised|benchmark)\b",
    re.I,
)

# Keyword -> area id, used when no LLM is available.
AREA_HINTS = [
    ("structure", r"structure prediction|folding|alphafold|esmfold|docking|ligand|cryo|conformation|rna structure|complex"),
    ("design", r"de novo|protein design|binder|antibod|nanobod|enzyme design|rfdiffusion|inverse folding"),
    ("genomics", r"genom|variant|dna language|regulatory|splic|chromatin|enhancer|gwas|evo ?2|alphagenome"),
    ("singlecell", r"single[- ]cell|scrna|perturb|virtual cell|spatial transcript|cell atlas"),
    ("agents", r"agent|agentic|llm|large language model|autonomous|copilot"),
    ("clinic", r"drug|clinical|trial|patient|therapeut|toxicity|admet"),
]


# ----------------------------------------------------------------------------- http

def http_get(url: str, headers: dict | None = None, timeout: int = 30) -> bytes:
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT, **(headers or {})})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return resp.read()


def http_json(url: str, headers: dict | None = None):
    return json.loads(http_get(url, headers).decode("utf-8"))


def safe(fetcher, *args):
    try:
        return fetcher(*args)
    except Exception as exc:  # a broken source must not stop the run
        print(f"[warn] {fetcher.__name__} failed: {exc}", file=sys.stderr)
        return []


# ----------------------------------------------------------------------------- sources

def fetch_biorxiv(since: dt.date, until: dt.date) -> list[dict]:
    wanted = {"bioinformatics", "genomics", "systems biology", "synthetic biology", "biophysics", "genetics"}
    out, cursor = [], 0
    for _ in range(40):  # up to 4000 records
        data = http_json(f"https://api.biorxiv.org/details/biorxiv/{since}/{until}/{cursor}")
        records = data.get("collection", [])
        for r in records:
            if r.get("category", "").lower() not in wanted:
                continue
            text = f"{r.get('title', '')} {r.get('abstract', '')}"
            if not AI_TERMS.search(text):
                continue
            out.append({
                "source": "bioRxiv", "kind": "paper", "date": r.get("date"),
                "title": r.get("title", "").strip(), "abstract": r.get("abstract", "")[:1200],
                "url": f"https://doi.org/{r['doi']}" if r.get("doi") else None,
            })
        if len(records) < 100:
            break
        cursor += 100
    return out


def fetch_arxiv(since: dt.date) -> list[dict]:
    query = ("(cat:q-bio.BM OR cat:q-bio.GN OR cat:q-bio.QM OR cat:q-bio.MN) AND "
             '(abs:"deep learning" OR abs:"language model" OR abs:"foundation model" OR '
             'abs:"diffusion" OR abs:"agent" OR abs:"transformer")')
    url = "http://export.arxiv.org/api/query?" + urllib.parse.urlencode({
        "search_query": query, "sortBy": "submittedDate", "sortOrder": "descending", "max_results": 100})
    ns = {"a": "http://www.w3.org/2005/Atom"}
    root = ET.fromstring(http_get(url))
    out = []
    for e in root.findall("a:entry", ns):
        published = (e.findtext("a:published", default="", namespaces=ns) or "")[:10]
        if not published or dt.date.fromisoformat(published) < since:
            continue
        out.append({
            "source": "arXiv", "kind": "paper", "date": published,
            "title": " ".join((e.findtext("a:title", default="", namespaces=ns) or "").split()),
            "abstract": " ".join((e.findtext("a:summary", default="", namespaces=ns) or "").split())[:1200],
            "url": (e.findtext("a:id", default="", namespaces=ns) or "").replace("http://", "https://"),
        })
    return out


def fetch_pubmed(days: int) -> list[dict]:
    term = ('("deep learning"[tiab] OR "foundation model"[tiab] OR "large language model"[tiab] '
            'OR "AI agent"[tiab] OR "protein language model"[tiab] OR "generative"[tiab]) AND '
            '(bioinformatics[tiab] OR genom*[tiab] OR protein[tiab] OR single-cell[tiab])')
    base = "https://eutils.ncbi.nlm.nih.gov/entrez/eutils/"
    ids = http_json(base + "esearch.fcgi?" + urllib.parse.urlencode({
        "db": "pubmed", "term": term, "reldate": days, "datetype": "edat",
        "retmax": 60, "retmode": "json"}))["esearchresult"].get("idlist", [])
    if not ids:
        return []
    summ = http_json(base + "esummary.fcgi?" + urllib.parse.urlencode({
        "db": "pubmed", "id": ",".join(ids), "retmode": "json"}))["result"]
    out = []
    for pmid in ids:
        r = summ.get(pmid, {})
        out.append({
            "source": f"PubMed · {r.get('source', '')}".strip(" ·"), "kind": "paper",
            "date": _pubmed_date(r.get("sortpubdate", "")),
            "title": r.get("title", "").strip(), "abstract": "",
            "url": f"https://pubmed.ncbi.nlm.nih.gov/{pmid}/",
        })
    return out


def _pubmed_date(s: str) -> str | None:
    m = re.match(r"(\d{4})/(\d{2})/(\d{2})", s or "")
    return f"{m[1]}-{m[2]}-{m[3]}" if m else None


def fetch_github_releases(tools: list[dict], since: dt.date) -> list[dict]:
    headers = {"Accept": "application/vnd.github+json"}
    if os.environ.get("GITHUB_TOKEN"):
        headers["Authorization"] = f"Bearer {os.environ['GITHUB_TOKEN']}"
    out = []
    for tool in tools:
        repo = tool.get("github")
        if not repo:
            continue
        try:
            releases = http_json(f"https://api.github.com/repos/{repo}/releases?per_page=3", headers)
        except urllib.error.HTTPError as exc:
            print(f"[warn] {repo}: HTTP {exc.code}", file=sys.stderr)
            continue
        for rel in releases:
            published = (rel.get("published_at") or "")[:10]
            if not published:
                continue
            tool["lastRelease"] = max(tool.get("lastRelease", ""), published)
            if dt.date.fromisoformat(published) >= since:
                out.append({
                    "source": f"GitHub · {repo}", "kind": "release", "date": published,
                    "title": f"{tool['name']} {rel.get('tag_name', '')}".strip(),
                    "abstract": (rel.get("body") or "")[:800], "url": rel.get("html_url"),
                    "toolId": tool["id"],
                })
    return out


# ----------------------------------------------------------------------------- helpers

def slug(text: str, n: int = 48) -> str:
    return re.sub(r"[^a-z0-9]+", "-", text.lower()).strip("-")[:n]


def guess_areas(text: str) -> list[str]:
    t = text.lower()
    return [area for area, pat in AREA_HINTS if re.search(pat, t)][:2] or ["agents"]


def rank(candidates: list[dict]) -> list[dict]:
    def score(c):
        text = f"{c['title']} {c.get('abstract', '')}"
        return (c["kind"] == "release") * 5 + len(AI_TERMS.findall(text))
    seen, unique = set(), []
    for c in sorted(candidates, key=score, reverse=True):
        key = slug(c["title"], 80)
        if c.get("url") and key not in seen:
            seen.add(key)
            unique.append(c)
    return unique[:MAX_CANDIDATES]


def all_capabilities(feed: dict) -> dict[str, dict]:
    return {c["id"]: c for a in feed["areas"] for c in a["capabilities"]}


# ----------------------------------------------------------------------------- Claude

def ask_claude(feed: dict, candidates: list[dict], today: str) -> dict | None:
    key = os.environ.get("ANTHROPIC_API_KEY")
    if not key:
        return None
    # GitHub passes an unset repository variable as "", so fall back on empty too.
    model = os.environ.get("ANTHROPIC_MODEL", "").strip() or "claude-sonnet-5-5"
    capmap = [
        {"areaId": a["id"], "id": c["id"], "title": c["title"], "status": c["status"], "detail": c["detail"]}
        for a in feed["areas"] for c in a["capabilities"]
    ]
    numbered = [
        {"i": i, "source": c["source"], "date": c.get("date"), "title": c["title"],
         "abstract": c.get("abstract", "")[:700], "url": c["url"]}
        for i, c in enumerate(candidates)
    ]
    prompt = f"""You maintain a daily tracker of what AI can and cannot yet do in bioinformatics.
Today is {today}. Status levels: routine (solved for everyday use), works (useful with caveats),
emerging (demonstrated, not yet reliable or widely available), notYet (open problem).

Current capability map:
{json.dumps(capmap, ensure_ascii=False)}

New items collected in the last days (numbered):
{json.dumps(numbered, ensure_ascii=False)}

Be conservative. Only change a status when an item gives real evidence (peer review, a strong benchmark,
a public release). Preprints alone rarely justify moving to "routine". Write in your own words.

Reply with ONLY a JSON object:
{{
  "summary": "2-3 sentences: what changed today and why it matters",
  "digest": [{{"i": <item number>, "title": "short title", "summary": "1-2 sentences", "areaIds": ["..."], "capabilityIds": ["..."]}}],
  "capabilityUpdates": [{{"id": "<existing id>", "status": "<new status or omit>", "detail": "<updated detail or omit>", "evidenceItems": [<item numbers>], "reason": "why"}}],
  "newCapabilities": [{{"areaId": "<existing area id>", "id": "<area>.<kebab-name>", "title": "...", "status": "...", "detail": "...", "tools": ["..."], "evidenceItems": [<item numbers>]}}]
}}
Pick 3-12 digest items (fewer on a quiet day). Use empty lists when nothing qualifies."""
    body = json.dumps({"model": model, "max_tokens": 6000,
                       "messages": [{"role": "user", "content": prompt}]}).encode()
    req = urllib.request.Request("https://api.anthropic.com/v1/messages", data=body, headers={
        "x-api-key": key, "anthropic-version": "2023-06-01", "content-type": "application/json",
        "User-Agent": USER_AGENT})
    try:
        with urllib.request.urlopen(req, timeout=180) as resp:
            data = json.loads(resp.read())
    except urllib.error.HTTPError as exc:
        detail = exc.read().decode("utf-8", "replace")[:500]
        print(f"[warn] Claude call failed (HTTP {exc.code}, model={model!r}): {detail}", file=sys.stderr)
        return None
    except Exception as exc:
        print(f"[warn] Claude call failed, falling back to keyword mode: {exc}", file=sys.stderr)
        return None
    text = "".join(b.get("text", "") for b in data.get("content", []) if b.get("type") == "text")
    m = re.search(r"\{.*\}", text, re.S)
    if not m:
        print("[warn] Claude reply had no JSON", file=sys.stderr)
        return None
    try:
        return json.loads(m.group(0))
    except json.JSONDecodeError as exc:
        print(f"[warn] bad JSON from Claude: {exc}", file=sys.stderr)
        return None


# ----------------------------------------------------------------------------- apply

def evidence_from(indices, candidates) -> list[dict]:
    ev = []
    for i in indices or []:
        if isinstance(i, int) and 0 <= i < len(candidates):  # URLs only from collected items
            c = candidates[i]
            ev.append({"title": c["title"], "url": c["url"], "date": c.get("date")})
    return ev


def apply_llm(feed: dict, plan: dict, candidates: list[dict], today: str) -> None:
    caps = all_capabilities(feed)
    areas = {a["id"]: a for a in feed["areas"]}
    feed.setdefault("changes", [])

    for d in plan.get("digest", []):
        i = d.get("i")
        if not isinstance(i, int) or not 0 <= i < len(candidates):
            continue
        c = candidates[i]
        add_digest(feed, c, today,
                   title=d.get("title") or c["title"], summary=d.get("summary", ""),
                   area_ids=[a for a in d.get("areaIds", []) if a in areas],
                   cap_ids=[x for x in d.get("capabilityIds", []) if x in caps])

    for u in plan.get("capabilityUpdates", []):
        cap = caps.get(u.get("id"))
        if not cap:
            continue
        old = cap["status"]
        new = u.get("status") if u.get("status") in STATUSES else old
        if u.get("detail"):
            cap["detail"] = u["detail"].strip()
        known = {e["url"] for e in cap.get("evidence", [])}
        cap.setdefault("evidence", []).extend(e for e in evidence_from(u.get("evidenceItems"), candidates)
                                              if e["url"] not in known)
        cap["status"], cap["lastChanged"] = new, today
        feed["changes"].insert(0, {"date": today, "capabilityId": cap["id"], "title": cap["title"],
                                   "from": old, "to": new, "reason": u.get("reason", "")})

    for n in plan.get("newCapabilities", []):
        area = areas.get(n.get("areaId"))
        cid = n.get("id", "")
        if not area or not cid or cid in caps or n.get("status") not in STATUSES:
            continue
        cap = {"id": cid, "title": n.get("title", cid), "status": n["status"], "detail": n.get("detail", ""),
               "tools": n.get("tools", []), "lastChanged": today,
               "evidence": evidence_from(n.get("evidenceItems"), candidates)}
        area["capabilities"].append(cap)
        caps[cid] = cap
        feed["changes"].insert(0, {"date": today, "capabilityId": cid, "title": cap["title"],
                                   "from": None, "to": cap["status"], "reason": "New capability tracked"})

    if plan.get("summary"):
        feed["summary"] = plan["summary"].strip()


def add_digest(feed, c, today, title, summary, area_ids, cap_ids) -> None:
    item_id = f"{c.get('date') or today}-{slug(title)}"
    if any(d["id"] == item_id or d.get("url") == c["url"] for d in feed["digest"]):
        return
    feed["digest"].append({
        "id": item_id, "date": c.get("date") or today, "kind": c["kind"], "title": title,
        "summary": summary, "url": c["url"], "source": c["source"],
        "areaIds": area_ids or guess_areas(f"{c['title']} {c.get('abstract', '')}"),
        "capabilityIds": cap_ids,
    })


def apply_keywords(feed: dict, candidates: list[dict], today: str) -> None:
    added = 0
    for c in candidates[:12]:
        before = len(feed["digest"])
        add_digest(feed, c, today, title=c["title"], summary=(c.get("abstract") or "")[:280],
                   area_ids=[], cap_ids=[])
        added += len(feed["digest"]) - before
    if added:
        feed["summary"] = (f"{today}: {added} new AI-for-bioinformatics items collected automatically "
                           "(no AI review today, so capability statuses were not changed).")


# ----------------------------------------------------------------------------- main

def main() -> int:
    p = argparse.ArgumentParser()
    p.add_argument("--feed", default="feed/feed.json")
    p.add_argument("--days", type=int, default=2, help="look-back window")
    p.add_argument("--dry-run", action="store_true")
    p.add_argument("--candidates", help="use a JSON file of candidates instead of the network (testing)")
    p.add_argument("--plan", help="use a JSON file as Claude's reply instead of calling the API (testing)")
    args = p.parse_args()

    with open(args.feed, encoding="utf-8") as f:
        feed = json.load(f)
    feed.setdefault("changes", [])

    today = dt.date.today()
    since = today - dt.timedelta(days=args.days)

    if args.candidates:
        with open(args.candidates, encoding="utf-8") as f:
            raw = json.load(f)
    else:
        raw = (safe(fetch_biorxiv, since, today) + safe(fetch_arxiv, since)
               + safe(fetch_pubmed, args.days) + safe(fetch_github_releases, feed["tools"], since))
    known_urls = {d.get("url") for d in feed["digest"]}
    candidates = rank([c for c in raw if c.get("url") not in known_urls])
    print(f"collected {len(raw)} items, {len(candidates)} new candidates")

    if args.plan:
        with open(args.plan, encoding="utf-8") as f:
            plan = json.load(f)
    else:
        plan = ask_claude(feed, candidates, today.isoformat()) if candidates else None

    if plan:
        apply_llm(feed, plan, candidates, today.isoformat())
    else:
        apply_keywords(feed, candidates, today.isoformat())

    feed["digest"].sort(key=lambda d: d.get("date") or "", reverse=True)
    del feed["digest"][MAX_DIGEST:]
    del feed["changes"][MAX_CHANGES:]
    feed["generatedAt"] = dt.datetime.now(dt.timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")

    out = json.dumps(feed, ensure_ascii=False, indent=2) + "\n"
    if args.dry_run:
        print(out[:2000])
    else:
        with open(args.feed, "w", encoding="utf-8") as f:
            f.write(out)
        print(f"wrote {args.feed}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
