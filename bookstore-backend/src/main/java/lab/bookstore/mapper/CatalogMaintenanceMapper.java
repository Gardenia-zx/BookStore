package lab.bookstore.mapper;

import java.util.*;
import org.springframework.stereotype.Repository;
import lab.bookstore.common.StoreSupport;
import lab.bookstore.dto.CatalogRequests.Book;

@Repository
public class CatalogMaintenanceMapper {
    private final JdbcStore db;
    public CatalogMaintenanceMapper(JdbcStore db) { this.db=db; }
    public List<Map<String,Object>> list(String query,int page,int size) {
        String value="%"+(query==null?"":query).replace("!","!!").replace("%","!%").replace("_","!_")+"%";
        return db.jdbc.queryForList("SELECT b.*,p.publisher_name FROM book b JOIN publisher p ON p.publisher_id=b.publisher_id WHERE b.book_no LIKE ? ESCAPE '!' OR b.title LIKE ? ESCAPE '!' ORDER BY b.book_no LIMIT ? OFFSET ?",value,value,size,StoreSupport.offset(page,size));
    }
    public Map<String,Object> metadata() {
        return Map.of("authors",db.jdbc.queryForList("SELECT author_id,author_name FROM author ORDER BY author_name,author_id"),
            "publishers",db.jdbc.queryForList("SELECT publisher_id,publisher_name FROM publisher ORDER BY publisher_name"),
            "suppliers",db.jdbc.queryForList("SELECT supplier_id,supplier_name FROM supplier ORDER BY supplier_name"));
    }
    public long publisher(String name) {
        var ids=db.jdbc.queryForList("SELECT publisher_id FROM publisher WHERE publisher_name=? ORDER BY publisher_id LIMIT 1",Long.class,name);
        return ids.isEmpty()?db.insert("INSERT INTO publisher(publisher_name) VALUES(?)",name):ids.get(0);
    }
    public long author(Long id,String name) {
        if(id!=null) {
            var row=db.one("SELECT author_id,author_name FROM author WHERE author_id=?",id);
            if(!name.equals(row.get("author_name"))) throw StoreSupport.badRequest("作者编号与姓名不一致");
            return id;
        }
        var ids=db.jdbc.queryForList("SELECT author_id FROM author WHERE author_name=? ORDER BY author_id",Long.class,name);
        if(ids.size()>1) throw StoreSupport.badRequest("存在同名作者，请选择具体作者编号："+name);
        return ids.isEmpty()?db.insert("INSERT INTO author(author_name) VALUES(?)",name):ids.get(0);
    }
    public void create(Book r,long publisher) { db.jdbc.update("INSERT INTO book(book_no,title,book_type,publisher_id,price,contents,cover_url) VALUES(?,?,?,?,?,?,?)",r.bookNo(),r.title().trim(),r.bookType(),publisher,r.price(),r.contents(),r.coverUrl()); }
    public void update(Book r,long publisher) { db.jdbc.update("UPDATE book SET title=?,book_type=?,publisher_id=?,price=?,contents=?,cover_url=? WHERE book_no=?",r.title().trim(),r.bookType(),publisher,r.price(),r.contents(),r.coverUrl(),r.bookNo()); }
    public void availability(String no,boolean active) { db.jdbc.update("UPDATE book SET is_active=? WHERE book_no=?",active,no); }
    public boolean used(String no) { return Boolean.TRUE.equals(db.jdbc.queryForObject("SELECT EXISTS(SELECT 1 FROM stock_movement WHERE book_no=?) OR EXISTS(SELECT 1 FROM customer_order_item WHERE book_no=?) OR EXISTS(SELECT 1 FROM shortage_record s JOIN purchase_order_item i ON i.shortage_id=s.shortage_id WHERE s.book_no=?)",Boolean.class,no,no,no)); }
    public void relations(Book r,List<Long> authors) {
        db.jdbc.update("DELETE FROM book_author WHERE book_no=?",r.bookNo());
        db.jdbc.update("DELETE FROM book_keyword WHERE book_no=?",r.bookNo());
        db.jdbc.update("DELETE FROM book_volume WHERE book_no=?",r.bookNo());
        for(int i=0;i<authors.size();i++) db.jdbc.update("INSERT INTO book_author VALUES(?,?,?)",r.bookNo(),i+1,authors.get(i));
        for(int i=0;i<r.keywords().size();i++) db.jdbc.update("INSERT INTO book_keyword VALUES(?,?,?)",r.bookNo(),i+1,r.keywords().get(i).trim());
        for(int i=0;i<r.volumes().size();i++) db.jdbc.update("INSERT INTO book_volume VALUES(?,?,?)",r.bookNo(),i+1,r.volumes().get(i).trim());
    }
}
