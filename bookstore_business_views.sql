-- 实验十五/十七：业务查询视图增量迁移。
-- 前置：四个基础/增量建表脚本已安装；可重复执行，不更新业务表数据。
-- 创建账号需要 CREATE VIEW / DROP / SELECT 等迁移权限；运行时使用 INVOKER。
SET NAMES utf8mb4;
USE bookstore;

-- 一书一行。作者、关键字仍用 EXISTS 筛选，避免多对多连接展开书目。
CREATE OR REPLACE ALGORITHM=MERGE SQL SECURITY INVOKER VIEW v_book_catalog AS
SELECT b.book_no, b.title, b.book_type, b.publisher_id, b.price,
       b.contents, b.cover_url, b.stock_qty, b.is_active, p.publisher_name
FROM book AS b
JOIN publisher AS p ON p.publisher_id=b.publisher_id
WHERE b.is_active=TRUE
WITH CASCADED CHECK OPTION;

-- 一张采购单的一条缺书明细一行；未收到数量与有效在途数量分开。
CREATE OR REPLACE SQL SECURITY INVOKER VIEW v_purchase_item_progress AS
SELECT i.purchase_order_id, i.shortage_id, s.book_no, b.title,
       p.supplier_id, p.status AS purchase_status, i.ordered_qty,
       COALESCE(SUM(m.qty_change),0) AS received_qty,
       i.ordered_qty-COALESCE(SUM(m.qty_change),0) AS remaining_qty,
       CASE WHEN p.status IN ('OPEN','PARTIAL')
            THEN i.ordered_qty-COALESCE(SUM(m.qty_change),0)
            ELSE 0 END AS open_qty
FROM purchase_order_item AS i
JOIN purchase_order AS p ON p.purchase_order_id=i.purchase_order_id
JOIN shortage_record AS s ON s.shortage_id=i.shortage_id
JOIN book AS b ON b.book_no=s.book_no
LEFT JOIN purchase_receipt AS r
       ON r.purchase_order_id=i.purchase_order_id AND r.shortage_id=i.shortage_id
LEFT JOIN stock_movement AS m ON m.movement_id=r.movement_id
GROUP BY i.purchase_order_id, i.shortage_id, s.book_no, b.title,
         p.supplier_id, p.status, i.ordered_qty;

-- 一条缺书记录一行。保留历史记录，已结束记录不产生新的可采购量。
-- 配置尚未初始化时按阈值0处理，不因配置缺行而丢失全部记录。
CREATE OR REPLACE SQL SECURITY INVOKER VIEW v_shortage_overview AS
SELECT x.shortage_id, x.book_no, x.preferred_supplier_id,
       x.manual_requested_qty, x.manual_remaining_qty, x.status,
       x.registered_at, x.closed_at, x.active_flag, x.low_stock,
       x.title, x.stock_qty, x.book_type, x.is_active,
       x.publisher_name, x.supplier_name, x.min_stock_qty, x.stock_gap_qty,
       IF(x.active_flag=1,GREATEST(x.manual_remaining_qty,x.stock_gap_qty),0) AS needed_qty,
       COALESCE(o.open_qty,0) AS open_qty,
       IF(x.active_flag=1,
          GREATEST(GREATEST(x.manual_remaining_qty,x.stock_gap_qty)-COALESCE(o.open_qty,0),0),
          0) AS available_qty
FROM (
    SELECT s.shortage_id, s.book_no, s.preferred_supplier_id,
           s.manual_requested_qty, s.manual_remaining_qty, s.status,
           s.registered_at, s.closed_at, s.active_flag, s.low_stock,
           b.title, b.stock_qty, b.book_type, b.is_active,
           p.publisher_name, sup.supplier_name,
           COALESCE(c.min_stock_qty,0) AS min_stock_qty,
           IF(b.is_active AND COALESCE(c.min_stock_qty,0)>0,
              GREATEST(c.min_stock_qty-b.stock_qty,0),0) AS stock_gap_qty
    FROM shortage_record AS s
    JOIN book AS b ON b.book_no=s.book_no
    JOIN publisher AS p ON p.publisher_id=b.publisher_id
    LEFT JOIN supplier AS sup ON sup.supplier_id=s.preferred_supplier_id
    LEFT JOIN inventory_policy AS c ON c.policy_id=1
) AS x
LEFT JOIN (
    SELECT shortage_id, SUM(open_qty) AS open_qty
    FROM v_purchase_item_progress
    GROUP BY shortage_id
) AS o ON o.shortage_id=x.shortage_id;

-- 一订单一行。订购与发货分别聚合后连接，分批发货不会倍增订单金额。
-- READY已扣库存，计入prepared_qty；只有DISPATCHED计入dispatched_qty。
-- 每个订单分别聚合，配合Mapper先分页，避免先物化全库明细汇总。
CREATE OR REPLACE SQL SECURITY INVOKER VIEW v_order_summary AS
SELECT o.order_id, o.customer_id, o.request_no, o.status,
       o.shipping_address, o.discount_percent, o.ordered_at,
       COALESCE(i.amount,0) AS amount,
       COALESCE(i.ordered_qty,0) AS ordered_qty,
       COALESCE(s.prepared_qty,0) AS prepared_qty,
       COALESCE(s.dispatched_qty,0) AS dispatched_qty
FROM customer_order AS o
LEFT JOIN LATERAL (
    SELECT SUM(oi.ordered_qty*oi.sale_unit_price) AS amount,
           SUM(oi.ordered_qty) AS ordered_qty
    FROM customer_order_item AS oi
    WHERE oi.order_id=o.order_id
) AS i ON TRUE
LEFT JOIN LATERAL (
    SELECT SUM(-m.qty_change) AS prepared_qty,
           SUM(CASE WHEN sh.status='DISPATCHED' THEN -m.qty_change ELSE 0 END) AS dispatched_qty
    FROM shipment_item AS si
    JOIN shipment AS sh ON sh.order_id=si.order_id AND sh.shipment_no=si.shipment_no
    JOIN stock_movement AS m ON m.movement_id=si.movement_id
    WHERE si.order_id=o.order_id
) AS s ON TRUE;

INSERT IGNORE INTO schema_migration(version) VALUES('20261213-bookstore-business-views-v1');
INSERT IGNORE INTO schema_migration(version) VALUES('20261213-bookstore-order-summary-v2');
