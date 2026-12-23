#!/usr/bin/env python3
"""Checks the Romanian texts that members see. Run it after taking in an Element release: SENS/Tools/check-romanian.py

It fails when one of our texts in ElementTexts.xcstrings has no counterpart in Element any more or has other placeholders,
and when the app shows a text of Element's that is missing in Romanian or says "dumneavoastră". Those need a text of ours.
"""

import json
import plistlib
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
LOCALIZATIONS = ROOT / "ElementX/Resources/Localizations"
GENERATED = ROOT / "ElementX/Sources/Generated/Strings.swift"
OUR_TEXTS = ROOT / "SENS/Resources/ElementTexts.xcstrings"
SOURCES = ["ElementX/Sources", "NSE", "ShareExtension", "SENS"]

PLACEHOLDER = re.compile(r"%(?:\d+\$)?(?:@|d|lld|s)")
POLITE = re.compile(r"dumneavoastr|\bdvs\b|\b\w+(?:ați|eți|iți)\b", re.IGNORECASE)
# Element's tests use these to see which language is loaded.
IGNORED = {"test_language_identifier", "test_untranslated_default_language_identifier"}


def element_texts(language):
    """Element's texts by key: a list with one text, or with one per plural form."""
    folder = LOCALIZATIONS / f"{language}.lproj"
    strings = (folder / "Localizable.strings").read_text(encoding="utf-8")
    texts = {m[1]: [m[2]] for m in re.finditer(r'^"((?:[^"\\]|\\.)*)"\s*=\s*"((?:[^"\\]|\\.)*)";', strings, re.MULTILINE)}
    for key, entry in plistlib.loads((folder / "Localizable.stringsdict").read_bytes()).items():
        texts[key] = [text for forms in entry.values() if isinstance(forms, dict)
                      for name, text in forms.items() if not name.startswith("NSString")]
    return texts


def our_texts(localization):
    """The texts of one entry in our catalog, with the number filled in where the text depends on one."""
    if "substitutions" not in localization:
        return [localization["stringUnit"]["value"]]
    text = localization["stringUnit"]["value"]
    (name, number), = localization["substitutions"].items()
    placeholder = f"%{number['argNum']}$d"
    return [text.replace(f"%#@{name}@", form["stringUnit"]["value"].replace("%arg", placeholder))
            for form in number["variations"]["plural"].values()]


def placeholders(text):
    # Without a position, a text has a single placeholder, so it's the first one.
    return sorted(re.sub(r"^%(?=[@a-z])", "%1$", found) for found in PLACEHOLDER.findall(text))


def shown_keys():
    """The keys of the texts that the code uses."""
    names = {}
    for name, key in re.findall(r'static (?:var|func) (\w+)[^\n]*\n?[^\n]*?L10n\.tr\("\w+", "([^"]+)"', GENERATED.read_text(encoding="utf-8")):
        names.setdefault(name, set()).add(key)
    used = set()
    for file in (file for folder in SOURCES for file in (ROOT / folder).rglob("*.swift") if "Generated" not in file.parts):
        code = file.read_text(encoding="utf-8")
        used.update(re.findall(r'\bL10n\.tr\("Localizable", "(\w+)"', code))
        for name in re.findall(r"\bL10n\.(?:[A-Z]\w*\.)*(\w+)", code):
            used |= names.get(name, set())
    return used - IGNORED


def main():
    english, romanian = element_texts("en"), element_texts("ro")
    ours = json.loads(OUR_TEXTS.read_text(encoding="utf-8"))["strings"]
    problems = []

    for key, entry in ours.items():
        if key not in english:
            problems.append(f"{key}: Element has no such text any more")
            continue
        for language, localization in entry["localizations"].items():
            for text in our_texts(localization):
                if placeholders(text) != placeholders(english[key][-1]):
                    problems.append(f"{key} ({language}): other placeholders than Element's: {text}")

    for key in sorted(shown_keys()):
        if "ro" in ours.get(key, {}).get("localizations", {}):
            continue
        if key not in romanian:
            problems.append(f"{key}: not in Romanian: {english[key][-1]}")
        elif any(POLITE.search(text) for text in romanian[key]):
            problems.append(f"{key}: too formal: {romanian[key][-1]}")

    print("\n".join(problems) if problems else f"{len(ours)} texts of ours, all fine.")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
