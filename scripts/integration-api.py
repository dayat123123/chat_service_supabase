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
    ('post', '/integration/v1/market/quotes'): 'market_data',
    ('post', '/integration/v1/orders/events'): 'order_events',
    ('get', '/integration/v1/orders/accounts'): 'order_events',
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
    'order_events': 'docs/integration/aktivitas-order.md',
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


QUOTES_PATH = {
    'post': {
        'tags': ['Harga intraday'],
        'operationId': 'marketQuotes',
        'summary': 'Kirim cuplikan harga intraday untuk alert harga',
        'description': (
            'Dikirim setiap 30 detik selama sesi perdagangan (boleh berhenti saat istirahat siang), hanya saham yang '
            'berubah sejak kiriman sebelumnya. Kiriman '
            'pertama setelah pembukaan berisi semua saham. Tetap kirim batch kosong (`quotes: []`) bila tidak ada yang '
            'berubah supaya server tahu pengirim masih hidup. `high` dan `low` adalah tertinggi/terendah hari itu, '
            'sehingga harga yang sempat tersentuh di antara dua kiriman tetap terdeteksi. Kiriman dengan `as_of` yang '
            'sama atau lebih lama dari data tersimpan diabaikan, jadi kirim ulang aman. Maks. 1.000 baris per request.'),
        'security': [{'integrationKey': []}],
        'requestBody': {
            'required': True,
            'content': {'application/json': {
                'schema': {'type': 'object', 'required': ['as_of', 'quotes'], 'properties': {
                    'as_of': {'type': 'string', 'format': 'date-time',
                              'description': 'Waktu cuplikan di OLT dengan zona waktu, dalam 24 jam terakhir'},
                    'quotes': {'type': 'array', 'minItems': 0, 'maxItems': 1000,
                               'items': {'$ref': '#/components/schemas/MarketQuote'}}}},
                'example': {'as_of': '2026-12-01T09:15:30+07:00', 'quotes': [
                    {'code': 'BBCA', 'last': 9175, 'high': 9200, 'low': 9100, 'prev_close': 9150, 'volume': 12345600},
                    {'code': 'ABCD', 'suspended': True}]},
            }},
        },
        'responses': {
            '200': {'description': 'Ringkasan baris yang diterima, diabaikan, dan ditolak', 'content': {'application/json': {
                'schema': {'$ref': '#/components/schemas/MarketQuoteResult'},
                'example': {'received': 2, 'accepted': 2, 'ignored': 0, 'rejected': 0, 'errors': [], 'triggered': 3},
            }}},
            **{code: {'$ref': '#/components/responses/GatewayError'}
               for code in ('400', '401', '403', '413', '429', '503')},
        },
    }
}

QUOTE_SCHEMAS = {
    'MarketQuote': {
        'type': 'object', 'required': ['code'],
        'properties': {
            'code': {'type': 'string', 'pattern': '^[A-Z][A-Z0-9]{1,11}$', 'description': 'Kode saham BEI'},
            'last': {'type': 'number', 'exclusiveMinimum': 0, 'description': 'Harga terakhir. Wajib bila tidak suspended'},
            'high': {'type': 'number', 'exclusiveMinimum': 0, 'description': 'Tertinggi hari itu. low ≤ last ≤ high'},
            'low': {'type': 'number', 'exclusiveMinimum': 0, 'description': 'Terendah hari itu'},
            'prev_close': {'type': 'number', 'exclusiveMinimum': 0,
                           'description': 'Harga penutupan sebelumnya (acuan bursa). Dipakai untuk alert perubahan harian '
                                          'dan mendeteksi aksi korporasi'},
            'volume': {'type': 'integer', 'minimum': 0},
            'suspended': {'type': 'boolean', 'default': False, 'description': 'Disuspensi; harga boleh kosong'},
        },
    },
    'MarketQuoteResult': {
        'type': 'object',
        'properties': {
            'received': {'type': 'integer'},
            'accepted': {'type': 'integer'},
            'ignored': {'type': 'integer', 'description': 'Baris valid yang lebih lama atau sama dengan data tersimpan'},
            'rejected': {'type': 'integer'},
            'errors': {'type': 'array', 'maxItems': 50, 'items': {'type': 'object', 'properties': {
                'index': {'type': 'integer', 'description': 'Mulai 0'},
                'code': {'type': ['string', 'null']},
                'error': {'type': 'string', 'enum': ['not_object', 'invalid_code', 'missing_price', 'invalid_price',
                                                     'invalid_volume', 'duplicate']},
            }}},
            'triggered': {'type': 'integer', 'description': 'Alert harga nasabah yang terpicu oleh batch ini'},
        },
    },
}


