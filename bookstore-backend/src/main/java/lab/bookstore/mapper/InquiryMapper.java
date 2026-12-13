package lab.bookstore.mapper;

import java.util.List;
import java.util.Map;
import org.springframework.stereotype.Repository;
import lab.bookstore.common.StoreSupport;
import lab.bookstore.dto.InquiryRequests.*;

@Repository
public class InquiryMapper {
    private final JdbcStore db;

    public InquiryMapper(JdbcStore db) {
        this.db = db;
    }

    public long create(long customerId, Create request) {
        return db.insert("""
                INSERT INTO book_inquiry(customer_id, requested_book_no, requested_title, requested_qty)
                VALUES (?, ?, ?, ?)
                """, customerId, request.bookNo(), request.title(), request.quantity());
    }

    public List<Map<String, Object>> mine(long customerId, int page, int size) {
        return db.jdbc.queryForList("""
                SELECT * FROM book_inquiry WHERE customer_id = ?
                ORDER BY created_at DESC, inquiry_id DESC LIMIT ? OFFSET ?
                """, customerId, size, StoreSupport.offset(page, size));
    }

    public List<Map<String, Object>> all(int page, int size) {
        return db.jdbc.queryForList("""
                SELECT * FROM book_inquiry ORDER BY created_at DESC, inquiry_id DESC LIMIT ? OFFSET ?
                """, size, StoreSupport.offset(page, size));
    }

    public int reply(long id, Reply request) {
        return db.jdbc.update("""
                UPDATE book_inquiry
                SET status = ?, quoted_unit_price = ?, reply_text = ?, replied_at = CURRENT_TIMESTAMP(6)
                WHERE inquiry_id = ? AND status = 'OPEN'
                """, request.unitPrice() == null ? "CLOSED" : "QUOTED", request.unitPrice(), request.text(), id);
    }

}

