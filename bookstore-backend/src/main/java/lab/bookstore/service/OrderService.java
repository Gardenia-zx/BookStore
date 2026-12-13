package lab.bookstore.service;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.annotation.Isolation;
import lab.bookstore.mapper.OrderMapper;
import lab.bookstore.dto.OrderRequests.*;
import lab.bookstore.common.StoreSupport;

@Service
public class OrderService {

    private final OrderMapper mapper;
    private final BillingService billing;

    public OrderService(OrderMapper mapper, BillingService billing) {
        this.mapper = mapper;
        this.billing = billing;
    }

    public static Map<String, Integer> quantities(List<Line> lines) {
        Map<String, Integer> result = new TreeMap<>();
        for (Line line : lines) {
            if (result.putIfAbsent(line.bookNo(), line.quantity()) != null) {
                throw StoreSupport.badRequest("同一请求内有重复书号，请合并数量");
            }
        }
        return result;
    }

    public static Map<String, Integer> rowsToQuantities(List<Map<String, Object>> rows, String quantityColumn) {
        Map<String, Integer> result = new TreeMap<>();
        for (var row : rows) {
            result.put((String) row.get("book_no"), Math.toIntExact(StoreSupport.number(row, quantityColumn)));
        }
        return result;
    }

    @Transactional(isolation = Isolation.READ_COMMITTED)
    public long place(long customerId, Place request) {
        var requested = quantities(request.items());
        var customer = billing.lockCustomer(customerId);
        var existing = mapper.findSubmission(customerId, request.requestNo());
        if (!existing.isEmpty()) {
            var row = existing.get(0);
            long orderId = StoreSupport.number(row, "order_id");
            if (!request.shippingAddress().equals(row.get("shipping_address"))
                    || !requested.equals(rowsToQuantities(mapper.items(orderId), "ordered_qty"))) {
                throw StoreSupport.conflict("下单请求编号已关联其他订单内容");
            }
            return orderId;
        }
        long discount = StoreSupport.number(billing.grade(StoreSupport.number(customer, "grade_no")), "discount_percent");
        long orderId = mapper.insertOrder(customerId, request, discount);
        BigDecimal multiplier = BigDecimal.valueOf(100 - discount, 2);
        for (var item : requested.entrySet()) {
            var book = mapper.findBook(item.getKey());
            if (!item.getKey().equals(book.get("book_no"))) {
                throw StoreSupport.badRequest("请使用目录中的完整书号");
            }
            var price = StoreSupport.money(book, "price");
            var salePrice = price.multiply(multiplier).setScale(2, RoundingMode.HALF_UP);
            mapper.insertItem(orderId, item.getKey(), item.getValue(), price, salePrice);
        }
        return orderId;
    }

    public Map<String, Object> lockOrder(long orderId) {
        return mapper.lockOrder(orderId);
    }

    @Transactional(isolation = Isolation.READ_COMMITTED)
    public void cancel(long customerId, long orderId) {
        mapper.ownedOrder(orderId, customerId);
        billing.lockCustomer(customerId);
        var order = lockOrder(orderId);
        if ("CANCELLED".equals(order.get("status"))) {
            return;
        }
        if (Boolean.TRUE.equals(mapper.hasShipments(orderId))) {
            throw StoreSupport.conflict("订单已经开始备货，不能直接取消");
        }
        mapper.cancel(orderId);
    }

    public List<Map<String, Object>> list(Long customerId, String status, int page, int size) {
        return mapper.list(customerId, status, page, size);
    }

    @Transactional(readOnly = true, isolation = Isolation.REPEATABLE_READ)
    public Map<String, Object> detail(long orderId, Long customerId) {
        var header = mapper.detailHeader(orderId, customerId);
        return Map.of(
                "order", header,
                "items", mapper.detailItems(orderId),
                "shipments", mapper.detailShipments(orderId),
                "shipmentItems", mapper.detailShipmentItems(orderId));
    }
}

