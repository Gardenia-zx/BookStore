package lab.bookstore.mapper;

import java.util.List;
import java.util.Map;
import org.springframework.stereotype.Repository;
import lab.bookstore.common.StoreSupport;
import lab.bookstore.dto.SupplierRequests.*;

@Repository
public class SupplierMapper {
    private final JdbcStore db;

    public SupplierMapper(JdbcStore db) {
        this.db = db;
    }

    public long insertSupplier(Create request) {
        return db.insert("INSERT INTO supplier(supplier_name, contact_info) VALUES (?, ?)",
                request.name(), request.contactInfo());
    }

    public int bindAccount(long supplierId, long accountId) {
        return db.jdbc.update("INSERT INTO supplier_account(supplier_id, account_id) VALUES (?, ?)", supplierId, accountId);
    }

    public Map<String, Object> forAccount(long accountId) {
        return db.one("SELECT supplier_id FROM supplier_account WHERE account_id = ?", accountId);
    }

    public int publish(long supplierId, String supplierBookNo, Listing listing) {
        return db.jdbc.update("""
                INSERT INTO supplier_catalog_entry
                    (supplier_id, supplier_book_no, title, publisher_name, offer_price, available_qty, is_published)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                ON DUPLICATE KEY UPDATE title = ?, publisher_name = ?, offer_price = ?,
                    available_qty = ?, is_published = ?
                """, supplierId, supplierBookNo, listing.title(), listing.publisherName(), listing.offerPrice(),
                listing.availableQty(), listing.published(), listing.title(), listing.publisherName(),
                listing.offerPrice(), listing.availableQty(), listing.published());
    }

    public Map<String, Object> lockListing(long supplierId, String supplierBookNo) {
        return db.one("""
                SELECT supplier_book_no FROM supplier_catalog_entry
                WHERE supplier_id = ? AND supplier_book_no = ? FOR UPDATE
                """, supplierId, supplierBookNo);
    }

    public Map<String, Object> findBook(String bookNo) {
        return db.one("SELECT book_no FROM book WHERE book_no = ? AND is_active = TRUE", bookNo);
    }

    public int match(long supplierId, String supplierBookNo, String bookNo) {
        return db.jdbc.update("""
                UPDATE supplier_catalog_entry SET local_book_no = ?
                WHERE supplier_id = ? AND supplier_book_no = ?
                """, bookNo, supplierId, supplierBookNo);
    }

    public int linkBook(long supplierId, String bookNo) {
        return db.jdbc.update("""
                INSERT INTO book_supplier(book_no, supplier_id) VALUES (?, ?)
                ON DUPLICATE KEY UPDATE supplier_id = book_supplier.supplier_id
                """, bookNo, supplierId);
    }

    public List<Map<String, Object>> catalog(long supplierId, boolean publishedOnly, int page, int size) {
        return db.jdbc.queryForList("""
                SELECT supplier_book_no, local_book_no, title, publisher_name, offer_price, available_qty,
                       is_published, updated_at
                FROM supplier_catalog_entry
                WHERE supplier_id = ? AND (? = FALSE OR is_published = TRUE)
                ORDER BY supplier_book_no LIMIT ? OFFSET ?
                """, supplierId, publishedOnly, size, StoreSupport.offset(page, size));
    }

    public List<Map<String, Object>> list(int page, int size) {
        return db.jdbc.queryForList("""
                SELECT supplier_id, supplier_name, contact_info FROM supplier ORDER BY supplier_id LIMIT ? OFFSET ?
                """, size, StoreSupport.offset(page, size));
    }

    public Map<String, Object> findSupplier(long id) {
        return db.one("SELECT supplier_id FROM supplier WHERE supplier_id = ?", id);
    }

    public int update(long id, Profile request) {
        return db.jdbc.update("UPDATE supplier SET supplier_name = ?, contact_info = ? WHERE supplier_id = ?",
                request.name(), request.contactInfo(), id);
    }

}

