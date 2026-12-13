package lab.bookstore.mapper;

import java.util.List;
import java.util.Map;
import org.springframework.stereotype.Repository;
import lab.bookstore.dto.ShipmentRequests.*;

@Repository
public class ShipmentMapper {
    private final JdbcStore db;

    public ShipmentMapper(JdbcStore db) {
        this.db = db;
    }

    public Map<String, Object> customerOf(long orderId) {
        return db.one("SELECT customer_id FROM customer_order WHERE order_id = ?", orderId);
    }

    public Map<String, Object> header(long orderId, long shipmentNo) {
        return db.one("""
                SELECT s.order_id, s.shipment_no, s.status, s.prepared_at, s.dispatched_at, s.tracking_no,
                       COALESCE(-e.amount_delta, 0) AS amount
                FROM shipment s LEFT JOIN customer_account_entry e ON e.entry_id = s.charge_entry_id
                WHERE s.order_id = ? AND s.shipment_no = ?
                """, orderId, shipmentNo);
    }

    public List<Map<String, Object>> findEvent(String event) {
        return db.jdbc.queryForList("SELECT order_id, shipment_no FROM shipment WHERE business_event_no = ?",
                event);
    }

    public List<Map<String, Object>> items(long orderId, long shipmentNo) {
        return db.jdbc.queryForList("""
                            SELECT i.book_no, -m.qty_change AS qty FROM shipment_item i
                            JOIN stock_movement m ON m.movement_id = i.movement_id
                            WHERE i.order_id = ? AND i.shipment_no = ?
                            """, orderId, shipmentNo);
    }

    public Map<String, Object> orderedItem(long orderId, String bookNo) {
        return db.one("""
                    SELECT book_no, ordered_qty, sale_unit_price FROM customer_order_item
                    WHERE order_id = ? AND book_no = ?
                    """, orderId, bookNo);
    }

    public long allocated(long orderId, String bookNo) {
        return db.jdbc.queryForObject("""
                    SELECT COALESCE(SUM(-m.qty_change), 0) FROM shipment_item si
                    JOIN stock_movement m ON m.movement_id = si.movement_id
                    WHERE si.order_id = ? AND si.book_no = ?
                    """, Long.class, orderId, bookNo);
    }

    public Map<String, Object> lockStock(String bookNo) {
        return db.one("SELECT stock_qty FROM book WHERE book_no = ? FOR UPDATE", bookNo);
    }

    public long nextShipmentNo(long orderId) {
        return db.jdbc.queryForObject("""
                SELECT COALESCE(MAX(shipment_no), 0) + 1 FROM shipment WHERE order_id = ?
                """, Long.class, orderId);
    }

    public int insertShipment(long orderId, long shipmentNo, String event, Long chargeEntry, long staffId) {
        return db.jdbc.update("""
                INSERT INTO shipment(order_id, shipment_no, business_event_no, charge_entry_id, operator_id)
                VALUES (?, ?, ?, ?, ?)
                """, orderId, shipmentNo, event, chargeEntry, staffId);
    }

    public int deductStock(String bookNo, int qty) {
        return db.jdbc.update("""
                    UPDATE book SET stock_qty = stock_qty - ? WHERE book_no = ? AND stock_qty >= ?
                    """, qty, bookNo, qty);
    }

    public long insertMovement(String event, String bookNo, int qty, long staffId) {
        return db.insert("""
                    INSERT INTO stock_movement(business_event_no, book_no, qty_change, operator_id)
                    VALUES (?, ?, ?, ?)
                    """, event, bookNo, -qty, staffId);
    }

    public int insertItem(long orderId, long shipmentNo, String bookNo, long movementId) {
        return db.jdbc.update("""
                    INSERT INTO shipment_item(order_id, shipment_no, book_no, movement_id) VALUES (?, ?, ?, ?)
                    """, orderId, shipmentNo, bookNo, movementId);
    }

    public int dispatch(long orderId, long shipmentNo, String trackingNo) {
        return db.jdbc.update("""
                UPDATE shipment SET status = 'DISPATCHED', dispatched_at = CURRENT_TIMESTAMP(6), tracking_no = ?
                WHERE order_id = ? AND shipment_no = ?
                """, trackingNo, orderId, shipmentNo);
    }

    public Boolean hasUnshippedItems(long orderId) {
        return db.jdbc.queryForObject("""
                SELECT EXISTS (
                    SELECT 1 FROM customer_order_item oi
                    WHERE oi.order_id = ? AND oi.ordered_qty > COALESCE((
                        SELECT SUM(-m.qty_change) FROM shipment_item i
                        JOIN shipment s ON s.order_id = i.order_id AND s.shipment_no = i.shipment_no
                        JOIN stock_movement m ON m.movement_id = i.movement_id
                        WHERE i.order_id = oi.order_id AND i.book_no = oi.book_no AND s.status = 'DISPATCHED'
                    ), 0)
                )
                """, Boolean.class, orderId);
    }

    public int updateOrderStatus(long orderId, String status) {
        return db.jdbc.update("UPDATE customer_order SET status = ? WHERE order_id = ?", status,
                orderId);
    }

}

