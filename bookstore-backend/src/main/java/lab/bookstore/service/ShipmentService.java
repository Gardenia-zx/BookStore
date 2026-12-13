package lab.bookstore.service;

import java.math.BigDecimal;
import java.util.Map;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.annotation.Isolation;
import lab.bookstore.mapper.ShipmentMapper;
import lab.bookstore.dto.ShipmentRequests.*;
import lab.bookstore.common.StoreSupport;

@Service
public class ShipmentService {

    private final ShipmentMapper mapper;
    private final OrderService orders;
    private final BillingService billing;
    private final StockService stock;

    public ShipmentService(ShipmentMapper mapper, OrderService orders, BillingService billing, StockService stock) {
        this.mapper=mapper;this.orders=orders;this.billing=billing;this.stock=stock;
    }

    private long customerOf(long orderId) {
        return StoreSupport.number(mapper.customerOf(orderId),
                "customer_id");
    }

    private Map<String, Object> header(long orderId, long shipmentNo) {
        return mapper.header(orderId, shipmentNo);
    }

    @Transactional(isolation = Isolation.READ_COMMITTED)
    public Map<String, Object> prepare(long staffId, long orderId, Prepare request) {
        var quantities = OrderService.quantities(request.items());
        var customer = billing.lockCustomer(customerOf(orderId));
        var order = orders.lockOrder(orderId);
        var event = "SHIP:" + request.requestNo();

        var existing = mapper.findEvent(event);
        if (!existing.isEmpty()) {
            var row = existing.get(0);
            long shipmentNo = StoreSupport.number(row, "shipment_no");
            if (StoreSupport.number(row, "order_id") != orderId || !quantities.equals(OrderService.rowsToQuantities(
                    mapper.items(orderId, shipmentNo), "qty"))) {
                throw StoreSupport.conflict("发货业务编号已关联其他请求");
            }
            return header(orderId, shipmentNo);
        }
        if ("CANCELLED".equals(order.get("status")) || "SHIPPED".equals(order.get("status"))) {
            throw StoreSupport.conflict("订单当前不能备货");
        }

        BigDecimal amount = BigDecimal.ZERO;
        for (var item : quantities.entrySet()) {
            String bookNo = item.getKey();
            int qty = item.getValue();
            var ordered = mapper.orderedItem(orderId, bookNo);
            if (!bookNo.equals(ordered.get("book_no"))) {
                throw StoreSupport.badRequest("请使用订单中的完整书号");
            }
            long allocated = mapper.allocated(orderId, bookNo);
            if (qty > StoreSupport.number(ordered, "ordered_qty") - allocated) {
                throw StoreSupport.conflict("数量超过该书待备货数量：" + bookNo);
            }
            var stock = mapper.lockStock(bookNo);
            if (StoreSupport.number(stock, "stock_qty") < qty) {
                throw StoreSupport.conflict("库存不足：" + bookNo);
            }
            amount = amount.add(StoreSupport.money(ordered, "sale_unit_price").multiply(BigDecimal.valueOf(qty)));
        }

        var chargeEntry = billing.debitShipment(customer, staffId, request.requestNo(), amount);
        long shipmentNo = mapper.nextShipmentNo(orderId);
        mapper.insertShipment(orderId, shipmentNo, event, chargeEntry, staffId);

        int lineNo = 0;
        for (var item : quantities.entrySet()) {
            String bookNo = item.getKey();
            int qty = item.getValue();
            if (mapper.deductStock(bookNo, qty) != 1) {
                throw StoreSupport.conflict("库存不足：" + bookNo);
            }
            long movementId = mapper.insertMovement("OUT:" + request.requestNo() + ":" + (++lineNo), bookNo, qty, staffId);
            mapper.insertItem(orderId, shipmentNo, bookNo, movementId);
            stock.reconcile(bookNo);
        }
        return header(orderId, shipmentNo);
    }

    @Transactional(isolation = Isolation.READ_COMMITTED)
    public Map<String, Object> dispatch(long orderId, long shipmentNo, Dispatch request) {
        orders.lockOrder(orderId);
        var shipment = header(orderId, shipmentNo);
        if ("DISPATCHED".equals(shipment.get("status"))) {
            if (request.trackingNo() != null && !request.trackingNo().equals(shipment.get("tracking_no"))) {
                throw StoreSupport.conflict("该批次已用其他运单号确认交运");
            }
            return shipment;
        }
        mapper.dispatch(orderId, shipmentNo, request.trackingNo());
        boolean open = Boolean.TRUE.equals(mapper.hasUnshippedItems(orderId));
        mapper.updateOrderStatus(orderId, open ? "PARTIAL" : "SHIPPED");
        return header(orderId, shipmentNo);
    }
}

