package lab.bookstore.controller;

import java.security.Principal;
import java.util.List;
import java.util.Map;
import org.springframework.http.HttpStatus;
import jakarta.validation.Valid;
import org.springframework.web.bind.annotation.*;
import lab.bookstore.service.AccountService;
import lab.bookstore.service.BillingService;
import lab.bookstore.dto.BillingRequests;

@RestController
public class BillingController {
    private final AccountService accounts;
    private final BillingService billing;

    public BillingController(AccountService accounts, BillingService billing) {
        this.accounts = accounts;
        this.billing = billing;
    }

    /**
     * 查询全部用户信息
     * @param page
     * @param size
     * @return
     */
    @GetMapping("/api/staff/customers")
    public List<Map<String, Object>> customers(@RequestParam(defaultValue = "0") int page,
                                      @RequestParam(defaultValue = "20") int size) {
        return billing.customers(page, size);
    }

    @PostMapping("/api/staff/customers/{customerId}/deposits")
    public Map<String, Object> deposit(Principal staff, @PathVariable long customerId,
                               @Valid @RequestBody BillingRequests.Deposit request) {
        return billing.deposit(customerId, accounts.id(staff), request);
    }

    @PutMapping("/api/staff/customers/{customerId}/credit")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void credit(@PathVariable long customerId, @Valid @RequestBody BillingRequests.Credit request) {
        billing.adjustCredit(customerId, request);
    }

    @GetMapping("/api/me/account-entries")
    public List<Map<String, Object>> history(Principal customer, @RequestParam(defaultValue = "0") int page,
                                    @RequestParam(defaultValue = "20") int size) {
        return billing.history(accounts.id(customer), page, size);
    }
}

