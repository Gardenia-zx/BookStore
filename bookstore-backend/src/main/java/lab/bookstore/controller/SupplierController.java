package lab.bookstore.controller;

import java.security.Principal;
import java.util.List;
import java.util.Map;
import org.springframework.http.HttpStatus;
import jakarta.validation.Valid;
import org.springframework.web.bind.annotation.*;
import lab.bookstore.service.AccountService;
import lab.bookstore.service.SupplierService;
import lab.bookstore.dto.SupplierRequests;

@RestController
public class SupplierController {
    private final AccountService accounts;
    private final SupplierService suppliers;

    public SupplierController(AccountService accounts, SupplierService suppliers) {
        this.accounts = accounts;
        this.suppliers = suppliers;
    }

    @PostMapping("/api/staff/suppliers")
    @ResponseStatus(HttpStatus.CREATED)
    public Map<String, Long> create(@Valid @RequestBody SupplierRequests.Create request) {
        return Map.of("supplierId", suppliers.create(request));
    }

    @GetMapping("/api/staff/suppliers")
    public List<Map<String, Object>> list(@RequestParam(defaultValue = "0") int page,
                                   @RequestParam(defaultValue = "20") int size) {
        return suppliers.list(page, size);
    }

    @PutMapping("/api/staff/suppliers/{id}")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void update(@PathVariable long id, @Valid @RequestBody SupplierRequests.Profile request) {
        suppliers.update(id, request);
    }

    @GetMapping("/api/staff/suppliers/{id}/catalog")
    public List<Map<String, Object>> published(@PathVariable long id, @RequestParam(defaultValue = "0") int page,
                                        @RequestParam(defaultValue = "20") int size) {
        return suppliers.catalog(id, true, page, size);
    }

    @PutMapping("/api/staff/suppliers/{id}/catalog/{supplierBookNo}/match")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void match(@PathVariable long id, @PathVariable String supplierBookNo,
               @Valid @RequestBody SupplierRequests.Match request) {
        suppliers.match(id, supplierBookNo, request.bookNo());
    }

    @GetMapping("/api/supplier/catalog")
    public List<Map<String, Object>> mine(Principal supplier, @RequestParam(defaultValue = "0") int page,
                                   @RequestParam(defaultValue = "20") int size) {
        return suppliers.catalog(suppliers.forAccount(accounts.id(supplier)), false, page, size);
    }

    @PutMapping("/api/supplier/catalog/{supplierBookNo}")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void publish(Principal supplier, @PathVariable String supplierBookNo,
                 @Valid @RequestBody SupplierRequests.Listing listing) {
        suppliers.publish(suppliers.forAccount(accounts.id(supplier)), supplierBookNo, listing);
    }
}

