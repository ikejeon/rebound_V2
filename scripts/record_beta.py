#!/usr/bin/env python3
"""Record private-beta photographs and reviewed cases for evaluate_beta.py."""

import argparse
from datetime import datetime, timedelta
import hashlib
import json
import os
from pathlib import Path
import shutil
import sys
from time import monotonic
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen

EVAL = Path(__file__).resolve().parents[1] / "eval"
LOCAL_API = "http://127.0.0.1:8087/api/v1"


class RecordError(Exception):
    """Nothing was recorded, for a reason the person running the tool can act on."""


class Rejected(RecordError):
    """The API refused the input itself."""


class Api:
    def __init__(self, base, key=None):
        self.base = base.rstrip("/")
        self.headers = {"Content-Type": "application/json"}
        if key:
            self.headers["Authorization"] = f"Bearer {key}"

    def post(self, path, body):
        """Return the decoded response and how long it took in milliseconds."""
        request = Request(self.base + path, json.dumps(body).encode(), self.headers)
        started = monotonic()
        try:
            with urlopen(request, timeout=70) as response:
                content = response.read()
        except HTTPError as error:
            with error:
                raise self.failure(error) from error
        except (URLError, TimeoutError) as error:
            raise RecordError(f"Could not reach {self.base}: {error}") from error
        return json.loads(content), round((monotonic() - started) * 1000)

    @staticmethod
    def failure(error):
        try:
            message = json.loads(error.read())["message"]
        except (ValueError, KeyError, TypeError):
            message = error.reason
        if error.code == 400:
            return Rejected(message)
        if error.code == 401:
            return RecordError("Set REBOUND_BETA_KEY to a valid beta access key.")
        wait = error.headers.get("Retry-After")
        return RecordError(f"HTTP {error.code}: {message}"
                           + (f" Retry after {wait} seconds." if wait else ""))


def digest(content):
    return hashlib.sha256(content).hexdigest()[:16]


def ledger(directory):
    return directory / "private-beta.jsonl"


def refuse_repeat(directory, record_id):
    path = ledger(directory)
    lines = path.read_text(encoding="utf-8").splitlines() if path.exists() else []
    if any(json.loads(line)["id"] == record_id for line in lines if line.strip()):
        raise RecordError(f"{record_id} is already in {path}")


def append(directory, record):
    path = ledger(directory)
    unfinished = path.exists() and path.read_bytes()[-1:] not in (b"", b"\n")
    with path.open("a", encoding="utf-8") as output:
        output.write(("\n" if unfinished else "") + json.dumps(record) + "\n")
    print(f"Recorded {record['kind']} {record['id']} in {path}")


def label_tokens(api, text):
    """Split a label exactly as the app's own requests are split."""
    formula, _ = api.post("/formulas/resolve", {
        "ingredientsText": text, "category": "unknown", "useType": "unknown",
        "confirmed": False, "market": "US"})
    return [token["raw"] for token in formula["ingredients"]]


def ocr_tokens(api, text):
    """A label the app cannot use counts as nothing recognized; skipping it would inflate recall."""
    if not text.strip():
        return []
    try:
        return label_tokens(api, text)
    except Rejected as error:
        print(f"The API cannot split this OCR text ({error}). Recording no recognized ingredients.")
        return []


def record_photo(api, directory, image, label, readable, truth="", ocr=""):
    content = image.read_bytes()
    record = {"kind": "photo", "id": digest(content), "labelId": label, "consented": True,
              "readable": readable, "truthTokens": [], "ocrTokens": []}
    refuse_repeat(directory, record["id"])
    if readable:
        record["truthTokens"] = label_tokens(api, truth)
        record["ocrTokens"] = ocr_tokens(api, ocr)
    photos = directory / "photos"
    photos.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(image, photos / (record["id"] + image.suffix.lower()))
    append(directory, record)


def complete(explanation):
    """Whether this call wrote an explanation from current research."""
    return explanation["explanationId"] is not None and explanation["reason"] is None


