"""Reads the live app's saved dashboard layout (widget kinds, sizes and saved positions only).

  layout.py list                  print every page's widgets
  layout.py check Settings.swift  fail if a placed widget's kind is missing from WidgetKind
"""
import json
import plistlib
import re
import subprocess
import sys

DOMAIN = 'pro.seol.EdgeCompanion'


def pages():
    raw = subprocess.run(['defaults', 'export', DOMAIN, '-'], capture_output=True, check=True).stdout
    data = plistlib.loads(raw).get('settings.v1')
    return json.loads(data).get('pages', []) if data else []


def known_kinds(path):
    text = open(path, encoding='utf-8').read()
    body = re.search(r'enum WidgetKind\b.*?\{(.*?)\n  var id\b', text, re.S)
    if not body:
        sys.exit(f'could not find WidgetKind in {path}')
    lines = re.findall(r'^\s*case ([^/\n]+)', body.group(1), re.M)
    return {name.strip() for line in lines for name in line.split(',')}


def describe(slot):
    spot = slot.get('spot')
    place = f" at {spot['column']},{spot['row']}" if spot else ''
    return f"{slot['kind']} {json.dumps(slot.get('size'))}{place}"


command = sys.argv[1] if len(sys.argv) > 1 else ''
if command == 'list':
    for number, page in enumerate(pages(), 1):
        print(f'page {number}:', ', '.join(describe(s) for s in page['slots']))
elif command == 'check' and len(sys.argv) == 3:
    known = known_kinds(sys.argv[2])
    placed = {s['kind'] for page in pages() for s in page['slots']}
    missing = sorted(placed - known)
    if missing:
        sys.exit('this build would drop placed widgets: ' + ', '.join(missing))
    print(f'all {len(placed)} placed widget kinds are in this build')
else:
    sys.exit(__doc__)
