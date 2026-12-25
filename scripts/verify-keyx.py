#!/usr/bin/env python3
"""Check .keyx packages without using SwiftSlides to read them.

Files given as arguments are checked as they are. --schema-dir validates every
JSON file against Apple's published Keynote Interchange Format schemas, which
are not bundled. Keys that the schemas do not name are errors.
"""
import argparse
import json
import re
import struct
import sys
import zipfile
from pathlib import Path


class Schemas:
    """The subset of JSON Schema 2020-12 that the published schemas use."""
    KNOWN = {'type', '$ref', 'const', 'default', 'properties', 'pattern', 'required', 'oneOf', 'items', 'minimum', 'maximum',
             'minItems', 'maxItems', '$comment', '$id', '$schema', 'x-presence', 'description', 'title', 'enum'}
    TYPES = {'object': dict, 'array': list, 'string': str, 'boolean': bool, 'null': type(None)}

    def __init__(self, directory):
        found = list(Path(directory).rglob('Presentation.schema.json'))
        assert len(found) == 1, 'Presentation.schema.json not found'
        self.directory, self.loaded = found[0].parent, {}

    def load(self, name):
        if name not in self.loaded:
            self.loaded[name] = json.loads((self.directory / name).read_text())
        return self.loaded[name]

    def errors(self, value, schema, path='$'):
        unknown = schema.keys() - self.KNOWN
        assert not unknown, 'unsupported schema keyword: %s' % unknown
        if '$ref' in schema:
            yield from self.errors(value, self.load(schema['$ref']), path)
            return
        if 'oneOf' in schema:
            results = [list(self.errors(value, option, path)) for option in schema['oneOf']]
            matches = sum(not r for r in results)
            if matches != 1:
                # Report the branch that got furthest.
                detail = max((r for r in results if r), key=lambda r: max(len(e.split(': ')[0]) for e in r), default=['%s: matches %d alternatives' % (path, matches)])
                yield from detail[:3]
            return
        kind = schema.get('type')
        if kind == 'number' or kind == 'integer':
            if isinstance(value, bool) or not isinstance(value, (int, float)) or kind == 'integer' and value != int(value):
                yield '%s: expected %s, found %r' % (path, kind, value)
                return
            if 'minimum' in schema and value < schema['minimum'] or 'maximum' in schema and value > schema['maximum']:
                yield '%s: %r is out of range' % (path, value)
        elif kind and not isinstance(value, self.TYPES[kind]):
            yield '%s: expected %s, found %.60r' % (path, kind, value)
            return
        if 'const' in schema and value != schema['const']:
            yield '%s: expected %r, found %.60r' % (path, schema['const'], value)
        if 'enum' in schema and value not in schema['enum']:
            yield '%s: unexpected %.60r' % (path, value)
        if 'pattern' in schema and not re.search(schema['pattern'], value):
            yield '%s: %r does not match %s' % (path, value, schema['pattern'])
        if isinstance(value, list):
            if not schema.get('minItems', 0) <= len(value) <= schema.get('maxItems', len(value)):
                yield '%s: %d items' % (path, len(value))
            for i, item in enumerate(value):
                if 'items' in schema:
                    yield from self.errors(item, schema['items'], '%s[%d]' % (path, i))
        if isinstance(value, dict) and (kind == 'object' or 'properties' in schema):
            for name in schema.get('required', []):
                if name not in value:
                    yield '%s: %s is missing' % (path, name)
            for name, item in value.items():
                if name in schema.get('properties', {}):
                    yield from self.errors(item, schema['properties'][name], '%s.%s' % (path, name))
                else:
                    yield '%s.%s: unknown key' % (path, name)


def walk(value):
    yield value
    for item in value.values() if isinstance(value, dict) else value if isinstance(value, list) else []:
        yield from walk(item)


def objects(items):
    """Every canvas object as (kind, value, siblings)."""
    for item in items:
        assert len(item) == 1, item.keys()
        (kind, value), = item.items()
        if kind == 'chart':
            assert len(value) == 1, value.keys()
            value, = value.values()
        yield kind, value, items
        if kind == 'group':
            yield from objects(value['children'])


def frames(data):
    """How many frames an image has, or None when it is not a supported image."""
    if data.startswith(b'\x89PNG\r\n\x1a\n'):
        at = 8
        while at + 8 <= len(data):
            length, name = struct.unpack('>I4s', data[at:at + 8])
            if name in (b'acTL', b'IDAT'):
                return 2 if name == b'acTL' else 1
            at += length + 12
        return None
    if data.startswith((b'GIF87a', b'GIF89a')):
        return data.count(b'\x21\xf9\x04') or 1
    return 1 if data.startswith((b'\xff\xd8\xff', b'BM', b'II*\0', b'MM\0*')) else None


PATH = re.compile(r'M-?[\d.]+,-?[\d.]+( ([ML] -?[\d.]+,-?[\d.]+|C( -?[\d.]+,-?[\d.]+){3}|Z))*'.replace('M-', 'M -', 1))


