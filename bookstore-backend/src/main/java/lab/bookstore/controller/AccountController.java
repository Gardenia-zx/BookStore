package lab.bookstore.controller;

import java.security.Principal;
import java.util.Map;
import org.springframework.http.HttpStatus;
import jakarta.validation.Valid;
import jakarta.servlet.http.HttpServletRequest;
import org.springframework.security.web.csrf.CsrfToken;
import org.springframework.web.bind.annotation.*;
import lab.bookstore.service.AccountService;
import lab.bookstore.dto.AccountRequests;

@RestController
public class AccountController {
    private final AccountService accounts;

    public AccountController(AccountService accounts) {
        this.accounts = accounts;
    }

    @GetMapping("/api/auth/csrf")
    CsrfToken csrf(CsrfToken token) {
        return token;
    }

    @GetMapping("/api/auth/me")
    public Map<String, Object> me(Principal principal) {
        return accounts.identity(principal);
    }

    @PostMapping("/api/auth/register")
    @ResponseStatus(HttpStatus.CREATED)
    public Map<String, Long> register(@Valid @RequestBody AccountRequests.Registration request) {
        return Map.of("customerId", accounts.register(request));
    }

    @GetMapping("/api/me/profile")
    public Map<String, Object> profile(Principal principal) {
        return accounts.profile(accounts.id(principal));
    }

    @PutMapping("/api/me/profile")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void update(Principal principal, @Valid @RequestBody AccountRequests.Profile request) {
        accounts.updateProfile(accounts.id(principal), request);
    }

    @PutMapping("/api/auth/password")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void password(Principal principal, HttpServletRequest servletRequest,
                  @Valid @RequestBody AccountRequests.PasswordChange request) {
        accounts.changePassword(accounts.id(principal), request);
        var session = servletRequest.getSession(false);
        if (session != null) {
            session.invalidate();
        }
    }
}

