"""Back up local bookstore, then optionally install the additive operations schema.

Uses application.yml / its environment overrides. Credentials are passed only in
the child process environment; no password is logged or put on a command line.
Requires Python + PyYAML and the MySQL 8 command line tools.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
from datetime import datetime
from urllib.parse import urlparse
import yaml

ROOT = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--apply', action='store_true', help='install selected schema after a successful backup')
parser.add_argument('--script', choices=['operations', 'views', 'performance'], default='operations', help='additive migration; views/performance require operations already installed')
parser.add_argument('--verify-from', type=Path, help='compare current original rows with a saved migration report, without writes')
parser.add_argument('--mysql-bin', default=r'C:\Program Files\MySQL\MySQL Server 8.0\bin')
args = parser.parse_args()
config = yaml.safe_load((ROOT / 'src/main/resources/application.yml').read_text(encoding='utf-8'))

def resolve(value):
    return re.sub(r'\$\{([^:}]+)(?::([^}]*))?\}', lambda m: os.environ.get(m[1], m[2] or ''), str(value))

source = config['spring']['datasource']
url = urlparse(resolve(source['url']).removeprefix('jdbc:'))
if url.hostname not in ('localhost', '127.0.0.1') or url.path != '/bookstore':
    raise SystemExit('This helper only supports local localhost/127.0.0.1 bookstore.')
env = os.environ.copy()
env['MYSQL_PWD'] = resolve(source['password'])
connection = ['--no-defaults', '--protocol=TCP', '--host=' + url.hostname,
              '--port=' + str(url.port or 3306), '--user=' + resolve(source['username']),
              '--default-character-set=utf8mb4']
mysql = str(Path(args.mysql_bin) / 'mysql.exe')

def sql(query):
    run = subprocess.run([mysql, *connection, '--batch', '--raw', '--skip-column-names', 'bookstore'],
                         input=query.encode('utf-8'), capture_output=True, env=env)
    if run.returncode:
        raise RuntimeError(run.stderr.decode('utf-8', errors='replace'))
    return run.stdout

def snapshot(strict=False):
    if strict:
        # JSON encodes embedded newlines/tabs so a row remains one unambiguous line.
        result = {}
        tables = sql("SELECT TABLE_NAME FROM information_schema.TABLES WHERE TABLE_SCHEMA='bookstore' AND TABLE_TYPE='BASE TABLE' AND TABLE_NAME<>'schema_migration' ORDER BY TABLE_NAME;").decode('utf-8').splitlines()
        for table in tables:
            columns = sql("SELECT COLUMN_NAME FROM information_schema.COLUMNS WHERE TABLE_SCHEMA='bookstore' AND TABLE_NAME='" + table.replace("'", "''") + "' ORDER BY ORDINAL_POSITION;").decode('utf-8').splitlines()
            quoted = lambda name: '`' + name.replace('`', '``') + '`'
            data = sorted(sql('SELECT JSON_ARRAY(' + ','.join(quoted(c) for c in columns) + ') FROM ' + quoted(table) + ';').splitlines())
            result[table] = {'count':len(data), 'sha256':hashlib.sha256(b'\n'.join(data)).hexdigest()}
        return result
    # Excludes new operational columns; verifies existing financial and catalog rows.
    tables = ['publisher', 'author', 'book_author', 'book_keyword', 'book_volume', 'book_supplier',
              'app_account', 'customer', 'supplier', 'supplier_account', 'supplier_catalog_entry',
              'customer_order', 'customer_order_item', 'customer_account_entry', 'shipment', 'shipment_item',
              'stock_movement', 'purchase_order_item', 'purchase_receipt', 'book_inquiry']
    result = {}
    for table in tables:
        rows = sorted(sql(f'SELECT * FROM `{table}`;').splitlines())
        result[table] = {'count':len(rows), 'sha256':hashlib.sha256(b'\n'.join(rows)).hexdigest()}
    books = sql('SELECT book_no,title,book_type,publisher_id,price,contents,cover_url,stock_qty FROM book ORDER BY book_no;')
    result['book'] = {'count':len(books.splitlines()), 'sha256':hashlib.sha256(books).hexdigest()}
    return result

if args.verify_from:
    if args.apply:
        raise SystemExit('--verify-from cannot be combined with --apply')
    saved = json.loads(args.verify_from.read_text(encoding='utf-8'))
    expected = saved['snapshot']
    actual = snapshot(saved.get('strict_snapshot', False))
    changed = [name for name in expected if expected[name] != actual.get(name)]
    if changed:
        raise SystemExit('Data changed in: ' + ', '.join(changed))
    print(json.dumps({'original_rows_preserved':True, 'books':actual['book']['count'], 'tables_checked':len(expected)}, ensure_ascii=False))
    raise SystemExit(0)

directory = ROOT / 'data/backups'
directory.mkdir(parents=True, exist_ok=True)
stamp = datetime.now().strftime('%Y%m%d-%H%M%S-%f')
backup = directory / f'bookstore-before-{args.script}-{stamp}.sql'
strict = args.script in ('views', 'performance')
before = snapshot(strict)
dump = subprocess.run([str(Path(args.mysql_bin) / 'mysqldump.exe'), *connection,
                       '--single-transaction', '--routines', '--triggers', '--events',
                       '--set-gtid-purged=OFF', '--hex-blob', '--result-file=' + str(backup), 'bookstore'],
                      capture_output=True, env=env)
if dump.returncode or not backup.is_file() or backup.stat().st_size < 100:
    raise RuntimeError('Backup failed: ' + dump.stderr.decode('utf-8', errors='replace'))
if args.apply:
    if strict and sql("SELECT COUNT(*) FROM schema_migration WHERE version='20261212-bookstore-operations-v1';").strip() != b'1':
        raise RuntimeError('Install bookstore_operations.sql before the business views.')
    script = {'views':'bookstore_business_views.sql', 'performance':'bookstore_performance.sql',
              'operations':'bookstore_operations.sql'}[args.script]
    sql((ROOT.parent / script).read_text(encoding='utf-8'))
after = snapshot(strict)
if before != after:
    raise RuntimeError('Original data changed during migration; inspect backup and concurrent activity.')
report = {'backup':str(backup), 'schema_applied':args.apply, 'script':args.script, 'strict_snapshot':strict, 'original_rows_preserved':True, 'snapshot':after}
if strict and args.apply:
    report['views'] = sql("SELECT TABLE_NAME,SECURITY_TYPE,IS_UPDATABLE FROM information_schema.VIEWS WHERE TABLE_SCHEMA='bookstore' ORDER BY TABLE_NAME;").decode('utf-8').splitlines()
report_path = directory / f'{args.script}-migration-{stamp}.json'
report_path.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding='utf-8')
print(json.dumps({'backup':str(backup), 'schema_applied':args.apply, 'original_rows_preserved':True,
                  'books':after['book']['count'], 'report':str(report_path)}, ensure_ascii=False))