ORDER_EVENTS_PATH = {
    'post': {
        'tags': ['Aktivitas order'],
        'operationId': 'orderEvents',
        'summary': 'Kirim event order dan trade trader',
        'description': (
            'Dikirim backend OLT setiap kali status order berubah (order baru, amend, withdraw, ditolak, match) dan '
            'setiap kejadian match, hanya untuk `cust_id` yang ada di '
            'daftar `GET /orders/accounts`. Kumpulkan per batch (mis. tiap 1 detik atau sampai 500 event) dan boleh '
            'dikompres dengan `Content-Encoding: gzip`. Urutan event boleh acak dan kirim ulang aman: server '
            'menyusun status order sendiri, mengabaikan event lama, dan tidak menghitung trade yang sama dua kali. '
            'Event yang tidak valid dilaporkan per indeks tanpa menggagalkan event lain.'),
        'security': [{'integrationKey': []}],
        'requestBody': {
            'required': True,
            'content': {'application/json': {
                'schema': {'type': 'object', 'required': ['events'], 'properties': {
                    'events': {'type': 'array', 'minItems': 1, 'maxItems': 500,
                               'items': {'oneOf': [{'$ref': '#/components/schemas/OrderEvent'},
                                                   {'$ref': '#/components/schemas/OrderTradeEvent'}]}}}},
                'example': {'events': [
                    {'type': 'order', 'cust_id': 'A1234', 'order_id': '20261130-000123', 'order_date': '2026-11-30',
                     'stock': 'BBCA', 'side': 'buy', 'board': 'RG', 'status': 'open', 'price': 9150,
                     'order_shares': 2500, 'remain_shares': 1500, 'traded_shares': 1000},
                    {'type': 'trade', 'cust_id': 'A1234', 'order_id': '20261130-000123', 'trade_id': '884120',
                     'stock': 'BBCA', 'side': 'buy', 'board': 'RG', 'price': 9150, 'shares': 1000,
                     'traded_at': '2026-11-30T09:15:02+07:00'}]},
            }},
        },
        'responses': {
            '200': {'description': 'Ringkasan event', 'content': {'application/json': {
                'schema': {'$ref': '#/components/schemas/OrderEventsResult'},
                'example': {'received': 2, 'accepted': 2, 'duplicate': 0, 'ignored': 0, 'dropped': 0, 'invalid': 0,
                            'errors': []},
            }}},
            **{code: {'$ref': '#/components/responses/GatewayError'}
               for code in ('400', '401', '403', '413', '415', '429', '503')},
        },
    }
}

ORDER_ACCOUNTS_PATH = {
    'get': {
        'tags': ['Aktivitas order'],
        'operationId': 'orderAccounts',
        'summary': 'Daftar rekening trader yang order-nya perlu dikirim',
        'description': (
            'Panggil di latar sekitar sekali per menit dan simpan hasilnya di memori. Kirim `If-None-Match` berisi '
            '`ETag` dari jawaban sebelumnya; bila daftar belum berubah, server menjawab `304` tanpa body. Bila '
            'panggilan gagal, tetap pakai daftar terakhir. Panggilan ini juga menjadi tanda bahwa pengirim OLT masih '
            'aktif (alert `trade_ingest:no_sync` di sesi perdagangan bila berhenti lebih dari 10 menit).'),
        'security': [{'integrationKey': []}],
        'parameters': [{'name': 'If-None-Match', 'in': 'header', 'required': False,
                        'description': 'ETag dari jawaban sebelumnya, mis. `"42"`',
                        'schema': {'type': 'string'}}],
        'responses': {
            '200': {'description': 'Daftar lengkap',
                    'headers': {'ETag': {'description': 'Versi daftar, kirim balik di If-None-Match',
                                         'schema': {'type': 'string'}}},
                    'content': {'application/json': {
                        'schema': {'$ref': '#/components/schemas/OrderAccounts'},
                        'example': {'version': 42, 'changed': True, 'enabled': True, 'boards': ['RG'],
                                    'accounts': ['A1234', 'B5678']},
                    }}},
            '304': {'description': 'Daftar tidak berubah sejak versi di If-None-Match. Tanpa body.'},
            **{code: {'$ref': '#/components/responses/GatewayError'}
               for code in ('401', '403', '429', '503')},
        },
    }
}

ORDER_COMMON = {
    'cust_id': {'type': 'string', 'pattern': '^[A-Za-z0-9._-]{1,32}$',
                'description': 'Kode nasabah, sama dengan di token sosial. Huruf kecil disamakan dengan huruf besar'},
    'order_id': {'type': 'string', 'minLength': 1, 'maxLength': 64,
                 'description': 'Nomor order OLT, unik per nasabah. Angka juga diterima'},
    'stock': {'type': 'string', 'pattern': '^[A-Z0-9-]{1,12}$'},
    'side': {'type': 'string', 'enum': ['buy', 'sell']},
    'board': {'type': 'string', 'pattern': '^[A-Z]{1,6}$', 'description': 'Mis. RG, NG, TN'},
}

