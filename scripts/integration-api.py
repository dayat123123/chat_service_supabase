import copy
import json
import re
import sys
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parent.parent
API = ROOT / 'docs' / 'api'
SPEC_OUT = API / 'integrasi.openapi.yaml'

SCOPES = {
    ('post', '/integration/v1/notify/messages'): 'notify',
    ('post', '/integration/v1/bot/posts'): 'bot_post',
    ('post', '/integration/v1/market/daily-prices'): 'market_data',
    ('get', '/integration/v1/system/health'): 'health_read',
    ('get', '/integration/v1/system/nodes'): 'health_read',
    ('post', '/integration/v1/research'): 'research',
    ('get', '/integration/v1/research/{id}'): 'research',
    ('post', '/integration/v1/research/{id}/documents'): 'research',
}

GUIDES = {
    'notify': 'docs/integration/README.md',
    'bot_post': 'docs/integration/README.md',
    'market_data': 'docs/integration/harga-pasar.md',
    'health_read': 'docs/integration/kesehatan-sistem.md',
    'research': 'docs/integration/riset.md',
}

BOT_PATH = {
    'post': {
        'tags': ['Bot resmi'],
        'operationId': 'botPosts',
        'summary': 'Terbitkan postingan atas nama akun resmi',
        'description': (
            'Untuk sistem otomatis (berita pasar, aksi korporasi) yang memposting atas nama satu akun resmi yang '
            'dipilih Super Admin saat membuat key. Postingan langsung terbit dengan label Bot. Maks. 50 postingan per '
            'request dan `integration.bot_posts_per_hour` (bawaan 30) per key per jam. Batch ditolak `409 '
            'official_inactive` bila akun resminya dinonaktifkan.'),
        'security': [{'integrationKey': []}],
        'requestBody': {
            'required': True,
            'content': {'application/json': {
                'schema': {'type': 'object', 'required': ['posts'], 'properties': {
                    'posts': {'type': 'array', 'minItems': 1, 'maxItems': 50,
                              'items': {'$ref': '#/components/schemas/BotPost'}}}},
                'example': {'posts': [{'id': 'ca-BBCA-20261103-dividen',
                                       'body': 'Aksi korporasi $BBCA: dividen tunai Rp 270/saham, cum date 10 Nov 2026.'}]},
            }},
        },
        'responses': {
            '200': {'description': 'Hasil per postingan', 'content': {'application/json': {
                'schema': {'$ref': '#/components/schemas/BotPostResult'},
                'example': {'results': [{'index': 0, 'id': 'ca-BBCA-20261103-dividen', 'status': 'published',
                                         'post_id': '7c1f2b0e-0c4e-4a52-9b8e-2f3d4a5b6c7d',
                                         'moderation_status': 'visible'}],
                            'published': 1, 'duplicate': 0, 'rejected': 0, 'invalid': 0, 'rate_limited': 0},
            }}},
            **{code: {'$ref': '#/components/responses/GatewayError'}
               for code in ('400', '401', '403', '409', '413', '429', '503')},
        },
    }
}

BOT_SCHEMAS = {
    'BotPost': {
        'type': 'object', 'required': ['id', 'body'],
        'properties': {
            'id': {'type': 'string', 'pattern': '^[A-Za-z0-9._:-]{1,100}$',
                   'description': 'Unik per key selamanya. Kirim ulang dengan id yang sama aman (status duplicate).'},
            'body': {'type': 'string', 'minLength': 1, 'maxLength': 2000,
                     'description': '`$KODE` menautkan ke stream saham. Maks. 3 link, 10 mention, 10 kode saham.'},
        },
    },
    'BotPostResult': {
        'type': 'object',
        'properties': {
            'results': {'type': 'array', 'items': {'type': 'object', 'properties': {
                'index': {'type': 'integer'},
                'id': {'type': 'string'},
                'status': {'type': 'string', 'enum': ['published', 'duplicate', 'rejected', 'invalid', 'rate_limited']},
                'post_id': {'type': ['string', 'null'], 'format': 'uuid'},
                'moderation_status': {'type': ['string', 'null'], 'enum': ['visible', 'held', None]},
                'error': {'type': ['string', 'null'],
                          'description': 'Mis. content_blocked, too_many_links, invalid_id, invalid_body'},
            }}},
            'published': {'type': 'integer'},
            'duplicate': {'type': 'integer'},
            'rejected': {'type': 'integer'},
            'invalid': {'type': 'integer'},
            'rate_limited': {'type': 'integer'},
        },
    },
}

