#!/usr/bin/env python3
"""Fills the String Catalogs from translation files.

Usage (from the repo root): python3 scripts/l10n-apply.py <dir with el.json es.json es-MX.json it.json fr.json>

Each <lang>.json maps an English key to its translation, or to {"one": ..., "other": ...} (plus "few"/"many"
where the language has them) for a plural key. es-419 gets the es-MX text, so all Latin American Spanish
resolves to it. English plural forms are defined below. Run `xcstringstool sync` first so the catalogs hold
every key in the code."""
import json, sys, os

LANGS = ['el', 'es', 'es-MX', 'it', 'fr']
CATALOGS = ['App/Resources/Localizable.xcstrings',
            'Packages/PodcastKit/Sources/PodcastStore/Resources/Localizable.xcstrings',
            'Packages/PodcastKit/Sources/PodcastPlayback/Resources/Localizable.xcstrings']
INFOPLIST = 'App/Resources/InfoPlist.xcstrings'
EN_ONE = {  # English singular forms of the plural keys
    '%lld episodes': '%lld episode', '%lld minutes': '%lld minute', '%lld shows': '%lld show',
    'Imported %lld shows': 'Imported %lld show', 'Skip back %lld seconds': 'Skip back %lld second',
    'Skip forward %lld seconds': 'Skip forward %lld second', 'Length %lld seconds': 'Length %lld second',
    '%lld already in your library': '%lld already in your library', "%lld couldn't be reached": "%lld couldn't be reached",
    '%lld new': '%lld new',
}

def unit(v): return {'stringUnit': {'state': 'translated', 'value': v}}
def plural(forms): return {'variations': {'plural': {c: unit(s) for c, s in forms.items()}}}

def localization(v):
    return plural(v) if isinstance(v, dict) else unit(v)

src_dir = sys.argv[1]
tr = {l: json.load(open(os.path.join(src_dir, f'{l}.json'))) for l in LANGS}
tr['es-419'] = tr['es-MX']
missing = []
for path in CATALOGS:
    cat = json.load(open(path))
    for key, entry in cat['strings'].items():
        locs = entry.setdefault('localizations', {})
        if key in EN_ONE:
            locs['en'] = plural({'one': EN_ONE[key], 'other': key})
        for lang, table in tr.items():
            if key in table: locs[lang] = localization(table[key])
            else: missing.append((lang, key))
    with open(path, 'w') as f:
        json.dump(cat, f, ensure_ascii=False, indent=2, sort_keys=True); f.write('\n')

# Info.plist: the name under the icon stays "Akroasi" everywhere; the OPML file type is translated.
info = {'sourceLanguage': 'en', 'version': '1.0', 'strings': {}}
for key in ['CFBundleDisplayName', 'CFBundleName']:
    info['strings'][key] = {'comment': 'The app name stays Akroasi in every language', 'extractionState': 'manual',
                            'localizations': {l: unit('Akroasi') for l in ['en'] + list(tr)}}
k = 'OPML subscription list'
info['strings'][k] = {'comment': 'File type name shown in Finder and the Files app', 'extractionState': 'manual',
                      'localizations': {l: unit(tr[l][k]) for l in tr}}
with open(INFOPLIST, 'w') as f:
    json.dump(info, f, ensure_ascii=False, indent=2, sort_keys=True); f.write('\n')

print('missing:', missing if missing else 'none')
sys.exit(1 if missing else 0)