def check(path, schemas=None):
    """Rules of the format that a schema can't express. Returns main.json."""
    with zipfile.ZipFile(path) as archive:
        assert archive.testzip() is None
        names = archive.namelist()
        assert len(names) == len(set(names))
        parts = {name: archive.read(name) for name in names}
    main = json.loads(parts['main.json'])
    assert json.loads(parts['manifest.json']) == {'package_version': '1.0'}
    assert json.loads(parts['presets.json']) == []
    media = {n[5:]: d for n, d in parts.items() if n.startswith('Data/')}
    assert names == ['main.json'] + sorted(set(names) - {'main.json'}) and not any('/' in n for n in media)
    if schemas:
        errors = list(schemas.errors(main, schemas.load('Presentation.schema.json')))
        assert not errors, '%s: %d errors\n  %s' % (path, len(errors), '\n  '.join(errors[:12]))
    layouts = {l['identifier']: l for l in main['theme']['slide_layouts']}
    assert len(layouts) == len(main['theme']['slide_layouts']) == len({l['name'] for l in layouts.values()})
    slides = {s['identifier'] for s in main['slides']}
    assert len(slides) == len(main['slides']) and {s['layout'] for s in main['slides']} == set(layouts)

    identifiers, used = [], set()
    for page in list(layouts.values()) + main['slides']:
        roles = [i['placeholder_info']['defined']['kind'] for i in page['contents'] if 'placeholder_info' in i]
        assert len(roles) == len(set(roles)), 'a placeholder kind appears twice'
        # A slide lists every placeholder of its layout, so that none appears by itself.
        if 'layout' in page:
            expected = [i['placeholder_info']['defined']['kind'] for i in layouts[page['layout']]['contents'] if 'placeholder_info' in i]
            assert set(roles) == set(expected), (roles, expected)
        fixed = {next(iter(i['object'].values()))['identifier'] for i in page['contents'] if 'placeholder_info' in i}
        for kind, value, siblings in objects([i['object'] for i in page['contents']]):
            identifiers.append(value['identifier'])
            if kind == 'connectionLine':
                allowed = {v['identifier']: k for s in siblings for k, v in s.items()}
                for end in (value['tail'], value['head']):
                    target = end.get('anchor', {}).get('object_id')
                    if target:
                        assert allowed.get(target) not in (None, 'connectionLine', 'group', 'audio') and target not in fixed, target
            if kind == 'table':
                rows, columns = [r['row_identifier'] for r in value['content']], [c['column_identifier'] for c in value['column_headers']]
                assert len(set(rows)) == value['number_of_rows'] == len(rows) and len(set(columns)) == value['number_of_columns'] == len(columns)
                assert all(len(r['cells']) == len(columns) and r['row_height'] > 0 for r in value['content']) and all(c['column_width'] > 0 for c in value['column_headers'])
                for merge in value['merges']:
                    m = merge['row_column_id_range']
                    assert rows.index(m['top_left_row_identifier']) <= rows.index(m['bottom_right_row_identifier'])
                    assert columns.index(m['top_left_column_identifier']) <= columns.index(m['bottom_right_column_identifier'])
                # Both cells beside an edge give it the same line.
                cells = [[c['strokes'] for c in r['cells']] for r in value['content']]
                for r in range(len(rows)):
                    for c in range(len(columns)):
                        assert c + 1 == len(columns) or cells[r][c]['right'] == cells[r][c + 1]['left']
                        assert r + 1 == len(rows) or cells[r][c]['bottom'] == cells[r + 1][c]['top']
            if kind == 'image':
                assert frames(media[value['resource']['indirect']['identifier']]) == 1, 'an image needs exactly one frame'
        for value in walk(page):
            if not isinstance(value, dict):
                continue
            if set(value) == {'indirect'}:
                assert value['indirect']['identifier'] == value['indirect']['filename'] and '.' in value['indirect']['filename']
                used.add(value['indirect']['identifier'])
            if 'slide_jump' in value:
                assert value['slide_jump']['by_identifier'] in slides
            if set(value) == {'url'}:
                assert not re.search(r'\s', value['url']) and not value['url'].lower().startswith('file:')
            if set(value) == {'bezier'}:
                assert PATH.fullmatch(value['bezier']['path']), value['bezier']['path'][:80]
            if 'stops' in value:
                fractions = [s['fraction'] for s in value['stops']]
                assert len(fractions) >= 2 and fractions == sorted(fractions)
            if 'paragraphs' in value:
                assert [p['break_type'] for p in value['paragraphs']] == ['para'] * (len(value['paragraphs']) - 1) + ['none']
            if 'chart_data_source' in value:
                by_rows = value['plot_direction'] == 'rows_as_series'
                assert len({len(r['values']) for r in value['rows']}) <= 1 and len(value['row_labels']) == len(value['rows'])
                assert all(len(r['values']) == len(value['column_labels']) for r in value['rows']), by_rows
    assert len(identifiers) == len(set(identifiers)), 'identifiers must be unique in the document'
    assert used == set(media), 'resources and references differ: %s' % (used ^ set(media))
    for slide in main['slides']:
        assert not any(isinstance(v, dict) and ('inline_object' in v or 'hyperlink' in v) for v in walk(slide.get('note', {})))
    return main


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('files', nargs='*', type=Path)
    parser.add_argument('--schema-dir', type=Path)
    options = parser.parse_args()
    schemas = Schemas(options.schema_dir) if options.schema_dir else None
    failed = False
    for file in options.files:
        try:
            main = check(file, schemas)
            print('%s: %d slides%s' % (file.name, len(main['slides']), ', valid against the schemas' if schemas else ''))
        except (AssertionError, KeyError, ValueError) as error:
            failed = True
            print('%s: %s: %s' % (file.name, type(error).__name__, error))
    sys.exit(failed)