MARKET_PATH = {
    'post': {
        'tags': ['Harga harian'],
        'operationId': 'marketDailyPrices',
        'summary': 'Kirim harga harian (OHLC) saham',
        'description': (
            'Dikirim backend OLT setiap hari bursa setelah penutupan, plus riwayat 1 tahun sekali di awal. Dipakai '
            'untuk menilai Jejak ide. Kode dan tanggal yang sama menimpa data lama. Maks. 1.000 baris per request; '
            'baris yang tidak valid dilaporkan per indeks tanpa menggagalkan baris lain.'),
        'security': [{'integrationKey': []}],
        'requestBody': {
            'required': True,
            'content': {'application/json': {
                'schema': {'type': 'object', 'required': ['prices'], 'properties': {
                    'prices': {'type': 'array', 'minItems': 1, 'maxItems': 1000,
                               'items': {'$ref': '#/components/schemas/DailyPrice'}}}},
                'example': {'prices': [
                    {'code': 'BBCA', 'date': '2026-11-27', 'open': 9950, 'high': 10050, 'low': 9900, 'close': 10000,
                     'volume': 48210000},
                    {'code': 'ABCD', 'date': '2026-11-27', 'suspended': True}]},
            }},
        },
        'responses': {
            '200': {'description': 'Ringkasan baris yang diterima dan ditolak', 'content': {'application/json': {
                'schema': {'$ref': '#/components/schemas/DailyPriceResult'},
                'example': {'accepted': 2, 'rejected': 0, 'errors': [], 'days': ['2026-11-27'], 'gaps': 0},
            }}},
            **{code: {'$ref': '#/components/responses/GatewayError'}
               for code in ('400', '401', '403', '413', '429', '503')},
        },
    }
}

MARKET_SCHEMAS = {
    'DailyPrice': {
        'type': 'object', 'required': ['code', 'date'],
        'properties': {
            'code': {'type': 'string', 'pattern': '^[A-Z][A-Z0-9]{1,11}$', 'description': 'Kode saham BEI'},
            'date': {'type': 'string', 'format': 'date',
                     'description': 'Tanggal bursa (WIB). Bukan Sabtu/Minggu, tidak di masa depan, maks. 730 hari lalu'},
            'open': {'type': 'number', 'exclusiveMinimum': 0},
            'high': {'type': 'number', 'exclusiveMinimum': 0},
            'low': {'type': 'number', 'exclusiveMinimum': 0},
            'close': {'type': 'number', 'exclusiveMinimum': 0,
                      'description': 'Wajib bila tidak suspended. low ≤ open, close ≤ high. Harga tidak disesuaikan'},
            'volume': {'type': 'integer', 'minimum': 0},
            'suspended': {'type': 'boolean', 'default': False, 'description': 'Disuspensi hari itu; harga boleh kosong'},
            'special_board': {'type': 'boolean', 'default': False,
                              'description': 'Berada di Papan Pemantauan Khusus; tidak bisa dijadikan ide baru'},
        },
    },
    'DailyPriceResult': {
        'type': 'object',
        'properties': {
            'accepted': {'type': 'integer'},
            'rejected': {'type': 'integer'},
            'errors': {'type': 'array', 'maxItems': 50, 'items': {'type': 'object', 'properties': {
                'index': {'type': 'integer', 'description': 'Mulai 0'},
                'code': {'type': ['string', 'null']},
                'error': {'type': 'string', 'enum': ['invalid_code', 'invalid_date', 'date_out_of_range', 'weekend',
                                                     'missing_price', 'invalid_price', 'invalid_volume', 'duplicate']},
            }}},
            'days': {'type': 'array', 'items': {'type': 'string', 'format': 'date'}},
            'gaps': {'type': 'integer',
                     'description': 'Lonjakan harga baru (≥ ambang, di atas batas auto rejection) untuk ditinjau moderator'},
        },
    },
}


def refs(node, out):
    if isinstance(node, dict):
        for key, value in node.items():
            if key == '$ref' and isinstance(value, str) and value.startswith('#/components/'):
                out.add(tuple(value.split('/')[2:4]))
            else:
                refs(value, out)
    elif isinstance(node, list):
        for value in node:
            refs(value, out)


def rewrite(node, renames):
    if isinstance(node, dict):
        for key, value in node.items():
            if key == '$ref' and value in renames:
                node[key] = renames[value]
            else:
                rewrite(value, renames)
    elif isinstance(node, list):
        for value in node:
            rewrite(value, renames)


