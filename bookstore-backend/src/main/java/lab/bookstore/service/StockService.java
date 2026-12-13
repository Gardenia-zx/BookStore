package lab.bookstore.service;

import java.util.*;
import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Isolation;
import org.springframework.transaction.annotation.Transactional;
import lab.bookstore.common.StoreSupport;
import lab.bookstore.dto.StockRequests.*;
import lab.bookstore.mapper.StockMapper;
import lab.bookstore.mapper.ProcurementMapper;
import static lab.bookstore.common.StoreSupport.*;

@Service
public class StockService {
    private final StockMapper stock;
    private final ProcurementMapper purchases;
    private final ObjectMapper json;
    public StockService(StockMapper stock,ProcurementMapper purchases,ObjectMapper json) {
        this.stock=stock;this.purchases=purchases;this.json=json;
    }
    public static boolean enabled(Object value) { return Boolean.TRUE.equals(value) || value instanceof Number n && n.intValue()==1; }
    private String body(Object value) {
        try { return json.writeValueAsString(value); }
        catch(JsonProcessingException e) { throw new IllegalStateException("无法序列化业务凭证",e); }
    }
    private Map<String,Object> lock(String no) {
        var b=stock.lockBook(no);
        if(!no.equals(b.get("book_no"))) throw badRequest("请使用完整且大小写一致的书号");
        return b;
    }
    private SortedMap<String,Integer> quantities(Receipt request) {
        var result=new TreeMap<String,Integer>();
        for(var line:request.items()) if(result.putIfAbsent(line.bookNo(),line.quantity())!=null) throw badRequest("同一书号请合并为一行");
        return result;
    }
    /** 调用方已按书号排序持有书籍行锁；不得从缺书记录反向加锁书籍。 */
    public void reconcile(String no) {
        stock.markLow(no);
        var active=stock.active(no);
        if(active.isEmpty()) return;
        var row=active.get(0);long id=number(row,"shortage_id");
        stock.status(id,stock.openQuantity(id)>0 ? "PURCHASING" :
            number(row,"manual_remaining_qty")>0 || enabled(row.get("low_stock")) ? "PENDING" : "RESOLVED");
    }
    @Transactional(isolation=Isolation.REPEATABLE_READ)
    public void initialize(int configuredMin) {
        if(configuredMin<0 || configuredMin>1000000) throw new IllegalArgumentException("最低库存应为 0～1000000");
        stock.requireMigration();var books=stock.lockAllBooks();stock.initializePolicy(configuredMin);
        for(var b:books) reconcile((String)b.get("book_no"));
    }
    public Map<String,Object> policy() { return stock.policy(); }
    @Transactional(isolation=Isolation.REPEATABLE_READ)
    public Map<String,Object> policy(Policy request) {
        var books=stock.lockAllBooks();stock.policy(request.minStockQty());
        for(var b:books) reconcile((String)b.get("book_no"));
        return stock.policy();
    }
    @Transactional(readOnly=true,isolation=Isolation.REPEATABLE_READ)
    public List<Map<String,Object>> shortages(String status,int page,int size) {
        if(status!=null && !Set.of("ALL","PENDING","PURCHASING","RESOLVED","CANCELLED").contains(status)) throw badRequest("无效缺书状态");
        var rows=stock.shortages(status,page,size);
        for(var row:rows) { long open=stock.openQuantity(number(row,"shortage_id"));row.put("open_qty",open);row.put("available_qty",Math.max(0,number(row,"needed_qty")-open)); }
        return rows;
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    public Map<String,Object> register(long actor,Register request) {
        var book=lock(request.bookNo());
        var old=stock.registration(request.requestNo());
        if(!old.isEmpty()) {
            var r=old.get(0);
            if(!request.bookNo().equals(r.get("book_no")) || request.quantity()!=number(r,"quantity") ||
                !Objects.equals(request.supplierId(),r.get("preferred_supplier_id")==null?null:number(r,"preferred_supplier_id"))) throw conflict("缺书登记编号已关联其他内容");
            return stock.shortage(number(r,"shortage_id"));
        }
        if(!enabled(book.get("is_active"))) throw conflict("已停用的书目不能登记采购需求");
        stock.supplier(request.supplierId());stock.ensureShortage(request.bookNo());
        long id=number(stock.active(request.bookNo()).get(0),"shortage_id");
        if(stock.addManual(id,request.quantity(),request.supplierId())!=1) throw conflict("缺书累计数量超出范围");
        stock.registration(request.requestNo(),id,request.quantity(),request.supplierId(),actor);
        reconcile(request.bookNo());return stock.shortage(id);
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    public Map<String,Object> edit(long id,EditShortage request,boolean cancel) {
        String no=(String)stock.shortage(id).get("book_no");lock(no);
        var row=stock.lockShortage(id);
        if(cancel && "CANCELLED".equals(row.get("status"))) return row;
        if(!"PENDING".equals(row.get("status")) || stock.openQuantity(id)>0) throw conflict("仅可修改尚未采购的待处理缺书记录");
        stock.supplier(request.supplierId());
        if(stock.editManual(id,cancel?0:request.remainingQty(),request.supplierId())!=1) throw conflict("缺书累计数量超出范围");
        reconcile(no);
        if(cancel && "RESOLVED".equals(stock.shortage(id).get("status"))) stock.status(id,"CANCELLED");
        return stock.shortage(id);
    }
    public Map<String,Object> receipt(long id) { return Map.of("receipt",stock.receipt(id),"items",stock.receiptItems(id)); }
    public List<Map<String,Object>> receipts(int page,int size) { return stock.receipts(page,size); }
    public List<Map<String,Object>> movements(String no,int page,int size) {
        if(no!=null && no.length()>32) throw badRequest("书号过长");
        return stock.movements(no==null || no.isBlank()?null:no,page,size);
    }
    private Map<String,Object> retryReceipt(String request,String body) {
        var old=stock.receiptByRequest(request);
        if(old.isEmpty()) return null;
        if(!body.equals(old.get(0).get("request_body"))) throw conflict("入库批次编号已关联其他内容，请使用原编号重试原请求");
        return receipt(number(old.get(0),"receipt_id"));
    }
    private long postReceipt(long actor,Receipt request,SortedMap<String,Integer> items,String body,Long po,Map<String,Long> shortages) {
        long id=stock.insertReceipt(request.requestNo(),body,po,actor);int line=0;
        for(var e:items.entrySet()) {
            if(stock.increase(e.getKey(),e.getValue())!=1) throw conflict("入库后库存超出允许范围");
            long movement=stock.movement(request.requestNo(),++line,e.getKey(),e.getValue(),actor);
            stock.receiptItem(id,e.getKey(),e.getValue(),movement);
            if(po!=null) purchases.link(movement,po,shortages.get(e.getKey()));
            stock.satisfyManual(e.getKey(),e.getValue());
        }
        return id;
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    public Map<String,Object> receive(long actor,Receipt request) {
        var items=quantities(request);var books=new ArrayList<Map<String,Object>>();
        for(String no:items.keySet()) books.add(lock(no));
        String body=body(Map.of("kind","MANUAL","items",items));
        var retry=retryReceipt(request.requestNo(),body);if(retry!=null) return retry;
        for(var b:books) if(!enabled(b.get("is_active"))) throw conflict("请先启用需要入库的书目");
        long id=postReceipt(actor,request,items,body,null,Map.of());
        items.keySet().forEach(this::reconcile);return receipt(id);
    }
    public List<Map<String,Object>> purchases(String status,int page,int size) {
        if(status!=null && !Set.of("OPEN","PARTIAL","RECEIVED","CLOSED").contains(status)) throw badRequest("无效采购状态");
        return purchases.list(status,page,size);
    }
    @Transactional(readOnly=true,isolation=Isolation.REPEATABLE_READ)
    public Map<String,Object> purchase(long id) { return Map.of("purchase",purchases.header(id),"items",purchases.items(id)); }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    public Map<String,Object> purchase(long actor,Purchase request) {
        var qty=new TreeMap<Long,Integer>();var byBook=new TreeMap<String,Long>();
        for(var i:request.items()) {
            if(qty.putIfAbsent(i.shortageId(),i.quantity())!=null) throw badRequest("缺书记录不能重复选择");
            String no=(String)stock.shortage(i.shortageId()).get("book_no");
            if(byBook.putIfAbsent(no,i.shortageId())!=null) throw badRequest("同一书号只能选择一条有效缺书记录");
        }
        for(String no:byBook.keySet()) lock(no);
        String body=body(Map.of("supplierId",request.supplierId(),"items",qty));
        var old=purchases.byRequest(request.requestNo());
        if(!old.isEmpty()) {
            if(!body.equals(old.get(0).get("request_body"))) throw conflict("采购编号已关联其他内容");
            return purchase(number(old.get(0),"purchase_order_id"));
        }
        stock.supplier(request.supplierId());
        long min=number(stock.policy(),"min_stock_qty");
        for(var e:byBook.entrySet()) {
            var b=lock(e.getKey());var s=stock.lockShortage(e.getValue());
            if(!enabled(b.get("is_active")) || !Set.of("PENDING","PURCHASING").contains(s.get("status"))) throw conflict("书目停用或缺书记录已结束");
            long need=Math.max(number(s,"manual_remaining_qty"),min>0?Math.max(0,min-number(b,"stock_qty")):0);
            if(qty.get(e.getValue())>Math.max(0,need-stock.openQuantity(e.getValue()))) throw conflict("采购数量超过尚未覆盖的缺书需求："+e.getKey());
        }
        long id=purchases.insert(request.requestNo(),body,request.supplierId(),actor);
        qty.forEach((s,q)->purchases.item(id,s,q));byBook.keySet().forEach(this::reconcile);
        return purchase(id);
    }
    private List<Map<String,Object>> lockPurchaseBooks(long po) {
        var items=purchases.items(po);
        if(items.isEmpty()) { purchases.header(po);throw conflict("采购单没有明细"); }
        var names=new TreeSet<String>();for(var i:items) names.add((String)i.get("book_no"));
        for(String no:names) lock(no);
        return items;
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    public Map<String,Object> receivePurchase(long actor,long po,Receipt request) {
        lockPurchaseBooks(po);var header=purchases.lock(po);var lines=purchases.items(po);var qty=quantities(request);
        String body=body(Map.of("purchaseId",po,"items",qty));
        var retry=retryReceipt(request.requestNo(),body);if(retry!=null) return retry;
        if(!Set.of("OPEN","PARTIAL").contains(header.get("status"))) throw conflict("该采购单已完成或关闭，不能继续入库");
        var shortageIds=new TreeMap<String,Long>();
        for(var i:lines) {
            String no=(String)i.get("book_no");shortageIds.put(no,number(i,"shortage_id"));
            if(qty.getOrDefault(no,0)>number(i,"ordered_qty")-number(i,"received_qty")) throw conflict("到货数量超过采购单剩余数量："+no);
        }
        if(!shortageIds.keySet().containsAll(qty.keySet())) throw badRequest("只能接收该采购单中的书籍");
        long id=postReceipt(actor,request,qty,body,po,shortageIds);
        boolean complete=purchases.items(po).stream().allMatch(i->number(i,"ordered_qty")==number(i,"received_qty"));
        purchases.status(po,complete?"RECEIVED":"PARTIAL");shortageIds.keySet().forEach(this::reconcile);
        return receipt(id);
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    public Map<String,Object> closePurchase(long po) {
        var lines=lockPurchaseBooks(po);var p=purchases.lock(po);
        if("CLOSED".equals(p.get("status"))) return purchase(po);
        if("RECEIVED".equals(p.get("status"))) throw conflict("已全部到货的采购单无需关闭");
        purchases.status(po,"CLOSED");for(var i:lines) reconcile((String)i.get("book_no"));return purchase(po);
    }
}
