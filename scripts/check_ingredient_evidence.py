#!/usr/bin/env python3
"""Checks the ingredient claims that wait for review in review-queue/ingredients.

Usage: check_ingredient_evidence.py [--online] [file ...]

Without --online it checks the form of the files. With it, it also opens every
source and looks for the quoted passage. review-queue/README.md explains the
files.

The exit code is 1 when a claim fails, and 2 when the only trouble is a source
that could not be opened, which says nothing about its claim.
"""

import html
import json
import re
import subprocess
import sys
import threading
import time
from concurrent.futures import ThreadPoolExecutor
from functools import lru_cache
from http.client import HTTPException
from pathlib import Path
from urllib.error import HTTPError
from urllib.parse import urlencode, urlsplit
from urllib.request import Request, urlopen

ROOT = Path(__file__).resolve().parent.parent
QUEUE = ROOT / "review-queue" / "ingredients"
PACK = ROOT / "reviewed-data" / "identity-2026-12-23.json"
PAPERS = "https://www.ebi.ac.uk/europepmc/webservices/rest/search?"
FULL_TEXTS = "https://eutils.ncbi.nlm.nih.gov/entrez/eutils/efetch.fcgi?db=pmc&id="
KINDS = {"effect", "role", "caution"}
EVIDENCE_TYPES = {
    "systematic_review", "review", "human_trial", "human_study",
    "animal_study", "lab_study", "product_survey", "safety_assessment",
    "official",
}  # fmt: skip
OFFICIAL_HOSTS = (".gov", ".europa.eu", "www.cir-safety.org")
INGREDIENT_KEYS = {"rank", "id", "name", "labels", "claims", "gap"}
CLAIM_KEYS = {
    "status", "kind", "text", "evidenceType", "conditions", "source",
    "passage", "checkedAt",
}  # fmt: skip
SOURCE_KEYS = {"title", "publisher", "year", "url", "pmid", "pmcid"}
NCBI_TURN = threading.Lock()
UNOPENED = "could not open"
CONNECTION = (OSError, HTTPException)  # What can go wrong with one.
LONGEST_WAIT = 60  # Seconds.


def problems(entry: dict, known: set[str]) -> list[str]:
    """What is wrong with the form of one ingredient."""
    found = [f"unexpected {key}" for key in entry.keys() - INGREDIENT_KEYS]
    if entry["id"] not in known:
        found.append("not in the identity pack")
    if not entry["claims"] and not entry.get("gap"):
        found.append("neither claims nor a gap")
    for number, claim in enumerate(entry["claims"], 1):
        source = claim["source"]
        host = urlsplit(source["url"]).hostname or ""
        checks = {
            "unexpected keys": not (
                claim.keys() - CLAIM_KEYS or source.keys() - SOURCE_KEYS
            ),
            "not pending review": claim["status"] == "pending_review",
            "unknown kind": claim["kind"] in KINDS,
            "unknown evidence type": claim["evidenceType"] in EVIDENCE_TYPES,
            "text missing or too long": 0 < len(claim["text"]) <= 260,
            "passage missing or too long": 0 < len(claim["passage"].split()) <= 40,
            "no title": bool(source["title"]),
            "neither a paper nor an official or panel page": "pmid" in source
            or host.endswith(OFFICIAL_HOSTS),
        }
        found += [f"claim {number}: {name}" for name, ok in checks.items() if not ok]
    return found


def machine_address(url: str) -> str:
    """Where a program can read a page of law that people open at [url]."""
    if match := re.search(r"eur-lex\.europa\.eu/.*CELEX:([\w-]+)", url):
        return f"http://publications.europa.eu/resource/celex/{match[1]}"
    if match := re.search(r"ecfr\.gov/on/([\d-]+)/title-(\d+)/part-(\d+)", url):
        date, title, part = match.groups()
        api = "https://www.ecfr.gov/api/renderer/v1/content/enhanced"
        return f"{api}/{date}/title-{title}?part={part}"
    return url


def wait_after(error: Exception, attempt: int) -> int:
    """Seconds until the next try: what the server asks for, or a bit more each time."""
    asked = error.headers.get("Retry-After", "") if isinstance(error, HTTPError) else ""
    return int(asked) if asked.isdecimal() else 2 + 3 * attempt


