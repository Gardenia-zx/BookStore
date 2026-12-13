package lab.bookstore.service;

import java.net.URI;
import java.util.*;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.*;
import lab.bookstore.dto.CatalogRequests.Book;
import lab.bookstore.mapper.*;
import static lab.bookstore.common.StoreSupport.*;

@Service
public class CatalogMaintenanceService {
    private final CatalogMaintenanceMapper mapper;
    private final BookMapper books;
    private final StockMapper stock;
    private final StockService inventory;
    public CatalogMaintenanceService(CatalogMaintenanceMapper mapper,BookMapper books,StockMapper stock,StockService inventory) {
        this.mapper=mapper;this.books=books;this.stock=stock;this.inventory=inventory;
    }
    public List<Map<String,Object>> list(String q,int page,int size) {
        if(q!=null && q.length()>255) throw badRequest("查询条件过长");
        return mapper.list(q,page,size);
    }
    public Map<String,Object> metadata() { return mapper.metadata(); }
    @Transactional(readOnly=true,isolation=Isolation.REPEATABLE_READ)
    public Map<String,Object> detail(String no) { return Map.of("book",books.staffHeader(no),"authors",books.authors(no),"keywords",books.keywords(no),"volumes",books.volumes(no)); }
    private void validate(Book r) {
        if(r.contents()!=null && r.contents().getBytes(java.nio.charset.StandardCharsets.UTF_8).length>65535) throw badRequest("章节目录内容过长");
        if("SET".equals(r.bookType()) && r.volumes().size()<2) throw badRequest("套书至少需要两册，库存按整套计算");
        if("SINGLE".equals(r.bookType()) && !r.volumes().isEmpty()) throw badRequest("单册书不能填写套书分册");
        if(r.keywords().stream().map(String::trim).distinct().count()!=r.keywords().size()) throw badRequest("关键字不能重复");
        if(r.coverUrl()!=null && !r.coverUrl().isBlank()) {
            try {
                var uri=URI.create(r.coverUrl());
                boolean remote=Set.of("http","https").contains(Objects.toString(uri.getScheme(),"").toLowerCase(Locale.ROOT)) && uri.getHost()!=null;
                if(!remote && !(r.coverUrl().startsWith("/assets/") && !r.coverUrl().contains(".."))) throw badRequest("封面请填写 http/https 地址或 /assets/ 下的路径");
            } catch(IllegalArgumentException e) { throw badRequest("封面地址无效"); }
        }
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    public Map<String,Object> save(String no,Book r,boolean create) {
        if(!r.bookNo().equals(no)) throw badRequest("书号创建后不能修改");
        validate(r);
        if(!create) {
            var b=stock.lockBook(no);
            if(!no.equals(b.get("book_no"))) throw badRequest("书号大小写不一致");
            if(!r.bookType().equals(b.get("book_type")) && (number(b,"stock_qty")>0 || mapper.used(no))) throw conflict("已有库存或业务记录，不能改变单册/整套计量方式");
        }
        var ids=new ArrayList<Long>();
        for(var a:r.authors()) ids.add(mapper.author(a.id(),a.name().trim()));
        if(new HashSet<>(ids).size()!=ids.size()) throw badRequest("同一作者不能重复署名");
        long publisher=mapper.publisher(r.publisherName().trim());
        if(create) mapper.create(r,publisher);else mapper.update(r,publisher);
        mapper.relations(r,ids);inventory.reconcile(no);return detail(no);
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    public Map<String,Object> availability(String no,boolean active) {
        var b=stock.lockBook(no);
        if(!no.equals(b.get("book_no"))) throw badRequest("书号大小写不一致");
        if(!active) for(var s:stock.active(no)) if(number(s,"manual_remaining_qty")>0 || stock.openQuantity(number(s,"shortage_id"))>0) throw conflict("请先处理人工缺书需求和未完成采购，再停用书目");
        mapper.availability(no,active);inventory.reconcile(no);return detail(no);
    }
}
