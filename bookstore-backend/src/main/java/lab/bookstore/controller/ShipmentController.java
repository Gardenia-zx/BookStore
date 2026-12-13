package lab.bookstore.controller;

import java.security.Principal;
import java.util.Map;
import jakarta.validation.Valid;
import org.springframework.web.bind.annotation.*;
import lab.bookstore.service.AccountService;
import lab.bookstore.service.ShipmentService;
import lab.bookstore.dto.ShipmentRequests;

@RestController
@RequestMapping("/api/staff/orders/{orderId}/shipments")
public class ShipmentController {
    private final AccountService accounts;
    private final ShipmentService shipments;

    public ShipmentController(AccountService accounts, ShipmentService shipments) {
        this.accounts = accounts;
        this.shipments = shipments;
    }

    @PostMapping
    public Map<String, Object> prepare(Principal staff, @PathVariable long orderId,
                                @Valid @RequestBody ShipmentRequests.Prepare request) {
        return shipments.prepare(accounts.id(staff), orderId, request);
    }

    @PostMapping("/{shipmentNo}/dispatch")
    public Map<String, Object> dispatch(@PathVariable long orderId, @PathVariable long shipmentNo,
                                 @Valid @RequestBody ShipmentRequests.Dispatch request) {
        return shipments.dispatch(orderId, shipmentNo, request);
    }
}

