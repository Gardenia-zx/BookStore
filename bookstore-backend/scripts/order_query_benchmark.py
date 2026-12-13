"""Measure original vs delivered order-list SQL on an existing isolated MySQL.

Uses a private JSON connection file (host, port, user, password, database).
Only loopback ports other than 3306 are accepted. Restores view/index visibility.
Requires PyMySQL. Does not seed data or modify business rows.
"""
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

ROOT=Path(__file__).resolve().parents[2]


def query(db,sql,params=()):
    with db.cursor() as c:
        c.execute(sql,params)
        return c.fetchall()


def hashed(value):
    return hashlib.sha256(json.dumps(value,ensure_ascii=False,default=str,separators=(',',':')).encode()).hexdigest()


def measure(db,out,label,sql,params,repeats):
    with db.cursor() as c:
        rendered=c.mogrify(sql,params)
    (out/(label+'.sql')).write_text(rendered+';\n',encoding='utf-8')
    for _ in range(2):query(db,sql,params)
    plan=query(db,'EXPLAIN ANALYZE '+sql,params)[0][0]
    (out/(label+'.plan.txt')).write_text(plan+'\n',encoding='utf-8')
    samples=[]
    hashes=[]
    for _ in range(repeats):
        start=time.perf_counter_ns()
        result=query(db,sql,params)
        samples.append((time.perf_counter_ns()-start)/1e6)
        hashes.append(hashed(result))
    assert len(set(hashes))==1
    root=re.search(r'actual time=[^ .]+\.?.*?\.\.([\d.e+-]+)',plan.splitlines()[0])
    return dict(label=label,milliseconds=samples,median_ms=statistics.median(samples),
                result_rows=len(result),result_sha256=hashes[0],
                plan_root_ms=float(root[1]) if root else None)


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--admin-config',required=True,type=Path)
    p.add_argument('--repeats',type=int,default=7)
    args=p.parse_args()
    cfg=json.loads(args.admin_config.read_text(encoding='utf-8'))
    if cfg['host'] not in ('localhost','127.0.0.1') or int(cfg['port'])==3306 or cfg['database']!='bookstore':
        p.error('Use an isolated loopback bookstore instance on a non-3306 port')
    if args.repeats<5:p.error('At least five repetitions required')
    out=ROOT/'bookstore-backend/data/backups'/('order-query-'+datetime.now().strftime('%Y%m%d-%H%M%S'))
    out.mkdir(parents=True)
    print('Evidence: '+str(out),flush=True)
    mapper=(ROOT/'bookstore-backend/src/main/java/lab/bookstore/mapper/OrderMapper.java').read_text(encoding='utf-8')
    after=mapper[mapper.index('public List<Map<String, Object>> list('):].split('"""',2)[1].replace('?','%s')
    viewfile=(ROOT/'bookstore_business_views.sql').read_text(encoding='utf-8')
    start=viewfile.index('CREATE OR REPLACE',viewfile.index('-- 一订单一行'))
    optimized=viewfile[start:viewfile.index(';',start)]
    report=dict(protocol=dict(warmups=2,repeats=args.repeats,concurrency=1,
        clock='perf_counter_ns, execute + fetchall on one persistent PyMySQL TCP connection',
        cache='warm; stages sequential; no server restart; EXPLAIN timings kept separate'),measurements=[])
    with pymysql.connect(**cfg,charset='utf8mb4',autocommit=True,read_timeout=120) as db:
        datadir=query(db,'SELECT @@datadir')[0][0].replace('\\','/')
        assert '/data/backups/' in datadir and '/isolated/data/' in datadir, 'Target identity is not a lab data directory'
        original=query(db,'SHOW CREATE VIEW v_order_summary')[0][1]
        assert 'lateral' not in original.lower(), 'Reference view should still be the original GROUP BY definition'
        idx=query(db,"SELECT IS_VISIBLE FROM information_schema.STATISTICS WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME='customer_order' AND INDEX_NAME='idx_order_time'")
        assert idx, 'Install the candidate time index in the isolated instance first'
        visibility=idx[0][0]
        customer=query(db,'SELECT customer_id FROM customer_order GROUP BY customer_id ORDER BY COUNT(*) DESC,customer_id LIMIT 1')[0][0]
        report['counts']={t:query(db,'SELECT COUNT(*) FROM '+t)[0][0] for t in
            ('book','customer_order','customer_order_item','shipment','shipment_item')}
        report['port']=cfg['port']
        report['buffer_pool_bytes']=query(db,'SELECT @@innodb_buffer_pool_size')[0][0]
        before='''SELECT o.order_id,o.customer_id,o.ordered_at,o.status,o.shipping_address,o.discount_percent,
        o.amount,o.ordered_qty,o.prepared_qty,o.dispatched_qty FROM v_order_summary_lab_reference o
        WHERE (%s IS NULL OR o.customer_id=%s) AND (%s IS NULL OR o.status=%s)
        ORDER BY o.ordered_at DESC,o.order_id DESC LIMIT %s OFFSET %s'''
        cases=[('staff',None,None,0),('page2',None,None,20),('deep_page',None,None,10000),
               ('partial',None,'PARTIAL',0),('customer',customer,None,0),
               ('customer_open',customer,'OPEN',0),('empty',None,None,999999)]
        before_data={t:hashed(query(db,'SELECT * FROM `'+t+'` ORDER BY 1,2')) for t in
            ('customer_order','customer_order_item','shipment','shipment_item','book','customer','stock_movement','customer_account_entry')}
        reference=original.replace('VIEW `v_order_summary`','VIEW `v_order_summary_lab_reference`',1)
        query(db,reference)
        try:
            baseline={}
            for stage in ('before','sql_only','sql_and_index'):
                if stage=='before':
                    query(db,'ALTER TABLE customer_order ALTER INDEX idx_order_time INVISIBLE')
                elif stage=='sql_only':query(db,optimized)
                else:query(db,'ALTER TABLE customer_order ALTER INDEX idx_order_time VISIBLE')
                for label,who,status,offset in cases:
                    params=(who,who,status,status,20,offset)
                    sql=before if stage=='before' else after
                    record=measure(db,out,stage+'_'+label,sql,params,args.repeats)
                    result=query(db,sql,params)
                    if stage=='before':baseline[label]=result
                    else:assert result==baseline[label], 'Changed result: '+stage+'/'+label
                    report['measurements'].append(record)
                print(stage+' complete',flush=True)
            checks=0
            for who in (None,customer):
                for status in (None,'OPEN','PARTIAL','SHIPPED','CANCELLED'):
                    for offset in (0,20,10000,999999):
                        params=(who,who,status,status,20,offset)
                        assert query(db,before,params)==query(db,after,params)
                        checks+=1
            report['equivalence_cases']=checks
            report['index_size_pages']=query(db,"SELECT stat_value FROM mysql.innodb_index_stats WHERE database_name='bookstore' AND table_name='customer_order' AND index_name='idx_order_time' AND stat_name='size'")[0][0]
            report['innodb_page_size']=query(db,'SELECT @@innodb_page_size')[0][0]
        finally:
            query(db,original.replace('CREATE ','CREATE OR REPLACE ',1))
            query(db,'ALTER TABLE customer_order ALTER INDEX idx_order_time '+('VISIBLE' if visibility=='YES' else 'INVISIBLE'))
            query(db,'DROP VIEW v_order_summary_lab_reference')
        after_data={t:hashed(query(db,'SELECT * FROM `'+t+'` ORDER BY 1,2')) for t in before_data}
        assert before_data==after_data
        report['business_rows_unchanged']=True
        report['lab_original_view_and_visibility_restored']=True
    (out/'results.json').write_text(json.dumps(report,ensure_ascii=False,indent=2,default=str),encoding='utf-8')
    with (out/'measurements.csv').open('w',encoding='utf-8-sig',newline='') as f:
        writer=csv.writer(f);writer.writerow(['query','iteration','milliseconds','result_rows','sha256'])
        for r in report['measurements']:
            for i,t in enumerate(r['milliseconds'],1):writer.writerow([r['label'],i,t,r['result_rows'],r['result_sha256']])
    print('PASS: result equivalence and unchanged business rows; original test view restored',flush=True)


if __name__=='__main__':main()
