package lab.bookstore.mapper;

import java.util.List;
import java.util.Map;
import org.springframework.stereotype.Repository;
import lab.bookstore.dto.AccountRequests.*;

@Repository
public class AccountMapper {
    private final JdbcStore db;

    public AccountMapper(JdbcStore db) {
        this.db = db;
    }

    public Map<String, Object> findId(String login) {
        return db.one("SELECT account_id FROM app_account WHERE login_id = ?",
                login);
    }

    public Map<String, Object> findIdentity(String login) {
        return db.one("SELECT account_id, login_id, role FROM app_account WHERE login_id = ?",
                login);
    }

    public long insertLogin(String login, String passwordHash, String role) {
        return db.insert("INSERT INTO app_account(login_id, password_hash, role) VALUES (?, ?, ?)",
                login, passwordHash, role);
    }

    public int insertCustomer(long id, Registration request) {
        return db.jdbc.update("""
                INSERT INTO customer(customer_id, customer_name, address, email)
                VALUES (?, ?, ?, ?)
                """, id, request.name(), request.address(), request.email());
    }

    public List<Map<String, Object>> findRoles(String login) {
        return db.jdbc.queryForList("SELECT role FROM app_account WHERE login_id = ?", login);
    }

    public Map<String, Object> profile(long id) {
        return db.one("""
                SELECT c.customer_id, c.customer_name, c.address, c.email, c.balance, c.credit_limit,
                       g.grade_no, g.discount_percent, g.overdraft_mode
                FROM customer c JOIN credit_grade g ON g.grade_no = c.grade_no
                WHERE c.customer_id = ?
                """, id);
    }

    public int updateProfile(long id, Profile request) {
        return db.jdbc.update("UPDATE customer SET customer_name = ?, address = ?, email = ? WHERE customer_id = ?",
                request.name(), request.address(), request.email(), id);
    }

    public Map<String, Object> lockPassword(long id) {
        return db.one("SELECT password_hash FROM app_account WHERE account_id = ? FOR UPDATE",
                id);
    }

    public int updatePassword(long id, String passwordHash) {
        return db.jdbc.update("UPDATE app_account SET password_hash = ? WHERE account_id = ?",
                passwordHash, id);
    }


    public List<Map<String, Object>> findLogin(String login) {
        return db.jdbc.queryForList(
                "SELECT login_id, password_hash, role FROM app_account WHERE login_id = ?", login);
    }
}

