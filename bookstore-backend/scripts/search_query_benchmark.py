"""Read-only comparison of unified search SQL on a private isolated MySQL instance."""
import argparse
import csv
from datetime import datetime
import hashlib
import json
from pathlib import Path
import re
import statistics
import time
import pymysql

ROOT = Path(__file__).resolve().parents[2]
COLUMNS = 'b.book_no,b.title,b.book_type,b.price,b.stock_qty,b.cover_url,b.publisher_name'
BEFORE = f'''SELECT {COLUMNS} FROM v_book_catalog b WHERE 1=1
AND (b.book_no=%s OR b.title LIKE %s ESCAPE '!'
 OR EXISTS (SELECT 1 FROM book_author qa JOIN author a ON a.author_id=qa.author_id
            WHERE qa.book_no=b.book_no AND a.author_name LIKE %s ESCAPE '!')
 OR EXISTS (SELECT 1 FROM book_keyword qk WHERE qk.book_no=b.book_no
            AND qk.keyword_text LIKE %s ESCAPE '!'))'''


def query(db, sql, params=()):
    with db.cursor() as cursor:
        cursor.execute(sql, params)
        return cursor.fetchall()


def digest(value):
    return hashlib.sha256(json.dumps(value, ensure_ascii=False, default=str,
                                    separators=(',', ':')).encode()).hexdigest()


def snapshot(db):
    return {name: digest(query(db, 'SELECT * FROM `' + name + '` ORDER BY 1,2'))
            for name in ('book', 'publisher', 'author', 'book_author', 'book_keyword')}


def pattern(q):
    return '%' + q.replace('!', '!!').replace('%', '!%').replace('_', '!_') + '%'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--admin-config', type=Path, required=True)
    parser.add_argument('--output-dir', type=Path, required=True)
    parser.add_argument('--repeats', type=int, default=7)
    args = parser.parse_args()
    cfg = json.loads(args.admin_config.read_text(encoding='utf-8'))
    if cfg['host'] not in ('localhost', '127.0.0.1') or int(cfg['port']) == 3306 or cfg['database'] != 'bookstore':
        parser.error('Use a loopback isolated bookstore instance on a non-3306 port')
    if args.repeats < 5:
        parser.error('At least five repetitions required')
    args.output_dir.mkdir(parents=True, exist_ok=True)
    source = (ROOT / 'bookstore-backend/src/main/java/lab/bookstore/mapper/BookMapper.java').read_text(encoding='utf-8')
    prefix = re.search(r'new StringBuilder\("""(.*?)"""\)', source, re.S)[1]
    derived = re.search(r'sql\.append\("""(.*?)"""\)', source, re.S)[1]
    assert 'STRAIGHT_JOIN v_book_catalog' in derived
    delivered = (prefix + derived + ' WHERE 1=1').replace('?', '%s')
    variants = {'before': BEFORE, 'union': delivered.replace('STRAIGHT_JOIN', 'JOIN'), 'final': delivered}
    suffix = ' ORDER BY b.book_no LIMIT %s OFFSET %s'
    report = {'protocol': {'warmups': 2, 'repeats': args.repeats, 'concurrency': 1,
              'timing': 'perf_counter_ns execute+fetchall on one PyMySQL TCP connection; connection and EXPLAIN excluded',
              'cache': 'warm; stages sequential; no database restart'}, 'measurements': []}
    cases = [('rare', '数据库'), ('many', '学'), ('empty', '不存在的书名测试词'),
             ('author', '鲁迅'), ('keyword', '文学小说'), ('literal', '%_!'), ('number', 'SEARCH-A')]
    with pymysql.connect(**cfg, charset='utf8mb4', autocommit=True, read_timeout=120) as db:
        datadir = query(db, 'SELECT @@datadir')[0][0].replace('\\', '/')
        assert '/data/backups/' in datadir and '/isolated/data/' in datadir, 'Target identity is not an isolated lab'
        report['server'] = dict(port=cfg['port'], version=query(db, 'SELECT @@version')[0][0],
                                buffer_pool_bytes=query(db, 'SELECT @@innodb_buffer_pool_size')[0][0])
        report['counts'] = {name: query(db, 'SELECT COUNT(*) FROM `' + name + '`')[0][0]
                            for name in ('book', 'author', 'book_author', 'book_keyword', 'customer_order')}
        initial = snapshot(db)
        expected = {}
        for variant, sql in variants.items():
            for label, term in cases:
                parameters = (term, pattern(term), pattern(term), pattern(term), 20, 0)
                statement = sql + suffix
                filename = variant + '_' + label
                with db.cursor() as cursor:
                    rendered = cursor.mogrify(statement, parameters)
                (args.output_dir / (filename + '.sql')).write_text(rendered + ';\n', encoding='utf-8')
                for _ in range(2):
                    query(db, statement, parameters)
                plan = query(db, 'EXPLAIN ANALYZE ' + statement, parameters)[0][0]
                (args.output_dir / (filename + '.plan.txt')).write_text(plan + '\n', encoding='utf-8')
                samples = []
                for _ in range(args.repeats):
                    start = time.perf_counter_ns()
                    rows = query(db, statement, parameters)
                    samples.append((time.perf_counter_ns() - start) / 1e6)
                    if variant == 'before':
                        if label in expected:
                            assert rows == expected[label]
                        expected[label] = rows
                    else:
                        assert rows == expected[label], (variant, label)
                root_time = re.search(r'actual time=.*?\.\.([\d.e+-]+)', plan.splitlines()[0])
                report['measurements'].append(dict(variant=variant, case=label, query=term,
                    milliseconds=samples, median_ms=statistics.median(samples),
                    plan_root_ms=float(root_time[1]), rows=len(rows), result_sha256=digest(rows)))
        equivalent = 0
        for term in [q for _, q in cases] + ['统一', '!', '%', '_', "' OR 1=1 --"]:
            for size, offset in [(7, 0), (7, 7), (20, 20), (20, 1000)]:
                for extra, extra_params in [('', ()), (' AND b.publisher_name=%s', ('高等教育出版社',)),
                    (" AND EXISTS (SELECT 1 FROM book_keyword f WHERE f.book_no=b.book_no AND f.keyword_text=%s)", ('文学小说',))]:
                    params = (term, pattern(term), pattern(term), pattern(term), *extra_params, size, offset)
                    reference = query(db, BEFORE + extra + suffix, params)
                    assert query(db, delivered + extra + suffix, params) == reference, (term, size, offset, extra)
                    equivalent += 1
        report['equivalent_cases'] = equivalent
        report['catalog_snapshot_unchanged'] = initial == snapshot(db)
        assert report['catalog_snapshot_unchanged']
        report['catalog_snapshot'] = initial
    report['recorded_at'] = datetime.now().astimezone().isoformat()
    (args.output_dir / 'results.json').write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding='utf-8')
    with (args.output_dir / 'measurements.csv').open('w', newline='', encoding='utf-8-sig') as stream:
        writer = csv.writer(stream)
        writer.writerow(['variant', 'case', 'run', 'milliseconds'])
        for measurement in report['measurements']:
            writer.writerows((measurement['variant'], measurement['case'], i+1, value)
                             for i, value in enumerate(measurement['milliseconds']))
    print(json.dumps({'evidence': str(args.output_dir), 'equivalent_cases': equivalent,
        'snapshot_unchanged': report['catalog_snapshot_unchanged'],
        'core_medians_ms': {r['variant'] + '_' + r['case']: r['median_ms'] for r in report['measurements']
                            if r['case'] in ('rare', 'many', 'empty')}}, ensure_ascii=False))


if __name__ == '__main__':
    main()
