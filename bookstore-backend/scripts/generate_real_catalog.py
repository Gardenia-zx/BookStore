"""Generate the MySQL import from the checked-in bibliographic manifest (stdlib only)."""
from decimal import Decimal
from pathlib import Path
import json

ROOT = Path(__file__).resolve().parents[1]
MANIFEST = json.loads((ROOT / 'data/real_book_catalog.json').read_text(encoding='utf-8'))
BOOKS = MANIFEST['books']


def quote(value):
    if value is None:
        return 'NULL'
    if isinstance(value, int):
        return str(value)
    return "'" + str(value).replace("'", "''") + "'"


def values(table, columns, rows):
    return f"INSERT INTO {table} ({columns}) VALUES\n" + ',\n'.join(
        '(' + ','.join(quote(v) for v in row) + ')' for row in rows) + ';\n'


assert BOOKS and len(BOOKS) == len({b['isbn'] for b in BOOKS})
for b in BOOKS:
    assert len(b['isbn']) == 13 and b['isbn'].isdigit()
    assert sum(int(c) * (1 if i % 2 == 0 else 3) for i, c in enumerate(b['isbn'])) % 10 == 0
    assert 1 <= len(b['authors']) <= 4 and len(set(b['authors'])) == len(b['authors'])
    assert len(b['keywords']) <= 10 and Decimal(b['price']) >= 0
    sql_text = [b['isbn'], b['title'], b['publisher'], *b['authors'], *b['keywords'], *b.get('volumes', [])]
    assert all('\\' not in value and '\x00' not in value for value in sql_text)

sql = [f"""-- 真实出版书目：{len(BOOKS)} 种。由 scripts/generate_real_catalog.py 生成。
-- 前置：三个建表脚本及至少一个 STAFF 账号。MySQL 8.0.16+。
-- 首次导入设置本地测试库存；重跑保留已有库存、订单、余额和流水。
-- 来源和页码见 bookstore-backend/data/real_book_catalog.json。
-- 使用 mysql 批处理执行，不使用 --force，出错即中断并回滚事务。
SET NAMES utf8mb4;
USE bookstore;
CREATE TEMPORARY TABLE rc_assert (
    check_name VARCHAR(100) PRIMARY KEY, ok INT NOT NULL CHECK(ok = 1)
) ENGINE=InnoDB;
SET @catalog_lock = GET_LOCK('bookstore.real_catalog.import', 10);
INSERT INTO rc_assert VALUES ('exclusive_import', COALESCE(@catalog_lock,0));
CREATE TEMPORARY TABLE rc_book (
    book_no VARCHAR(32) PRIMARY KEY, title VARCHAR(255), publisher_name VARCHAR(200),
    price DECIMAL(10,2), book_type VARCHAR(10), opening_qty INT, supplier_slot INT
) DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;
CREATE TEMPORARY TABLE rc_author (
    book_no VARCHAR(32), author_order TINYINT, author_name VARCHAR(100)
) DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;
CREATE TEMPORARY TABLE rc_keyword (
    book_no VARCHAR(32), keyword_no TINYINT, keyword_text VARCHAR(100)
) DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;
CREATE TEMPORARY TABLE rc_volume (
    book_no VARCHAR(32), volume_no SMALLINT, volume_title VARCHAR(255)
) DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;
CREATE TEMPORARY TABLE rc_legacy (
    old_no VARCHAR(32) PRIMARY KEY, new_no VARCHAR(32) UNIQUE
) DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;
"""]
initial = [30, 12, 0, 3, 15, 10, 20, 8, 6, 5]
rows = []
for i, b in enumerate(BOOKS):
    qty = initial[i] if i < 10 else (0 if i % 27 == 0 else 2 if i % 31 == 0 else 12 + i * 7 % 49)
    rows.append((b['isbn'], b['title'], b['publisher'], b['price'], b['book_type'], qty, 1+i%2))
sql += [values('rc_book', 'book_no,title,publisher_name,price,book_type,opening_qty,supplier_slot', rows),
        values('rc_author', 'book_no,author_order,author_name',
               [(b['isbn'], i, a) for b in BOOKS for i, a in enumerate(b['authors'], 1)]),
        values('rc_keyword', 'book_no,keyword_no,keyword_text',
               [(b['isbn'], i, k) for b in BOOKS for i, k in enumerate(b['keywords'], 1)]),
        values('rc_volume', 'book_no,volume_no,volume_title',
               [(b['isbn'], i, v) for b in BOOKS for i, v in enumerate(b.get('volumes', []), 1)]),
        values('rc_legacy', 'old_no,new_no',
               [(b['replaces_book_no'], b['isbn']) for b in BOOKS if 'replaces_book_no' in b])]
