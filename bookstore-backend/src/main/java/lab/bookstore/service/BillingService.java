package lab.bookstore.service;

import java.math.BigDecimal;
import java.util.List;
import java.util.Map;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.annotation.Isolation;
import lab.bookstore.mapper.BillingMapper;
import lab.bookstore.dto.BillingRequests.*;
import lab.bookstore.common.StoreSupport;

@Service
public class BillingService {

    private final BillingMapper mapper;

    public BillingService(BillingMapper mapper) {
        this.mapper = mapper;
    }

    public Map<String, Object> lockCustomer(long customerId) {
        return mapper.lockCustomer(customerId);
    }

    public Map<String, Object> grade(long gradeNo) {
        return mapper.grade(gradeNo);
    }

    private boolean withinLimit(String mode, BigDecimal limit, BigDecimal balance) {
        return switch (mode) {
            case "NONE" -> balance.signum() >= 0;
            case "LIMITED" -> limit != null && balance.compareTo(limit.negate()) >= 0;
            case "UNLIMITED" -> true;
            default -> throw new IllegalStateException("未知的透支规则");
        };
    }

    public long postEntry(long customerId, long staffId, String event, String type, BigDecimal delta,
                   BigDecimal newBalance) {
        mapper.updateBalance(customerId, newBalance);
        return mapper.insertEntry(customerId, staffId, event, type, delta, newBalance);
    }

    public Long debitShipment(Map<String, Object> customer, long staffId, String requestNo, BigDecimal amount) {
        if (amount.signum() == 0) {
            return null;
        }
        var newBalance = StoreSupport.money(customer, "balance").subtract(amount);
        var policy = grade(StoreSupport.number(customer, "grade_no"));
        if (!withinLimit((String) policy.get("overdraft_mode"), StoreSupport.money(customer, "credit_limit"), newBalance)) {
            throw StoreSupport.conflict("余额或透支额度不足");
        }
        return postEntry(StoreSupport.number(customer, "customer_id"), staffId, "DEBIT:" + requestNo,
                "SHIPMENT_DEBIT", amount.negate(), newBalance);
    }

    @Transactional(isolation = Isolation.READ_COMMITTED)
    public Map<String, Object> deposit(long customerId, long staffId, Deposit request) {
        var customer = lockCustomer(customerId);
        String event = "DEPOSIT:" + request.receiptNo();
        var existing = mapper.findEvent(event);
        if (!existing.isEmpty()) {
            var entry = existing.get(0);
            if (StoreSupport.number(entry, "customer_id") != customerId
                    || StoreSupport.money(entry, "amount_delta").compareTo(request.amount()) != 0) {
                throw StoreSupport.conflict("入账凭证号已关联其他业务");
            }
            return entry;
        }
        BigDecimal balance = StoreSupport.money(customer, "balance").add(request.amount());
        long entryId = postEntry(customerId, staffId, event, "DEPOSIT", request.amount(), balance);
        return mapper.findEntry(entryId);
    }

    @Transactional(isolation = Isolation.READ_COMMITTED)
    public void adjustCredit(long customerId, Credit change) {
        var customer = lockCustomer(customerId);
        String mode = (String) grade(change.gradeNo()).get("overdraft_mode");
        if ("LIMITED".equals(mode) != (change.creditLimit() != null)) {
            throw StoreSupport.badRequest("只有三级和四级需要设置具体透支额度");
        }
        if (!withinLimit(mode, change.creditLimit(), StoreSupport.money(customer, "balance"))) {
            throw StoreSupport.conflict("当前欠款超过新额度，请先补足款项");
        }
        mapper.adjustCredit(customerId, change);
    }

    public List<Map<String, Object>> history(long customerId, int page, int size) {
        return mapper.history(customerId, page, size);
    }

    public List<Map<String, Object>> customers(int page, int size) {
        return mapper.customers(page, size);
    }
}

