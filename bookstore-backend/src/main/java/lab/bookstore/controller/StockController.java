package lab.bookstore.controller;

import java.security.Principal;
import java.util.*;
import jakarta.validation.Valid;
import org.springframework.web.bind.annotation.*;
import lab.bookstore.dto.StockRequests.*;
import lab.bookstore.service.*;

@RestController
@RequestMapping("/api/staff")
public class StockController {
    private final StockService stock;
    private final AccountService accounts;
    public StockController(StockService stock,AccountService accounts) { this.stock=stock;this.accounts=accounts; }
    @GetMapping("/inventory/policy") public Map<String,Object> policy() { return stock.policy(); }
    @PutMapping("/inventory/policy") public Map<String,Object> policy(@Valid @RequestBody Policy request) { return stock.policy(request); }
    @GetMapping("/inventory/receipts") public List<Map<String,Object>> receipts(@RequestParam(defaultValue="0") int page,@RequestParam(defaultValue="20") int size) { return stock.receipts(page,size); }
    @GetMapping("/inventory/receipts/{id}") public Map<String,Object> receipt(@PathVariable long id) { return stock.receipt(id); }
    @PostMapping("/inventory/receipts") public Map<String,Object> receive(Principal actor,@Valid @RequestBody Receipt request) { return stock.receive(accounts.id(actor),request); }
    @GetMapping("/inventory/movements") public List<Map<String,Object>> movements(@RequestParam(required=false) String bookNo,@RequestParam(defaultValue="0") int page,@RequestParam(defaultValue="20") int size) { return stock.movements(bookNo,page,size); }
    @GetMapping("/shortages") public List<Map<String,Object>> shortages(@RequestParam(required=false) String status,@RequestParam(defaultValue="0") int page,@RequestParam(defaultValue="20") int size) { return stock.shortages(status,page,size); }
    @PostMapping("/shortages") public Map<String,Object> register(Principal actor,@Valid @RequestBody Register request) { return stock.register(accounts.id(actor),request); }
    @PutMapping("/shortages/{id}") public Map<String,Object> edit(@PathVariable long id,@Valid @RequestBody EditShortage request) { return stock.edit(id,request,false); }
    @PostMapping("/shortages/{id}/cancel") public Map<String,Object> cancel(@PathVariable long id) { return stock.edit(id,new EditShortage(0,null),true); }
    @GetMapping("/purchases") public List<Map<String,Object>> purchases(@RequestParam(required=false) String status,@RequestParam(defaultValue="0") int page,@RequestParam(defaultValue="20") int size) { return stock.purchases(status,page,size); }
    @GetMapping("/purchases/{id}") public Map<String,Object> purchase(@PathVariable long id) { return stock.purchase(id); }
    @PostMapping("/purchases") public Map<String,Object> purchase(Principal actor,@Valid @RequestBody Purchase request) { return stock.purchase(accounts.id(actor),request); }
    @PostMapping("/purchases/{id}/receipts") public Map<String,Object> receivePurchase(Principal actor,@PathVariable long id,@Valid @RequestBody Receipt request) { return stock.receivePurchase(accounts.id(actor),id,request); }
    @PostMapping("/purchases/{id}/close") public Map<String,Object> closePurchase(@PathVariable long id) { return stock.closePurchase(id); }
}