@lru_cache(maxsize=None)  # Several claims can cite one source.
def fetch(url: str) -> bytes:
    url = machine_address(url)
    headers = {"User-Agent": "Mozilla/5.0", "Accept-Language": "en"}
    if "publications.europa.eu" in url:
        headers |= {"Accept": "application/xhtml+xml", "Accept-Language": "eng"}
    if url.startswith(FULL_TEXTS):
        with NCBI_TURN:  # It allows three requests a second.
            time.sleep(0.35)
    for attempt in range(4):
        try:
            with urlopen(Request(url, headers=headers), timeout=20) as response:
                return response.read()
        except CONNECTION as error:
            refused = getattr(error, "code", None) in (400, 401, 403, 404, 410)
            wait = wait_after(error, attempt)
            if attempt == 3 or refused or wait > LONGEST_WAIT:
                raise
        time.sleep(wait)
    raise AssertionError


def paper(pmid: str) -> dict:
    query = {"query": f"EXT_ID:{pmid} AND SRC:MED", "format": "json"}
    url = PAPERS + urlencode(query | {"resultType": "core"})
    results = json.loads(fetch(url))["resultList"]["result"]
    if not results:
        raise LookupError(f"PMID {pmid} does not exist")
    return results[0]


def is_retracted(record: dict) -> bool:
    notices = record.get("commentCorrectionList", {}).get("commentCorrection", [])
    marks = [notice.get("type", "") for notice in notices]
    marks += record.get("pubTypeList", {}).get("pubType", [])
    # "Retraction of" marks the notice itself; no claim should cite that either.
    return any("retract" in mark.lower() for mark in marks)


def plain(markup: str) -> str:
    text = re.sub(r"(?is)<(script|style)\b.*?</\1>", " ", markup)
    text = re.sub(r"(?i)</?(p|h\d|li|tr|td|th|div|sec|title|br)\b[^>]*>", " ", text)
    # A tag starts with a letter: "p < 0.05" is not one.
    return html.unescape(re.sub(r"</?[a-zA-Z!?][^>]*>", "", text))


def comparable(text: str) -> str:
    """Letters and digits only: print and spacing differ between copies."""
    return re.sub(r"[\W_]+", "", text.casefold())


def source_text(source: dict) -> str:
    if "pmcid" in source:
        return plain(fetch(FULL_TEXTS + source["pmcid"].removeprefix("PMC")).decode())
    if "pmid" in source:
        return plain(paper(source["pmid"]).get("abstractText", ""))
    body = fetch(source["url"])
    if body.startswith(b"%PDF"):
        command = ["pdftotext", "-layout", "-", "-"]
        body = subprocess.run(command, input=body, capture_output=True, check=True)
        return body.stdout.decode(errors="replace")
    return plain(body.decode(errors="replace"))


def online_problem(claim: dict) -> str | None:
    """Why the source does not back the passage; None when it does."""
    source = claim["source"]
    try:
        if "pmid" in source:
            record = paper(source["pmid"])
            if is_retracted(record):
                return "retracted"
            if comparable(plain(record["title"])) != comparable(source["title"]):
                return "another title"
        if comparable(claim["passage"]) not in comparable(source_text(source)):
            return "passage not in the source"
    except HTTPError as error:
        return "page is gone" if error.code in (404, 410) else f"{UNOPENED}: {error}"
    except (*CONNECTION, KeyError, ValueError, subprocess.SubprocessError) as error:
        return f"{UNOPENED}: {error}"
    except LookupError as error:
        return str(error)
    return None


def main() -> int:
    online = "--online" in sys.argv
    files = [Path(name) for name in sys.argv[1:] if name != "--online"]
    known = {item["id"] for item in json.loads(PACK.read_text())["ingredients"]}
    failed = 0
    unopened = []
    for file in files or sorted(QUEUE.glob("*.json")):
        entries = json.loads(file.read_text())
        found = [(e["name"], p) for e in entries for p in problems(e, known)]
        claims = [(e["name"], claim) for e in entries for claim in e["claims"]]
        if online:
            with ThreadPoolExecutor(6) as pool:
                results = pool.map(online_problem, [claim for _, claim in claims])
                for (name, claim), problem in zip(claims, results):
                    if problem and problem.startswith(UNOPENED):
                        unopened.append((file, name, claim))
                    elif problem:
                        found.append((name, f"{problem}: {claim['text']}"))
        for name, problem in found:
            print(f"{file.name}: {name}: {problem}")
        print(f"{file.name}: {len(entries)} ingredients, {len(claims)} claims")
        failed += len(found)
    closed = 0
    fetch.cache_clear()  # It can hold a busy page that came in place of the source.
    for file, name, claim in unopened:  # Most refusals are brief, so ask once more.
        if problem := online_problem(claim):
            print(f"{file.name}: {name}: {problem}: {claim['text']}")
            closed += problem.startswith(UNOPENED)
            failed += not problem.startswith(UNOPENED)
    if closed:
        print(f"{closed} claims are unchecked because their source could not be opened")
    return 1 if failed else 2 if closed else 0


if __name__ == "__main__":
    sys.exit(main())
