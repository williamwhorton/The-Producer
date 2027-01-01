"""Offline shape checks for the intervention concept worksheet."""

import json
import re
import unittest
from pathlib import Path


HERE = Path(__file__).resolve().parent
TEXT_FIELDS = {
    "name", "description", "apparent_origin", "staged_cause", "eligibility",
    "assets", "capabilities", "provenance", "uncertainties",
}
CHOICES = {
    "placement": {"fixture", "portable", "site"},
    "activation": {"remote", "world-contact", "discovery"},
    "status": {"candidate", "approved", "implemented"},
}
FIELDS = TEXT_FIELDS | CHOICES.keys() | {
    "schema_version", "id", "phenomenon", "initial", "nightly", "lifecycle",
    "relative_resources",
}
RELATIVE_LEVELS = {"low", "medium", "high", "unrated", "not-applicable"}


def validate(record, seen_ids):
    """Check one version 1 record and reserve its ID on success."""
    if not isinstance(record, dict) or record.keys() != FIELDS:
        raise ValueError("record must have exactly the version 1 fields")
    if type(record["schema_version"]) is not int or record["schema_version"] != 1:
        raise ValueError("schema_version must be 1")
    concept_id = record["id"]
    if not isinstance(concept_id, str) or not re.fullmatch(r"[a-z0-9]+(?:-[a-z0-9]+)*", concept_id):
        raise ValueError("id must be lowercase kebab-case")
    if concept_id in seen_ids:
        raise ValueError(f"duplicate id: {concept_id}")

    def text(value, field):
        if not isinstance(value, str) or not value.strip():
            raise ValueError(f"{field} must be nonempty text")

    def choice(value, allowed, field):
        if not isinstance(value, str) or value not in allowed:
            raise ValueError(f"{field} must be one of {', '.join(sorted(allowed))}")

    def fields(name, expected):
        value = record[name]
        if not isinstance(value, dict) or value.keys() != expected:
            raise ValueError(f"{name} must have fields {', '.join(sorted(expected))}")
        return value

    for field in sorted(TEXT_FIELDS):
        text(record[field], field)
    for field, allowed in CHOICES.items():
        choice(record[field], allowed, field)
    if record["initial"] is None and record["nightly"] is None:
        raise ValueError("at least one preparation phase must be eligible")
    for phase in ("initial", "nightly"):
        if record[phase] is not None:
            text(record[phase], phase)

    phenomenon = fields("phenomenon", {"sense", "cue"})
    choice(
        phenomenon["sense"], {"sound", "sight", "temperature", "mixed"}, "phenomenon.sense"
    )
    text(phenomenon["cue"], "phenomenon.cue")
    lifecycle = fields("lifecycle", {"kind", "notes"})
    choice(
        lifecycle["kind"],
        {"one-shot", "limited", "repeatable", "adjustable", "reusable"},
        "lifecycle.kind",
    )
    text(lifecycle["notes"], "lifecycle.notes")
    resources = fields("relative_resources", {"effort", "rarity", "bulk"})
    for field, value in resources.items():
        choice(value, RELATIVE_LEVELS, f"relative_resources.{field}")

    seen_ids.add(concept_id)


def validate_batch(path):
    seen = set()
    for line_no, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        try:
            validate(json.loads(line), seen)
        except ValueError as exc:
            raise ValueError(f"{path}:{line_no}: {exc}") from exc
    if not seen:
        raise ValueError(f"{path}: empty batch")
    return seen


class CatalogueTests(unittest.TestCase):
    def setUp(self):
        self.template = json.loads((HERE / "candidate-template.json").read_text(encoding="utf-8"))

    def test_template(self):
        validate(self.template, set())
        self.assertEqual(self.template["status"], "candidate")

    def test_examples(self):
        self.assertEqual(len(validate_batch(HERE / "examples.jsonl")), 14)

    def test_duplicate_ids(self):
        seen = set()
        validate(self.template, seen)
        with self.assertRaisesRegex(ValueError, "duplicate id"):
            validate(self.template, seen)

    def test_invalid_records(self):
        cases = (
            ({"schema_version": True}, "schema_version"),
            ({"target": "private trait"}, "exactly"),
            ({"initial": None, "nightly": None}, "preparation phase"),
            ({"lifecycle": {"kind": "consumed", "notes": "Example"}}, "lifecycle.kind"),
            (
                {"relative_resources": {"effort": 2, "rarity": "low", "bulk": "low"}},
                "relative_resources.effort",
            ),
        )
        for changes, message in cases:
            with self.subTest(changes=changes), self.assertRaisesRegex(ValueError, message):
                validate(self.template | changes, set())
