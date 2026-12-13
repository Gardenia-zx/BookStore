package lab.bookstore.service;

import java.util.List;
import java.util.Map;
import org.springframework.stereotype.Service;
import lab.bookstore.mapper.InquiryMapper;
import lab.bookstore.dto.InquiryRequests.*;
import lab.bookstore.common.StoreSupport;

@Service
public class InquiryService {
    private final InquiryMapper mapper;

    public InquiryService(InquiryMapper mapper) {
        this.mapper = mapper;
    }

    public long create(long customerId, Create request) {
        if ((request.bookNo() == null || request.bookNo().isBlank())
                && (request.title() == null || request.title().isBlank())) {
            throw StoreSupport.badRequest("请填写书号或书名");
        }
        return mapper.create(customerId, request);
    }

    public List<Map<String, Object>> mine(long customerId, int page, int size) {
        return mapper.mine(customerId, page, size);
    }

    public List<Map<String, Object>> all(int page, int size) {
        return mapper.all(page, size);
    }

    public void reply(long id, Reply request) {
        if (mapper.reply(id, request) != 1) {
            throw StoreSupport.conflict("询价不存在或已处理");
        }
    }
}

