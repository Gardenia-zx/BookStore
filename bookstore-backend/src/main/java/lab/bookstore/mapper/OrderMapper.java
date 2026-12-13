package lab.bookstore.mapper;

import java.math.BigDecimal;
import java.util.List;
import java.util.Map;
import org.springframework.stereotype.Repository;
import lab.bookstore.common.StoreSupport;
import lab.bookstore.dto.OrderRequests.*;

@Repository
public class OrderMapper {
    private final JdbcStore db;

    public OrderMapper(JdbcStore db) {
        this.db = db;
    }

    public List<Map<String, Object>> findSubmission(long customerId, String requestNo) {
        return db.jdbc.queryForList("""
                SELECT order_id, shipping_address FROM customer_order WHERE customer_id = ? AND request_no = ?
                """, customerId, requestNo);
    }

    public List<Map<String, Object>> items(long orderId) {
        return db.jdbc.queryForList("""
                            SELECT book_no, ordered_qty FROM customer_order_item WHERE order_id = ?
                            """, orderId);
    }

    public long insertOrder(long customerId, Place request, long discount) {
        return db.insert("""
                INSERT INTO customer_order(customer_id, request_no, shipping_address, discount_percent)
                VALUES (?, ?, ?, ?)
                """, customerId, request.requestNo(), request.shippingAddress(), discount);
    }

    public Map<String, Object> findBook(String bookNo) {
        return db.one("SELECT book_no, price FROM book WHERE book_no = ? AND is_active = TRUE FOR UPDATE", bookNo);
    }

    public int insertItem(long orderId, String bookNo, int quantity, BigDecimal price, BigDecimal salePrice) {
        return db.jdbc.update("""
                    INSERT INTO customer_order_item(order_id, book_no, ordered_qty, list_unit_price, sale_unit_price)
                    VALUES (?, ?, ?, ?, ?)
                    """, orderId, bookNo, quantity, price, salePrice);
    }

    public Map<String, Object> lockOrder(long orderId) {
        return db.one("SELECT order_id, customer_id, status FROM customer_order WHERE order_id = ? FOR UPDATE",
                orderId);
    }

    public Map<String, Object> ownedOrder(long orderId, long customerId) {
        return db.one("SELECT order_id FROM customer_order WHERE order_id = ? AND customer_id = ?", orderId, customerId);
    }

    public Boolean hasShipments(long orderId) {
        return db.jdbc.queryForObject(
                "SELECT EXISTS (SELECT 1 FROM shipment WHERE order_id = ?)", Boolean.class, orderId);
    }

    public int cancel(long orderId) {
        return db.jdbc.update("UPDATE customer_order SET status = 'CANCELLED' WHERE order_id = ?", orderId);
    }

    public List<Map<String, Object>> list(Long customerId, String status, int page, int size) {
        return db.jdbc.queryForList("""
                SELECT p.order_id, p.customer_id, p.ordered_at, p.status, p.shipping_address, p.discount_percent,
                       o.amount,o.ordered_qty,o.prepared_qty,o.dispatched_qty
                FROM (
                    SELECT order_id,customer_id,ordered_at,status,shipping_address,discount_percent
                    FROM customer_order
                    WHERE (? IS NULL OR customer_id = ?) AND (? IS NULL OR status = ?)
                    ORDER BY ordered_at DESC,order_id DESC LIMIT ? OFFSET ?
                ) p
                JOIN v_order_summary o ON o.order_id=p.order_id
                ORDER BY p.ordered_at DESC,p.order_id DESC
                """, customerId, customerId, status, status, size, StoreSupport.offset(page, size));
    }

    public Map<String, Object> detailHeader(long orderId, Long customerId) {
        return db.one("""
                SELECT o.* FROM v_order_summary o
                WHERE o.order_id = ? AND (? IS NULL OR o.customer_id = ?)
                """, orderId, customerId, customerId);
    }

    public List<Map<String, Object>> detailItems(long orderId) {
        return db.jdbc.queryForList("""
                        SELECT i.book_no, b.title, i.ordered_qty, i.list_unit_price, i.sale_unit_price
                        FROM customer_order_item i JOIN book b ON b.book_no = i.book_no
                        WHERE i.order_id = ? ORDER BY i.book_no
                        """, orderId);
    }

    public List<Map<String, Object>> detailShipments(long orderId) {
        return db.jdbc.queryForList("""
                        SELECT s.shipment_no, s.status, s.prepared_at, s.dispatched_at, s.tracking_no,
                               COALESCE(-e.amount_delta, 0) AS amount
                        FROM shipment s LEFT JOIN customer_account_entry e ON e.entry_id = s.charge_entry_id
                        WHERE s.order_id = ? ORDER BY s.shipment_no
                        """, orderId);
    }

    public List<Map<String, Object>> detailShipmentItems(long orderId) {
        return db.jdbc.queryForList("""
                        SELECT si.shipment_no, si.book_no, -m.qty_change AS quantity
                        FROM shipment_item si JOIN stock_movement m ON m.movement_id = si.movement_id
                        WHERE si.order_id = ? ORDER BY si.shipment_no, si.book_no
                        """, orderId);
    }

}

