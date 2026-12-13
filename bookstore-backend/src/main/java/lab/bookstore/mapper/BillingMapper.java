package lab.bookstore.mapper;

import java.math.BigDecimal;
import java.util.List;
import java.util.Map;
import org.springframework.stereotype.Repository;
import lab.bookstore.common.StoreSupport;
import lab.bookstore.dto.BillingRequests.*;

@Repository
public class BillingMapper {
    private final JdbcStore db;

    public BillingMapper(JdbcStore db) {
        this.db = db;
    }

    public Map<String, Object> lockCustomer(long customerId) {
        return db.one("""
                SELECT customer_id, balance, grade_no, credit_limit
                FROM customer WHERE customer_id = ? FOR UPDATE
                """, customerId);
    }

    public Map<String, Object> grade(long gradeNo) {
        return db.one("""
                SELECT grade_no, discount_percent, overdraft_mode FROM credit_grade WHERE grade_no = ?
                """, gradeNo);
    }

    public int updateBalance(long customerId, BigDecimal newBalance) {
        return db.jdbc.update("UPDATE customer SET balance = ? WHERE customer_id = ?", newBalance, customerId);
    }

    public long insertEntry(long customerId, long staffId, String event, String type, BigDecimal delta, BigDecimal newBalance) {
        return db.insert("""
                INSERT INTO customer_account_entry
                    (customer_id, business_event_no, entry_type, amount_delta, balance_after, operator_id)
                VALUES (?, ?, ?, ?, ?, ?)
                """, customerId, event, type, delta, newBalance, staffId);
    }

    public List<Map<String, Object>> findEvent(String event) {
        return db.jdbc.queryForList("""
                SELECT entry_id, customer_id, amount_delta, balance_after FROM customer_account_entry
                WHERE business_event_no = ?
                """, event);
    }

    public Map<String, Object> findEntry(long entryId) {
        return db.one("""
                SELECT entry_id, customer_id, amount_delta, balance_after FROM customer_account_entry
                WHERE entry_id = ?
                """, entryId);
    }

    public int adjustCredit(long customerId, Credit change) {
        return db.jdbc.update("UPDATE customer SET grade_no = ?, credit_limit = ? WHERE customer_id = ?",
                change.gradeNo(), change.creditLimit(), customerId);
    }

    public List<Map<String, Object>> history(long customerId, int page, int size) {
        return db.jdbc.queryForList("""
                SELECT entry_id, business_event_no, entry_type, amount_delta, balance_after, occurred_at
                FROM customer_account_entry WHERE customer_id = ?
                ORDER BY occurred_at DESC, entry_id DESC LIMIT ? OFFSET ?
                """, customerId, size, StoreSupport.offset(page, size));
    }

    public List<Map<String, Object>> customers(int page, int size) {
        return db.jdbc.queryForList("""
                SELECT c.customer_id, a.login_id, c.customer_name, c.balance, c.grade_no, c.credit_limit
                FROM customer c JOIN app_account a ON a.account_id = c.customer_id
                ORDER BY c.customer_id LIMIT ? OFFSET ?
                """, size, StoreSupport.offset(page, size));
    }

}

