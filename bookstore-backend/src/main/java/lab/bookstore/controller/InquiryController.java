package lab.bookstore.controller;

import java.security.Principal;
import java.util.List;
import java.util.Map;
import org.springframework.http.HttpStatus;
import jakarta.validation.Valid;
import org.springframework.web.bind.annotation.*;
import lab.bookstore.service.AccountService;
import lab.bookstore.service.InquiryService;
import lab.bookstore.dto.InquiryRequests;
import lab.bookstore.dto.InquiryRequests.*;

@RestController
public class InquiryController {
    private final AccountService accounts;
    private final InquiryService inquiries;

    public InquiryController(AccountService accounts, InquiryService inquiries) {
        this.accounts = accounts;
        this.inquiries = inquiries;
    }

    @PostMapping("/api/me/inquiries")
    @ResponseStatus(HttpStatus.CREATED)
    public Map<String, Long> create(Principal customer, @Valid @RequestBody Create request) {
        return Map.of("inquiryId", inquiries.create(accounts.id(customer), request));
    }

    @GetMapping("/api/me/inquiries")
    public List<Map<String, Object>> mine(Principal customer, @RequestParam(defaultValue = "0") int page,
                                   @RequestParam(defaultValue = "20") int size) {
        return inquiries.mine(accounts.id(customer), page, size);
    }

    @GetMapping("/api/staff/inquiries")
    public List<Map<String, Object>> all(@RequestParam(defaultValue = "0") int page,
                                  @RequestParam(defaultValue = "20") int size) {
        return inquiries.all(page, size);
    }

    @PutMapping("/api/staff/inquiries/{id}/reply")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void reply(@PathVariable long id, @Valid @RequestBody Reply request) {
        inquiries.reply(id, request);
    }
}