def closure(spec, start):
    seen = set()
    todo = list(start)
    while todo:
        item = todo.pop()
        if item in seen:
            continue
        seen.add(item)
        found = set()
        refs(spec['components'][item[0]][item[1]], found)
        todo.extend(found - seen)
    return seen


def merge_component(target, section, name, value, source):
    bucket = target.setdefault(section, {})
    if name in bucket and bucket[name] != value:
        raise SystemExit(f'component {section}/{name} differs between sources ({source})')
    bucket[name] = value


def build():
    main = yaml.safe_load((API / 'openapi.yaml').read_text(encoding='utf-8'))
    health = yaml.safe_load((API / 'kesehatan-sistem.openapi.yaml').read_text(encoding='utf-8'))
    research = yaml.safe_load((API / 'riset.openapi.yaml').read_text(encoding='utf-8'))

    paths = {}
    components = {}
    for path, item in main['paths'].items():
        if path == '/integration/v1/notify/messages':
            paths[path] = copy.deepcopy(item)
    needed = set()
    refs(paths, needed)
    for section, name in sorted(closure(main, needed)):
        merge_component(components, section, name, copy.deepcopy(main['components'][section][name]), 'openapi.yaml')

    paths['/integration/v1/bot/posts'] = BOT_PATH
    paths['/integration/v1/market/daily-prices'] = MARKET_PATH
    for name, value in {**BOT_SCHEMAS, **MARKET_SCHEMAS}.items():
        merge_component(components, 'schemas', name, value, 'integration-api.py')

    for prefix, spec in (('Kesehatan', health), ('Riset', research)):
        spec = copy.deepcopy(spec)
        renames = {}
        for section, entries in spec.get('components', {}).items():
            if section == 'securitySchemes':
                continue
            for name, value in entries.items():
                existing = components.get(section, {}).get(name)
                if existing is not None and existing != value:
                    renames[f'#/components/{section}/{name}'] = f'#/components/{section}/{prefix}{name}'
        rewrite(spec, renames)
        for path, item in spec['paths'].items():
            paths[path] = item
        for section, entries in spec.get('components', {}).items():
            if section == 'securitySchemes':
                continue
            for name, value in entries.items():
                target = renames.get(f'#/components/{section}/{name}', f'#/components/{section}/{name}').split('/')[-1]
                merge_component(components, section, target, value, prefix)

    components['responses']['GatewayError']['description'] = '\n'.join([
        'Error dari gateway integrasi, body `{"error": "<kode>", "message": "<penjelasan>"}`.',
        '',
        '| HTTP | `error` |',
        '|---|---|',
        '| 400 | `invalid_json`, `invalid_batch` |',
        '| 401 | `missing_key`, `invalid_key` |',
        '| 403 | `scope_forbidden`, `ip_not_allowed` |',
        '| 404 | `not_found` |',
        '| 405 | `method_not_allowed` |',
        '| 409 | `official_inactive` |',
        '| 413 | `body_too_large` |',
        '| 429 | `rate_limited`, `too_many_auth_failures` |',
        '| 503 | `unavailable`, `busy` |',
        ''])
    components['securitySchemes'] = {'integrationKey': {
        'type': 'http', 'scheme': 'bearer',
        'description': 'API key integrasi `oik_…` dari Hub (Pengaturan → API Integrasi) dengan izin sesuai `x-scope` '
                       'endpoint. Rahasiakan di backend.'}}

    for path, item in paths.items():
        for method, operation in item.items():
            if not isinstance(operation, dict):
                continue
            scope = SCOPES.get((method, path))
            if scope is None:
                raise SystemExit(f'no scope mapped for {method.upper()} {path}')
            operation['x-scope'] = scope
            operation['tags'] = operation.get('tags') or ['Integrasi']

    tags = []
    for path in paths.values():
        for operation in path.values():
            for tag in operation.get('tags', []):
                if tag not in tags:
                    tags.append(tag)

    spec = {
        'openapi': '3.1.0',
        'info': {
            'title': 'Rendezvous API Integrasi',
            'version': '2026.11.29',
            'description': (
                'Semua endpoint server ke server di `/integration/v1`. Setiap request memakai API key integrasi '
                '(`Authorization: Bearer oik_…`) yang dibuat Super Admin di Hub, Pengaturan → API Integrasi, dengan '
                'izin (`x-scope`) sesuai endpoint. Key hanya untuk server, tidak boleh dipasang di aplikasi atau browser. '
                'Field baru bisa ditambah tanpa pemberitahuan; abaikan field yang tidak dikenal.'),
        },
        'servers': [{'url': 'https://{domain}', 'variables': {'domain': {'default': 'api.contoh.co.id'}}}],
        'security': [{'integrationKey': []}],
        'tags': [{'name': tag} for tag in tags],
        'paths': paths,
        'components': components,
    }
    return spec