ORDER_SCHEMAS = {
    'OrderEvent': {
        'type': 'object',
        'required': ['type', 'cust_id', 'order_id', 'stock', 'side', 'board', 'status', 'order_shares',
                     'remain_shares', 'traded_shares'],
        'properties': {
            'type': {'type': 'string', 'enum': ['order']},
            **ORDER_COMMON,
            'status': {'type': 'string',
                       'enum': ['open', 'matched', 'amending', 'amended', 'withdrawing', 'withdrawn', 'rejected'],
                       'description': 'Kode OLT: 0 rejected, 1 open, 2 matched, 3 amending, 4 withdrawing, '
                                      '5 withdrawn, 6 amended'},
            'price': {'type': ['integer', 'null'], 'minimum': 0, 'description': 'Harga order (rupiah)'},
            'order_shares': {'type': 'integer', 'minimum': 0, 'description': 'Volume order dalam lembar'},
            'remain_shares': {'type': 'integer', 'minimum': 0, 'description': 'Sisa yang belum match, lembar'},
            'traded_shares': {'type': 'integer', 'minimum': 0, 'description': 'Total yang sudah match, lembar'},
            'order_date': {'type': 'string', 'format': 'date', 'description': 'Tanggal order (WIB)'},
            'event_at': {'type': 'string', 'format': 'date-time',
                         'description': 'Waktu perubahan status di OLT dengan zona waktu. Opsional, disimpan di '
                                        'riwayat order'},
        },
    },
    'OrderTradeEvent': {
        'type': 'object',
        'required': ['type', 'cust_id', 'order_id', 'trade_id', 'stock', 'side', 'board', 'shares', 'traded_at'],
        'properties': {
            'type': {'type': 'string', 'enum': ['trade']},
            **ORDER_COMMON,
            'trade_id': {'type': 'string', 'minLength': 1, 'maxLength': 64,
                         'description': 'Nomor trade bursa, unik per hari'},
            'price': {'type': ['integer', 'null'], 'minimum': 0, 'description': 'Harga match (rupiah)'},
            'shares': {'type': 'integer', 'minimum': 1, 'description': 'Volume match dalam lembar'},
            'traded_at': {'type': 'string', 'format': 'date-time',
                          'description': 'Waktu match dengan zona waktu, mis. 2026-11-30T09:15:02+07:00'},
        },
    },
    'OrderEventsResult': {
        'type': 'object',
        'properties': {
            'received': {'type': 'integer'},
            'accepted': {'type': 'integer'},
            'duplicate': {'type': 'integer', 'description': 'Sudah pernah diterima'},
            'ignored': {'type': 'integer', 'description': 'Lebih lama dari status yang sudah tersimpan'},
            'dropped': {'type': 'integer',
                        'description': 'Nasabah bukan trader aktif, board tidak dibagikan, atau saham dikecualikan. '
                                       'Bukan error; biasanya karena daftar di OLT belum diperbarui'},
            'invalid': {'type': 'integer'},
            'errors': {'type': 'array', 'items': {'type': 'object', 'properties': {
                'index': {'type': 'integer', 'description': 'Mulai 0'},
                'error': {'type': 'string', 'enum': [
                    'not_object', 'invalid_type', 'invalid_cust_id', 'invalid_order_id', 'invalid_trade_id',
                    'invalid_traded_at', 'invalid_event_at', 'invalid_stock', 'invalid_side', 'invalid_board', 'invalid_price',
                    'invalid_status', 'invalid_volume', 'invalid_shares', 'invalid_value']},
            }}},
        },
    },
    'OrderAccounts': {
        'type': 'object',
        'properties': {
            'version': {'type': 'integer'},
            'changed': {'type': 'boolean'},
            'enabled': {'type': 'boolean', 'description': 'false bila Berbagi Trade dimatikan; daftar kosong'},
            'boards': {'type': 'array', 'items': {'type': 'string'}, 'description': 'Hanya board ini yang dibagikan'},
            'accounts': {'type': 'array', 'items': {'type': 'string'}, 'description': 'cust_id trader aktif'},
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
    paths['/integration/v1/market/quotes'] = QUOTES_PATH
    paths['/integration/v1/orders/events'] = ORDER_EVENTS_PATH
    paths['/integration/v1/orders/accounts'] = ORDER_ACCOUNTS_PATH
    for name, value in {**BOT_SCHEMAS, **MARKET_SCHEMAS, **QUOTE_SCHEMAS, **ORDER_SCHEMAS}.items():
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
        '| 400 | `invalid_json`, `invalid_batch`, `invalid_encoding` |',
        '| 401 | `missing_key`, `invalid_key` |',
        '| 403 | `scope_forbidden`, `ip_not_allowed` |',
        '| 404 | `not_found` |',
        '| 405 | `method_not_allowed` |',
        '| 409 | `official_inactive` |',
        '| 413 | `body_too_large` |',
        '| 415 | `unsupported_encoding` |',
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
            'version': '2026.12.01',
            'description': (
                'Semua endpoint server ke server di `/integration/v1`. Setiap request memakai API key integrasi '
                '(`Authorization: Bearer oik_…`) yang dibuat Super Admin di Hub, Pengaturan → API Integrasi, dengan '
                'izin (`x-scope`) sesuai endpoint. Key hanya untuk server, tidak boleh dipasang di aplikasi atau browser. '
                'Body POST boleh dikompres dengan `Content-Encoding: gzip`. '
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
