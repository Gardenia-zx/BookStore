package lab.bookstore.service;

import java.util.List;
import java.util.Map;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import lab.bookstore.mapper.SupplierMapper;
import lab.bookstore.dto.SupplierRequests.*;
import lab.bookstore.common.StoreSupport;

@Service
public class SupplierService {

    private final SupplierMapper mapper;
    private final AccountService accounts;

    public SupplierService(SupplierMapper mapper, AccountService accounts) {
        this.mapper = mapper;
        this.accounts = accounts;
    }

    @Transactional
    public long create(Create request) {
        long accountId = accounts.addLogin(request.loginId(), request.password(), "SUPPLIER");
        long supplierId = mapper.insertSupplier(request);
        mapper.bindAccount(supplierId, accountId);
        return supplierId;
    }

    public long forAccount(long accountId) {
        return StoreSupport.number(mapper.forAccount(accountId),
                "supplier_id");
    }

    public void publish(long supplierId, String supplierBookNo, Listing listing) {
        validateBookNo(supplierBookNo);
        mapper.publish(supplierId, supplierBookNo, listing);
    }

    @Transactional
    public void match(long supplierId, String supplierBookNo, String bookNo) {
        validateBookNo(supplierBookNo);
        mapper.lockListing(supplierId, supplierBookNo);
        var book = mapper.findBook(bookNo);
        if (!bookNo.equals(book.get("book_no"))) {
            throw StoreSupport.badRequest("请使用目录中的完整书号");
        }
        mapper.match(supplierId, supplierBookNo, bookNo);
        mapper.linkBook(supplierId, bookNo);
    }

    public List<Map<String, Object>> catalog(long supplierId, boolean publishedOnly, int page, int size) {
        return mapper.catalog(supplierId, publishedOnly, page, size);
    }

    private void validateBookNo(String supplierBookNo) {
        if (supplierBookNo.isBlank() || supplierBookNo.length() > 64) {
            throw StoreSupport.badRequest("供应商书号应为 1～64 个字符");
        }
    }

    public List<Map<String, Object>> list(int page, int size) {
        return mapper.list(page, size);
    }

    public void update(long id, Profile request) {
        mapper.findSupplier(id);
        mapper.update(id, request);
    }
}