def strip_markdown(text):
    lines = []
    for line in (text or '').splitlines():
        if line.strip().startswith('|'):
            continue
        lines.append(line)
    text = '\n'.join(lines).strip()
    text = re.sub(r'\n{3,}', '\n\n', text)
    return text


def resolve(spec, node):
    while isinstance(node, dict) and '$ref' in node:
        _, _, section, name = node['$ref'].split('/')
        node = spec['components'][section][name]
    return node


def sample(spec, schema, depth=0):
    schema = resolve(spec, schema or {})
    if depth > 6:
        return None
    if 'example' in schema:
        return schema['example']
    if schema.get('examples'):
        return schema['examples'][0]
    if 'default' in schema:
        return schema['default']
    if schema.get('enum'):
        return next((v for v in schema['enum'] if v is not None), None)
    for key in ('oneOf', 'anyOf'):
        if schema.get(key):
            return sample(spec, schema[key][0], depth + 1)
    if schema.get('allOf'):
        merged = {}
        for part in schema['allOf']:
            value = sample(spec, part, depth + 1)
            if isinstance(value, dict):
                merged.update(value)
        return merged
    kind = schema.get('type')
    if isinstance(kind, list):
        kind = next((k for k in kind if k != 'null'), None)
    if kind == 'object' or 'properties' in schema:
        return {name: sample(spec, value, depth + 1) for name, value in (schema.get('properties') or {}).items()}
    if kind == 'array':
        item = sample(spec, schema.get('items', {}), depth + 1)
        return [] if item is None else [item]
    if kind == 'integer':
        return 0
    if kind == 'number':
        return 0
    if kind == 'boolean':
        return False
    if kind == 'string':
        return {'date-time': '2026-11-29T10:00:00Z', 'date': '2026-11-29',
                'uuid': '00000000-0000-0000-0000-000000000000'}.get(schema.get('format'), 'string')
    return None


def example_of(spec, content):
    media = next(iter(content.values()), {}) if content else {}
    if 'example' in media:
        return media['example']
    examples = media.get('examples') or {}
    for value in examples.values():
        if isinstance(value, dict) and 'value' in value:
            return value['value']
    if media.get('schema'):
        return sample(spec, media['schema'])
    return None


def error_codes(spec, responses):
    out = {}
    for status, response in responses.items():
        if status.startswith('2'):
            continue
        body = resolve(spec, response)
        codes = []
        for line in (body.get('description') or '').splitlines():
            cells = [c.strip() for c in line.strip().strip('|').split('|')]
            if len(cells) >= 2 and cells[0] == status:
                codes = re.findall(r'`([a-z_]+)`', cells[1])
        if not codes:
            codes = re.findall(r'`([a-z_]+)`', body.get('description') or '')[:12]
        out[status] = codes
    return out


def catalog(spec):
    operations = []
    for path, item in spec['paths'].items():
        for method, operation in item.items():
            if not isinstance(operation, dict):
                continue
            body = operation.get('requestBody', {}).get('content', {})
            ok = operation.get('responses', {}).get('200') or operation.get('responses', {}).get('202') or {}
            content_type = next(iter(body.keys()), None)
            operations.append({
                'id': operation.get('operationId') or f'{method}-{path}',
                'method': method.upper(),
                'path': path,
                'tag': operation['tags'][0],
                'scope': operation['x-scope'],
                'summary': operation.get('summary', ''),
                'description': strip_markdown(operation.get('description', '')),
                'request_type': content_type,
                'request_example': example_of(spec, body) if content_type == 'application/json' else None,
                'response_example': example_of(spec, resolve(spec, ok).get('content', {})),
                'errors': error_codes(spec, operation.get('responses', {})),
                'guide': GUIDES[operation['x-scope']],
            })
    return {'version': spec['info']['version'], 'operations': operations}


def main():
    spec = build()
    SPEC_OUT.write_text(
        yaml.safe_dump(spec, allow_unicode=True, sort_keys=False, width=120, default_flow_style=False),
        encoding='utf-8', newline='\n')
    print(f'wrote {SPEC_OUT.relative_to(ROOT)}')
    if len(sys.argv) > 1:
        out = Path(sys.argv[1])
        out.write_text(json.dumps(catalog(spec), ensure_ascii=False, indent=2) + '\n', encoding='utf-8', newline='\n')
        print(f'wrote {out}')


if __name__ == '__main__':
    main()
