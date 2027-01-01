"""Build the offline public holiday catalog. Only required to refresh the data."""
import json
from collections import defaultdict
from importlib.metadata import distribution
from pathlib import Path

import holidays

SCRIPTS = Path(__file__).resolve().parent
OUTPUT = SCRIPTS.parent / "Sources" / "WalnutCalendar" / "Resources"
FIRST, LAST = 2021, 2032
VERSION = "0.111"
if holidays.__version__ != VERSION:
    raise SystemExit(f"Install holidays=={VERSION} in a virtual environment first.")

lines = (SCRIPTS / "holiday-translations.txt").read_text(encoding="utf8").splitlines()
languages = lines[0].removeprefix("# ").split("|")
translations = {}
for line in lines[1:]:
    key, *values = line.split("|")
    # Short rows supply only the two Chinese variants.
    target = languages[1:3] if len(values) == 2 else languages[1:]
    translations[key] = dict(zip(target, values, strict=True))


def translate(title, language):
    result = []
    for part in title.split("; "):
        name = part.removesuffix(" (observed)").removesuffix(" (in lieu)").removeprefix("Alternative holiday for ")
        if language not in translations.get(name, {}):
            return title
        suffix = translations["(observed)"][language] if name != part else ""
        result.append(translations[name][language] + suffix)
    return "; ".join(result)


def load(code, language):
    # Generate adjacent years as well, for substitutions spanning New Year.
    return holidays.country_holidays(code, language=language, observed=True,
                                     years=range(FIRST - 1, LAST + 2), expand=False)


def entries(code):
    english = load(code, "en_US")
    variants = {}
    for name in english.supported_languages:
        lang = name.split("_")[0]
        if lang == "zh":
            lang = "zh-Hans" if name == "zh_CN" else "zh-Hant"
        if lang in languages[1:]:
            variants[lang] = load(code, name)
    # Group repeated names across years. Keep different holidays on the same
    # day together because translated names can sort in a different order.
    groups = defaultdict(list)
    for day, title in sorted(english.items()):
        if not FIRST <= day.year <= LAST:
            continue
        titles = {"en": title}
        for lang in languages[1:]:
            localized = variants.get(lang, {}).get(day) or translate(title, lang)
            if localized != title:
                titles[lang] = localized
        groups[tuple(titles.items())].append(day.year * 10000 + day.month * 100 + day.day)
    return [{"names": dict(names), "days": days} for names, days in groups.items()]


catalog = {}
for region in sorted(holidays.list_supported_countries(include_aliases=False)):
    # Mainland China has its own festival and make-up workday rules in DayNotes.
    if region != "CN" and (rows := entries(region)):
        catalog[region] = rows

license_file = next(p for p in distribution("holidays").files if p.name == "LICENSE")
(OUTPUT / "Holidays-LICENSE.txt").write_text(
    f"Generated with https://pypi.org/project/holidays/{VERSION}/\n\n"
    + license_file.read_text(encoding="utf8"), encoding="utf8")
with (OUTPUT / "PublicHolidays.json").open("w", encoding="utf8") as out:
    out.write("{\n")
    for index, (region, rows) in enumerate(catalog.items()):
        if index:
            out.write(",\n")
        out.write(f'"{region}":[\n')
        out.write(",\n".join(json.dumps(row, ensure_ascii=False, separators=(",", ":")) for row in rows))
        out.write("\n]")
    out.write("\n}\n")
print(f"{len(catalog)} regions, {FIRST}–{LAST}")
