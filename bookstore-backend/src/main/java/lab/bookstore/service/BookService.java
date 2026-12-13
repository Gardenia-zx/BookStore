package lab.bookstore.service;

import java.util.List;
import java.util.Map;
import org.springframework.stereotype.Service;
import lab.bookstore.mapper.BookMapper;
import lab.bookstore.common.StoreSupport;

@Service
public class BookService {
    private final BookMapper mapper;

    public BookService(BookMapper mapper) {
        this.mapper = mapper;
    }

    public List<Map<String, Object>> browse(String q, String bookNo, String title, String publisher,
            String keyword, String author, Integer authorOrder, boolean fuzzy, int page, int size) {
        if (authorOrder != null && (authorOrder < 1 || authorOrder > 4)) {
            throw StoreSupport.badRequest("作者署名顺序应为 1～4");
        }
        for (String value : new String[] {q, bookNo, title, publisher, keyword, author}) {
            if (value != null && value.length() > 255) {
                throw StoreSupport.badRequest("查询条件过长");
            }
        }
        return mapper.browse(q == null ? null : q.strip(), bookNo, title, publisher, keyword, author, authorOrder, fuzzy, page, size);
    }

    @org.springframework.transaction.annotation.Transactional(readOnly=true,isolation=org.springframework.transaction.annotation.Isolation.REPEATABLE_READ)
    public Map<String, Object> detail(String bookNo) {
        return Map.of(
                "book", mapper.detailHeader(bookNo),
                "authors", mapper.authors(bookNo),
                "keywords", mapper.keywords(bookNo),
                "volumes", mapper.volumes(bookNo));
    }
}

