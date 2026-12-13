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
        SELECT shortage_id,book_no,title,ordered_qty,received_qty
        FROM v_purchase_item_progress WHERE purchase_order_id=? ORDER BY book_no
        """,id); }
    public List<Map<String,Object>> list(String status,int page,int size) {
        return db.jdbc.queryForList("SELECT p.purchase_order_id,p.supplier_id,s.supplier_name,p.status,p.request_no,p.created_at FROM purchase_order p JOIN supplier s ON s.supplier_id=p.supplier_id WHERE (? IS NULL OR p.status=?) ORDER BY p.purchase_order_id DESC LIMIT ? OFFSET ?",status,status,size,StoreSupport.offset(page,size));
    }
    public void link(long movement,long po,long shortage) { db.jdbc.update("INSERT INTO purchase_receipt(movement_id,purchase_order_id,shortage_id) VALUES(?,?,?)",movement,po,shortage); }
    public void status(long id,String status) { db.jdbc.update("UPDATE purchase_order SET status=? WHERE purchase_order_id=?",status,id); }
}