sql.append("""
START TRANSACTION;
SET @catalog_operator = (SELECT MIN(account_id) FROM app_account WHERE role='STAFF');
INSERT INTO rc_assert VALUES ('staff_available', @catalog_operator IS NOT NULL);
-- 锁住已有书，避免迁移期间发货改变其库存。
SELECT b.book_no FROM book b LEFT JOIN rc_legacy l ON l.old_no=b.book_no
LEFT JOIN rc_book r ON r.book_no=b.book_no
WHERE l.old_no IS NOT NULL OR r.book_no IS NOT NULL FOR UPDATE;
INSERT INTO rc_assert SELECT 'no_conflicting_replacement', COUNT(*)=0
FROM rc_legacy l JOIN book old ON old.book_no=l.old_no JOIN book new ON new.book_no=l.new_no;
CREATE TEMPORARY TABLE rc_new LIKE rc_book;
INSERT INTO rc_new SELECT r.* FROM rc_book r LEFT JOIN book b ON b.book_no=r.book_no WHERE b.book_no IS NULL;
UPDATE rc_new n JOIN rc_legacy l ON l.new_no=n.book_no JOIN book b ON b.book_no=l.old_no
SET n.opening_qty=b.stock_qty;
CREATE TEMPORARY TABLE rc_old_stock AS
SELECT l.new_no AS book_no,b.stock_qty FROM book b JOIN rc_legacy l ON l.old_no=b.book_no;

INSERT INTO publisher(publisher_name)
SELECT DISTINCT r.publisher_name FROM rc_book r
WHERE NOT EXISTS (SELECT 1 FROM publisher p WHERE p.publisher_name=r.publisher_name);
INSERT INTO author(author_name)
SELECT DISTINCT r.author_name FROM rc_author r
WHERE NOT EXISTS (SELECT 1 FROM author a WHERE a.author_name=r.author_name);
INSERT INTO book(book_no,title,book_type,publisher_id,price,stock_qty)
SELECT n.book_no,n.title,n.book_type,p.publisher_id,n.price,n.opening_qty FROM rc_new n
JOIN (SELECT publisher_name,MIN(publisher_id) publisher_id FROM publisher GROUP BY publisher_name) p
ON p.publisher_name=n.publisher_name;

-- 先建立新的订单明细父行，再迁移发货引用，最后删除旧明细。
INSERT INTO customer_order_item(order_id,book_no,ordered_qty,list_unit_price,sale_unit_price)
SELECT i.order_id,l.new_no,i.ordered_qty,i.list_unit_price,i.sale_unit_price
FROM customer_order_item i JOIN rc_legacy l ON l.old_no=i.book_no;
UPDATE shipment_item i JOIN rc_legacy l ON l.old_no=i.book_no SET i.book_no=l.new_no;
DELETE i FROM customer_order_item i JOIN rc_legacy l ON l.old_no=i.book_no;
UPDATE stock_movement m JOIN rc_legacy l ON l.old_no=m.book_no SET m.book_no=l.new_no;
UPDATE shortage_record s JOIN rc_legacy l ON l.old_no=s.book_no SET s.book_no=l.new_no;
UPDATE supplier_catalog_entry s JOIN rc_legacy l ON l.old_no=s.local_book_no
JOIN rc_book r ON r.book_no=l.new_no
SET s.local_book_no=l.new_no,s.title=r.title,s.publisher_name=r.publisher_name,
    s.supplier_book_no=IF(s.supplier_book_no=l.old_no,l.new_no,s.supplier_book_no);
INSERT INTO book_supplier(book_no,supplier_id)
SELECT l.new_no,s.supplier_id FROM book_supplier s JOIN rc_legacy l ON l.old_no=s.book_no
WHERE NOT EXISTS (SELECT 1 FROM book_supplier x WHERE x.book_no=l.new_no AND x.supplier_id=s.supplier_id);
DELETE a FROM book_author a JOIN rc_legacy l ON l.old_no=a.book_no;
DELETE k FROM book_keyword k JOIN rc_legacy l ON l.old_no=k.book_no;
DELETE v FROM book_volume v JOIN rc_legacy l ON l.old_no=v.book_no;
DELETE s FROM book_supplier s JOIN rc_legacy l ON l.old_no=s.book_no;
DELETE b FROM book b JOIN rc_legacy l ON l.old_no=b.book_no;

INSERT INTO book_author(book_no,author_order,author_id)
SELECT r.book_no,r.author_order,a.author_id FROM rc_author r
JOIN (SELECT author_name,MIN(author_id) author_id FROM author GROUP BY author_name) a ON a.author_name=r.author_name
WHERE NOT EXISTS (SELECT 1 FROM book_author x WHERE x.book_no=r.book_no AND x.author_order=r.author_order);
INSERT INTO book_keyword(book_no,keyword_no,keyword_text)
SELECT r.book_no,r.keyword_no,r.keyword_text FROM rc_keyword r
WHERE NOT EXISTS (SELECT 1 FROM book_keyword x WHERE x.book_no=r.book_no AND x.keyword_no=r.keyword_no);
INSERT INTO book_volume(book_no,volume_no,volume_title)
SELECT r.book_no,r.volume_no,r.volume_title FROM rc_volume r
WHERE NOT EXISTS (SELECT 1 FROM book_volume x WHERE x.book_no=r.book_no AND x.volume_no=r.volume_no);
-- 旧书已有流水，不能重新记期初库存；新增非零库存才增加期初流水。
INSERT INTO stock_movement(business_event_no,book_no,qty_change,operator_id)
SELECT CONCAT('OPENING:REALCATALOG:',n.book_no),n.book_no,n.opening_qty,@catalog_operator FROM rc_new n
LEFT JOIN rc_old_stock o ON o.book_no=n.book_no WHERE o.book_no IS NULL AND n.opening_qty>0;

SET @catalog_s1=(SELECT MIN(sa.supplier_id) FROM supplier_account sa JOIN app_account a ON a.account_id=sa.account_id WHERE a.login_id='demo_supplier1');
SET @catalog_s2=(SELECT MIN(sa.supplier_id) FROM supplier_account sa JOIN app_account a ON a.account_id=sa.account_id WHERE a.login_id='demo_supplier2');
-- 供货量和报价只是本地业务数据，出版社不代表真实供应关系。
INSERT INTO book_supplier(book_no,supplier_id)
SELECT n.book_no,IF(n.supplier_slot=1,@catalog_s1,@catalog_s2) FROM rc_new n
WHERE IF(n.supplier_slot=1,@catalog_s1,@catalog_s2) IS NOT NULL
AND NOT EXISTS (SELECT 1 FROM book_supplier s WHERE s.book_no=n.book_no AND s.supplier_id=IF(n.supplier_slot=1,@catalog_s1,@catalog_s2));
INSERT INTO supplier_catalog_entry(supplier_id,supplier_book_no,local_book_no,title,publisher_name,offer_price,available_qty)
SELECT s.supplier_id,r.book_no,r.book_no,r.title,r.publisher_name,ROUND(r.price*0.70,2),100
FROM rc_new r JOIN book_supplier s ON s.book_no=r.book_no
WHERE NOT EXISTS (SELECT 1 FROM supplier_catalog_entry e WHERE e.supplier_id=s.supplier_id AND e.supplier_book_no=r.book_no);

-- 原本的询价占位书，替换为未收录在本店的真实版本，保留询价流程。
UPDATE supplier_catalog_entry SET supplier_book_no='9787111599715',
title='计算机网络：自顶向下方法（原书第7版）',publisher_name='机械工业出版社'
WHERE supplier_book_no='DEMO-NEW-001' AND local_book_no IS NULL;
UPDATE book_inquiry SET requested_book_no='9787111599715',requested_title='计算机网络：自顶向下方法（原书第7版）'
WHERE requested_book_no='DEMO-NEW-001';
UPDATE supplier SET supplier_name='文汇供书商' WHERE supplier_name='示例文汇供书商';
UPDATE supplier SET supplier_name='新知供书商' WHERE supplier_name='示例新知供书商';
DELETE p FROM publisher p LEFT JOIN book b ON b.publisher_id=p.publisher_id
WHERE b.book_no IS NULL AND p.publisher_name IN ('示例计算机出版社','示例教育出版社','示例文学出版社');
DELETE a FROM author a LEFT JOIN book_author ba ON ba.author_id=a.author_id
WHERE ba.book_no IS NULL AND a.author_name IN ('张文（示例）','李思（示例）','王宁（示例）','陈悦（示例）');

SET @catalog_expected_count=(SELECT COUNT(*) FROM rc_book);
INSERT INTO rc_assert SELECT 'catalog_count',COUNT(*)=@catalog_expected_count FROM rc_book r JOIN book b ON b.book_no=r.book_no;
INSERT INTO rc_assert SELECT 'legacy_removed',COUNT(*)=0 FROM book b JOIN rc_legacy l ON l.old_no=b.book_no;
INSERT INTO rc_assert SELECT 'legacy_stock_preserved',COUNT(*)=0 FROM rc_old_stock o JOIN book b ON b.book_no=o.book_no WHERE o.stock_qty<>b.stock_qty;
INSERT INTO rc_assert SELECT 'new_stock_matches_ledger',COUNT(*)=0
FROM rc_new n JOIN book b ON b.book_no=n.book_no
LEFT JOIN (SELECT book_no,SUM(qty_change) qty FROM stock_movement GROUP BY book_no) m ON m.book_no=n.book_no
WHERE b.stock_qty<>COALESCE(m.qty,0);
INSERT INTO rc_assert SELECT 'all_books_have_authors',COUNT(*)=0
FROM rc_book r WHERE NOT EXISTS(SELECT 1 FROM book_author a WHERE a.book_no=r.book_no);
INSERT INTO rc_assert SELECT 'all_catalog_keywords_present',COUNT(*)=0
FROM rc_keyword r WHERE NOT EXISTS(
    SELECT 1 FROM book_keyword k WHERE k.book_no=r.book_no AND k.keyword_text=r.keyword_text
);
COMMIT;
DO RELEASE_LOCK('bookstore.real_catalog.import');
SELECT 'real_catalog_imported' AS result,COUNT(*) AS book_count FROM book;
""")
target = ROOT.parent / 'bookstore_real_catalog.sql'
target.write_text('\n'.join(sql), encoding='utf-8')
print(f'Generated {target.name}: {len(BOOKS)} books')
