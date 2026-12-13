package lab.bookstore.controller;

import java.security.Principal;
import java.util.List;
import java.util.Map;
import org.springframework.http.HttpStatus;
import jakarta.validation.Valid;
import org.springframework.web.bind.annotation.*;
import lab.bookstore.service.AccountService;
import lab.bookstore.service.OrderService;
import lab.bookstore.dto.OrderRequests;

@RestController
public class OrderController {
    private final AccountService accounts;
    private final OrderService orders;

    public OrderController(AccountService accounts, OrderService orders) {
        this.accounts = accounts;
        this.orders = orders;
    }

    @PostMapping("/api/me/orders")
    @ResponseStatus(HttpStatus.CREATED)
    public Map<String, Long> place(Principal customer, @Valid @RequestBody OrderRequests.Place request) {
        return Map.of("orderId", orders.place(accounts.id(customer), request));
    }

    @GetMapping("/api/me/orders")
    public List<Map<String, Object>> mine(Principal customer, @RequestParam(defaultValue = "0") int page,
                                   @RequestParam(defaultValue = "20") int size) {
        return orders.list(accounts.id(customer), null, page, size);
    }

    @GetMapping("/api/me/orders/{id}")
    public Map<String, Object> detail(Principal customer, @PathVariable long id) {
        return orders.detail(id, accounts.id(customer));
    }

    @PostMapping("/api/me/orders/{id}/cancel")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void cancel(Principal customer, @PathVariable long id) {
        orders.cancel(accounts.id(customer), id);
    }

    @GetMapping("/api/staff/orders")
    public List<Map<String, Object>> all(@RequestParam(required = false) String status,
                                  @RequestParam(defaultValue = "0") int page,
                                  @RequestParam(defaultValue = "20") int size) {
        return orders.list(null, status, page, size);
    }

    @GetMapping("/api/staff/orders/{id}")
    public Map<String, Object> staffDetail(@PathVariable long id) {
        return orders.detail(id, null);
    }
}

