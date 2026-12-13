package lab.bookstore.mapper;

import java.util.List;
import java.util.Map;
import org.springframework.stereotype.Repository;
import lab.bookstore.common.StoreSupport;

@Repository
public class StockMapper {
    private final JdbcStore db;
    public StockMapper(JdbcStore db) { this.db=db; }
    public void requireMigration() {
        db.one("SELECT version FROM schema_migration WHERE version='20261212-bookstore-operations-v1' FOR UPDATE");
    }
    public void initializePolicy(int value) {
        db.jdbc.update("INSERT INTO inventory_policy(policy_id,min_stock_qty) VALUES(1,?) ON DUPLICATE KEY UPDATE policy_id=1",value);
    }
    public Map<String,Object> policy() { return db.one("SELECT min_stock_qty,updated_at FROM inventory_policy WHERE policy_id=1"); }
    public void policy(int value) { db.jdbc.update("UPDATE inventory_policy SET min_stock_qty=?,updated_at=CURRENT_TIMESTAMP(6) WHERE policy_id=1",value); }
    public Map<String,Object> lockBook(String no) { return db.one("SELECT book_no,stock_qty,is_active,book_type FROM book WHERE book_no=? FOR UPDATE",no); }
    public List<Map<String,Object>> lockAllBooks() { return db.jdbc.queryForList("SELECT book_no FROM book ORDER BY book_no FOR UPDATE"); }
    public void markLow(String no) {
        var b=db.one("SELECT stock_qty,is_active FROM book WHERE book_no=? FOR UPDATE",no);
        db.jdbc.update("CALL sp_mark_low_stock(?,?,?)",no,b.get("stock_qty"),b.get("is_active"));
    }
    public List<Map<String,Object>> active(String no) { return db.jdbc.queryForList("SELECT * FROM shortage_record WHERE book_no=? AND active_flag=1 FOR UPDATE",no); }
    public Map<String,Object> shortage(long id) { return db.one("SELECT * FROM shortage_record WHERE shortage_id=?",id); }
    public Map<String,Object> lockShortage(long id) { return db.one("SELECT * FROM shortage_record WHERE shortage_id=? FOR UPDATE",id); }
    public void ensureShortage(String no) { db.jdbc.update("INSERT INTO shortage_record(book_no) VALUES(?) ON DUPLICATE KEY UPDATE shortage_id=shortage_id",no); }
    public long openQuantity(long id) {
        return db.jdbc.queryForObject("""
            SELECT COALESCE(SUM(i.ordered_qty-COALESCE((SELECT SUM(m.qty_change) FROM purchase_receipt r
            JOIN stock_movement m ON m.movement_id=r.movement_id
            WHERE r.purchase_order_id=i.purchase_order_id AND r.shortage_id=i.shortage_id),0)),0)
            FROM purchase_order_item i JOIN purchase_order p ON p.purchase_order_id=i.purchase_order_id
            WHERE i.shortage_id=? AND p.status IN ('OPEN','PARTIAL')
            """,Long.class,id);
    }
    public void status(long id,String status) { db.jdbc.update("UPDATE shortage_record SET status=?,closed_at=IF(? IN ('RESOLVED','CANCELLED'),CURRENT_TIMESTAMP(6),NULL) WHERE shortage_id=?",status,status,id); }
    public int addManual(long id,int qty,Long supplier) {
        return db.jdbc.update("UPDATE shortage_record SET manual_requested_qty=manual_requested_qty+?,manual_remaining_qty=manual_remaining_qty+?,preferred_supplier_id=COALESCE(?,preferred_supplier_id) WHERE shortage_id=? AND manual_requested_qty<=2147483647-?",qty,qty,supplier,id,qty);
    }
    public int editManual(long id,int qty,Long supplier) { return db.jdbc.update("UPDATE shortage_record SET manual_requested_qty=manual_requested_qty-manual_remaining_qty+?,manual_remaining_qty=?,preferred_supplier_id=? WHERE shortage_id=? AND manual_requested_qty-manual_remaining_qty<=2147483647-?",qty,qty,supplier,id,qty); }
    public void satisfyManual(String no,int qty) { db.jdbc.update("UPDATE shortage_record SET manual_remaining_qty=GREATEST(0,manual_remaining_qty-?) WHERE book_no=? AND active_flag=1",qty,no); }
    public List<Map<String,Object>> registration(String request) { return db.jdbc.queryForList("SELECT r.*,s.book_no FROM shortage_registration r JOIN shortage_record s ON s.shortage_id=r.shortage_id WHERE r.request_no=?",request); }
    public void registration(String request,long id,int qty,Long supplier,long actor) { db.jdbc.update("INSERT INTO shortage_registration(request_no,shortage_id,quantity,preferred_supplier_id,operator_id) VALUES(?,?,?,?,?)",request,id,qty,supplier,actor); }
    public void supplier(Long id) { if(id!=null) db.one("SELECT supplier_id FROM supplier WHERE supplier_id=?",id); }
    public List<Map<String,Object>> shortages(String status,int page,int size) {
        var args=new java.util.ArrayList<Object>();
        String where="";
        if(status==null || status.isBlank()) where=" WHERE s.active_flag=1";
        else if(!status.equals("ALL")) { where=" WHERE s.status=?";args.add(status); }
        args.add(size);args.add(StoreSupport.offset(page,size));
        return db.jdbc.queryForList("""
            SELECT s.*,b.title,b.stock_qty,b.book_type,b.is_active,p.publisher_name,sup.supplier_name,
              IF(s.active_flag=1,GREATEST(s.manual_remaining_qty,IF(b.is_active AND c.min_stock_qty>0,GREATEST(0,c.min_stock_qty-b.stock_qty),0)),0) AS needed_qty
            FROM shortage_record s JOIN book b ON b.book_no=s.book_no JOIN publisher p ON p.publisher_id=b.publisher_id
            LEFT JOIN supplier sup ON sup.supplier_id=s.preferred_supplier_id CROSS JOIN inventory_policy c
            """+where+" ORDER BY s.registered_at DESC,s.shortage_id DESC LIMIT ? OFFSET ?",args.toArray());
    }
    public List<Map<String,Object>> receiptByRequest(String no) { return db.jdbc.queryForList("SELECT * FROM stock_receipt WHERE request_no=?",no); }
    public long insertReceipt(String request,String body,Long purchase,long actor) { return db.insert("INSERT INTO stock_receipt(request_no,request_body,purchase_order_id,operator_id) VALUES(?,?,?,?)",request,body,purchase,actor); }
    public int increase(String no,int qty) { return db.jdbc.update("UPDATE book SET stock_qty=stock_qty+? WHERE book_no=? AND stock_qty<=2147483647-?",qty,no,qty); }
    public long movement(String request,int line,String no,int qty,long actor) { return db.insert("INSERT INTO stock_movement(business_event_no,book_no,qty_change,operator_id) VALUES(?,?,?,?)","IN:"+request+":"+line,no,qty,actor); }
    public void receiptItem(long id,String no,int qty,long movement) { db.jdbc.update("INSERT INTO stock_receipt_item VALUES(?,?,?,?)",id,no,qty,movement); }
    public Map<String,Object> receipt(long id) { return db.one("SELECT receipt_id,request_no,purchase_order_id,operator_id,created_at FROM stock_receipt WHERE receipt_id=?",id); }
    public List<Map<String,Object>> receiptItems(long id) { return db.jdbc.queryForList("SELECT i.*,b.title FROM stock_receipt_item i JOIN book b ON b.book_no=i.book_no WHERE receipt_id=? ORDER BY i.book_no",id); }
    public List<Map<String,Object>> receipts(int page,int size) { return db.jdbc.queryForList("SELECT receipt_id,request_no,purchase_order_id,operator_id,created_at FROM stock_receipt ORDER BY receipt_id DESC LIMIT ? OFFSET ?",size,StoreSupport.offset(page,size)); }
    public List<Map<String,Object>> movements(String no,int page,int size) { return db.jdbc.queryForList("SELECT m.*,b.title,b.book_type FROM stock_movement m JOIN book b ON b.book_no=m.book_no WHERE (? IS NULL OR m.book_no=?) ORDER BY m.movement_id DESC LIMIT ? OFFSET ?",no,no,size,StoreSupport.offset(page,size)); }
}