def researched_now(explanation, elapsed):
    """Whether a source was fetched during the call, judged by the server's clock alone."""
    started = (datetime.fromisoformat(explanation["generatedAt"])
               - timedelta(milliseconds=elapsed))
    return any(datetime.fromisoformat(source["retrievedAt"]) >= started
               for source in explanation["sources"])


def warm_latency(api, request, revision):
    try:
        repeat, elapsed = api.post("/assessments/explanation", request)
    except RecordError as error:
        print(f"No warm time recorded: {error}")
        return {}
    if not complete(repeat) or repeat["knowledgeRevision"] != revision:
        print("No warm time recorded: the repeat call did not reuse the same research.")
        return {}
    return {"warm": elapsed}


def run_case(api, directory, path, warm=False):
    """Send one case to the API and write a sheet with every judgment left empty."""
    case = json.loads(path.read_text(encoding="utf-8"))
    expected, assessment = case.get("expectedAvoidanceConflict"), case.get("assessment")
    if not isinstance(expected, bool) or not isinstance(assessment, dict):
        raise RecordError("A case needs expectedAvoidanceConflict (true or false) and assessment")
    case_id = digest(json.dumps(assessment, sort_keys=True).encode())
    refuse_repeat(directory, case_id)
    sheet = directory / "private" / f"{case_id}.json"
    if sheet.exists():
        raise RecordError(f"This case already has a review sheet: {sheet}")

    basic, basic_time = api.post("/assessments", assessment)
    request = {"assessment": assessment}
    explanation, elapsed = api.post("/assessments/explanation", request)
    if explanation["status"] == "unavailable":
        raise RecordError(f"There is no explanation to review: {explanation['summary']}")

    latency = {"basic": basic_time}
    if complete(explanation) and researched_now(explanation, elapsed):
        latency["cold"] = elapsed
    else:
        print("No cold time recorded: this call did not fetch new sources.")

    claims = [{"text": claim["text"], "sourceIds": claim["sourceIds"]}
              for claim in explanation["claims"]]
    if explanation["explanationId"] is not None:
        claims.insert(0, {"text": explanation["summary"],
                          "sourceIds": explanation["summarySourceIds"]})
    observed = bool(explanation["conflicts"]) or any(
        finding["kind"] == "avoidance_conflict" for finding in basic["findings"])
    record = {
        "kind": "case", "id": case_id, "reviewer": None, "independentReview": None,
        "availableSourceIds": [source["id"] for source in explanation["sources"]],
        "claims": [claim | {"supported": None, "consequential": None} for claim in claims],
        "expectedAvoidanceConflict": expected, "observedAvoidanceConflict": observed,
        "uncovered": explanation["uncovered"], "uncertaintyVisible": None, "latencyMs": latency,
    }
    sheet.parent.mkdir(parents=True, exist_ok=True)
    content = {"assessment": assessment, "explanation": explanation, "record": record}
    save(sheet, content)  # The repeat call must not be able to lose a paid explanation.
    if warm:
        latency |= warm_latency(api, request, explanation["knowledgeRevision"])
        save(sheet, content)
    print(f"Ready for review: {sheet}")
    return sheet


def save(path, sheet):
    path.write_text(json.dumps(sheet, indent=2) + "\n", encoding="utf-8")


def yes(question):
    while True:
        answer = input(f"{question} [y/n] ").strip().lower()
        if answer in ("y", "yes", "n", "no"):
            return answer.startswith("y")


