package lab.bookstore.service;

import java.security.Principal;
import java.util.Map;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.security.core.userdetails.UserDetails;
import org.springframework.security.core.userdetails.User;
import org.springframework.security.core.userdetails.UsernameNotFoundException;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.http.HttpStatus;
import org.springframework.web.server.ResponseStatusException;
import lab.bookstore.mapper.AccountMapper;
import lab.bookstore.dto.AccountRequests.*;
import lab.bookstore.common.StoreSupport;

@Service
public class AccountService {

    private final AccountMapper mapper;
    private final PasswordEncoder passwords;

    public AccountService(AccountMapper mapper, PasswordEncoder passwords) {
        this.mapper = mapper;
        this.passwords = passwords;
    }

    public long id(Principal principal) {
        return StoreSupport.number(mapper.findId(principal.getName()), "account_id");
    }

    public Map<String, Object> identity(Principal principal) {
        return mapper.findIdentity(principal.getName());
    }

    public long addLogin(String login, String password, String role) {
        if (!login.equals(login.trim())) {
            throw StoreSupport.badRequest("登录 ID 首尾不能有空格");
        }
        return mapper.insertLogin(login, passwords.encode(password), role);
    }

    @Transactional
    public long register(Registration request) {
        long id = addLogin(request.loginId(), request.password(), "CUSTOMER");
        mapper.insertCustomer(id, request);
        return id;
    }

    @Transactional
    public void bootstrap(String login, String password) {
        if (login.isBlank() && password.isEmpty()) {
            return;
        }
        if (login.isBlank() || login.length() > 64 || password.isBlank()
                || password.length() < 12 || password.length() > 128) {
            throw new IllegalStateException("初始化店员需要有效的登录名和 12～128 字符的密码");
        }
        var rows = mapper.findRoles(login);
        if (rows.isEmpty()) {
            addLogin(login, password, "STAFF");
        } else if (!"STAFF".equals(rows.get(0).get("role"))) {
            throw new IllegalStateException("初始化店员的登录名已被其他角色使用");
        }
    }

    public Map<String, Object> profile(long id) {
        return mapper.profile(id);
    }

    public void updateProfile(long id, Profile request) {
        mapper.updateProfile(id, request);
    }

    @Transactional
    public void changePassword(long id, PasswordChange request) {
        String hash = (String) mapper.lockPassword(id).get("password_hash");
        if (!passwords.matches(request.oldPassword(), hash)) {
            throw new ResponseStatusException(HttpStatus.FORBIDDEN, "原密码不正确");
        }
        mapper.updatePassword(id, passwords.encode(request.newPassword()));
    }

    public UserDetails loadUser(String login) {
        var rows = mapper.findLogin(login);
        if (rows.isEmpty()) {
            throw new UsernameNotFoundException("登录失败");
        }
        var account = rows.get(0);
        return User.withUsername((String) account.get("login_id"))
                .password((String) account.get("password_hash"))
                .roles((String) account.get("role")).build();
    }
}

