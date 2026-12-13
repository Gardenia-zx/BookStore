package lab.bookstore.controller;

import java.util.*;
import jakarta.validation.Valid;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.*;
import lab.bookstore.dto.CatalogRequests.*;
import lab.bookstore.service.CatalogMaintenanceService;

@RestController
@RequestMapping("/api/staff/books")
public class CatalogMaintenanceController {
    private final CatalogMaintenanceService books;
    public CatalogMaintenanceController(CatalogMaintenanceService books) { this.books=books; }
    @GetMapping public List<Map<String,Object>> list(@RequestParam(required=false) String q,@RequestParam(defaultValue="0") int page,@RequestParam(defaultValue="20") int size) { return books.list(q,page,size); }
    @GetMapping("/metadata") public Map<String,Object> metadata() { return books.metadata(); }
    @GetMapping("/{no}") public Map<String,Object> detail(@PathVariable String no) { return books.detail(no); }
    @PostMapping @ResponseStatus(HttpStatus.CREATED) public Map<String,Object> create(@Valid @RequestBody Book request) { return books.save(request.bookNo(),request,true); }
    @PutMapping("/{no}") public Map<String,Object> edit(@PathVariable String no,@Valid @RequestBody Book request) { return books.save(no,request,false); }
    @PutMapping("/{no}/availability") public Map<String,Object> availability(@PathVariable String no,@Valid @RequestBody Availability request) { return books.availability(no,request.active()); }
}
