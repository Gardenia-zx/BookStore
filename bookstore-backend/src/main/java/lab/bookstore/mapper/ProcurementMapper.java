package lab.bookstore.mapper;

import java.util.List;
import java.util.Map;
import org.springframework.stereotype.Repository;
import lab.bookstore.common.StoreSupport;

@Repository
public class ProcurementMapper {
    private final JdbcStore db;
    public ProcurementMapper(JdbcStore db) { this.db=db; }
    public List<Map<String,Object>> byRequest(String request) { return db.jdbc.queryForList("SELECT * FROM purchase_order WHERE request_no=?",request); }
    public long insert(String request,String body,long supplier,long actor) { return db.insert("INSERT INTO purchase_order(supplier_id,request_no,request_body,operator_id) VALUES(?,?,?,?)",supplier,request,body,actor); }
    public void item(long po,long shortage,int qty) { db.jdbc.update("INSERT INTO purchase_order_item(purchase_order_id,shortage_id,ordered_qty) VALUES(?,?,?)",po,shortage,qty); }
    public Map<String,Object> lock(long id) { return db.one("SELECT * FROM purchase_order WHERE purchase_order_id=? FOR UPDATE",id); }
    public Map<String,Object> header(long id) { return db.one("SELECT p.purchase_order_id,p.supplier_id,s.supplier_name,p.status,p.request_no,p.operator_id,p.created_at FROM purchase_order p JOIN supplier s ON s.supplier_id=p.supplier_id WHERE p.purchase_order_id=?",id); }
    public List<Map<String,Object>> items(long id) { return db.jdbc.queryForList("""
        SELECT i.shortage_id,s.book_no,b.title,i.ordered_qty,
          COALESCE((SELECT SUM(m.qty_change) FROM purchase_receipt r JOIN stock_movement m ON m.movement_id=r.movement_id
                    WHERE r.purchase_order_id=i.purchase_order_id AND r.shortage_id=i.shortage_id),0) AS received_qty
        FROM purchase_order_item i JOIN shortage_record s ON s.shortage_id=i.shortage_id JOIN book b ON b.book_no=s.book_no
        WHERE i.purchase_order_id=? ORDER BY s.book_no
        """,id); }
    public List<Map<String,Object>> list(String status,int page,int size) {
        return db.jdbc.queryForList("SELECT p.purchase_order_id,p.supplier_id,s.supplier_name,p.status,p.request_no,p.created_at FROM purchase_order p JOIN supplier s ON s.supplier_id=p.supplier_id WHERE (? IS NULL OR p.status=?) ORDER BY p.purchase_order_id DESC LIMIT ? OFFSET ?",status,status,size,StoreSupport.offset(page,size));
    }
    public void link(long movement,long po,long shortage) { db.jdbc.update("INSERT INTO purchase_receipt(movement_id,purchase_order_id,shortage_id) VALUES(?,?,?)",movement,po,shortage); }
    public void status(long id,String status) { db.jdbc.update("UPDATE purchase_order SET status=? WHERE purchase_order_id=?",status,id); }
}
