package lab.bookstore.controller;

import java.util.List;
import java.util.Map;
import org.springframework.web.bind.annotation.*;
import lab.bookstore.service.BookService;

@RestController
@RequestMapping("/api/books")
public class BookController {
    private final BookService books;

    public BookController(BookService books) {
        this.books = books;
    }


    /**
     *
     * @param q 统一搜索词，匹配书名、作者、关键词或完整书号
     * @param bookNo 书本号
     * @param title 书名
     * @param publisher 出版社
     * @param keyword 关键词
     * @param author 作者
     * @param authorOrder 作者署名顺序
     * @param fuzzy
     * @param page 分页
     * @param size 页大小
     * @return
     *
     * 查询相关书籍实例
     */
    @GetMapping
    public List<Map<String, Object>> browse(
            @RequestParam(required = false) String q,
            @RequestParam(required = false) String bookNo,
            @RequestParam(required = false) String title,
            @RequestParam(required = false) String publisher,
            @RequestParam(required = false) String keyword,
            @RequestParam(required = false) String author,
            @RequestParam(required = false) Integer authorOrder,
            @RequestParam(defaultValue = "false") boolean fuzzy,
            @RequestParam(defaultValue = "0") int page,
            @RequestParam(defaultValue = "20") int size) {
        return books.browse(q, bookNo, title, publisher, keyword, author, authorOrder, fuzzy, page, size);
    }

    /**
     * 根据书籍ID查询图书
     * @param bookNo
     * @return
     */
    @GetMapping("/{bookNo}")
    public Map<String, Object> detail(@PathVariable String bookNo) {
        return books.detail(bookNo);
    }
}