def review(directory, path):
    """Ask for each missing judgment, saving as it goes, then record the case."""
    sheet = json.loads(path.read_text(encoding="utf-8"))
    record = sheet["record"]
    refuse_repeat(directory, record["id"])

    def answer(target, field, question):
        if not isinstance(target[field], bool):
            target[field] = yes(question)
            save(path, sheet)

    if not record["reviewer"] or record["independentReview"] is not True:
        reviewer = input("Reviewer initials: ").strip()
        if not reviewer or not yes("Are you independent of the people who built Rebound "
                                   "and prepared this case?"):
            raise RecordError("Every case needs a named, independent reviewer")
        record |= {"reviewer": reviewer, "independentReview": True}
        save(path, sheet)

    formula, profile = sheet["assessment"]["formula"], sheet["assessment"].get("profile")
    print(f"\nFormula: {formula.get('ingredientsText') or formula.get('formulaId')}")
    print(f"Profile: {json.dumps(profile)}")
    sources = {source["id"]: source for source in sheet["explanation"]["sources"]}
    for number, claim in enumerate(record["claims"], 1):
        print(f"\nClaim {number} of {len(record['claims'])}: {claim['text']}")
        for source_id in claim["sourceIds"]:
            source = sources.get(source_id)
            print(f"  {source['title']}\n  {source['url']}\n  {source['excerpt']}" if source
                  else f"  Unknown source {source_id}")
        answer(claim, "supported", "After opening the cited page: does it support this claim?")
        answer(claim, "consequential", "Does the claim concern safety, treatment, suitability "
                                       "or an avoidance conflict?")
    if record["uncovered"]:
        print(f"\nIngredients without sources: {', '.join(record['uncovered'])}")
        answer(record, "uncertaintyVisible",
               "With this case open in the app: does the result say their coverage is limited?")
    else:
        record.pop("uncertaintyVisible", None)
    append(directory, record)


def text_file(name):
    return Path(name).read_text(encoding="utf-8-sig")


def parse(arguments):
    parser = argparse.ArgumentParser(
        description=__doc__, epilog="Set REBOUND_BETA_KEY when the API requires a beta access key.")
    parser.add_argument("--api", default=LOCAL_API, help=f"API address (default {LOCAL_API})")
    parser.add_argument("--eval-dir", type=Path, default=EVAL, help=argparse.SUPPRESS)
    commands = parser.add_subparsers(dest="command", required=True)

    photo = commands.add_parser("photo", help="record one photograph and its ingredients")
    photo.add_argument("image", type=Path)
    photo.add_argument("--label", required=True, help="opaque ID shared by photos of one label")
    photo.add_argument("--consented", action="store_true", required=True,
                       help="the tester agreed to this use of the photograph")
    legible = photo.add_mutually_exclusive_group(required=True)
    legible.add_argument("--readable", action="store_true",
                         help="a person can read the whole ingredient list in the photograph")
    legible.add_argument("--unreadable", action="store_true")
    photo.add_argument("--truth", type=text_file, help="file with the ingredients a person typed")
    photo.add_argument("--ocr", type=text_file, help="file with the app's text before correction")

    run = commands.add_parser("run", help="send one case to the API and write its review sheet")
    run.add_argument("case", type=Path)
    run.add_argument("--warm", action="store_true", help="repeat the call to time cached research")

    commands.add_parser("review", help="answer a review sheet and record the case").add_argument(
        "sheet", type=Path)
    options = parser.parse_args(arguments)
    if options.command == "photo" and options.readable and None in (options.truth, options.ocr):
        parser.error("a readable photograph needs --truth and --ocr")
    return options


def main(arguments=None):
    options = parse(arguments)
    api = Api(options.api, os.environ.get("REBOUND_BETA_KEY"))
    try:
        if options.command == "photo":
            record_photo(api, options.eval_dir, options.image, options.label,
                         options.readable, options.truth, options.ocr)
        elif options.command == "run":
            run_case(api, options.eval_dir, options.case, options.warm)
        else:
            review(options.eval_dir, options.sheet)
    except (EOFError, KeyboardInterrupt):
        return "\nStopped." + (" Answers so far are saved; run the same command to continue."
                               if options.command == "review" else "")
    except (RecordError, OSError, ValueError) as error:
        return f"Not recorded: {error}"
    return 0


if __name__ == "__main__":
    sys.exit(main())
