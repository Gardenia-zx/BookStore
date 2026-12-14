package lab.bookstore.mapper;

import java.util.List;
import java.util.Map;
import java.util.ArrayList;
import org.springframework.stereotype.Repository;
import lab.bookstore.common.StoreSupport;

@Repository
public class BookMapper {
    private final JdbcStore db;

    public BookMapper(JdbcStore db) {
        this.db = db;
    }

    public List<Map<String, Object>> browse(String q, String bookNo, String title, String publisher,
            String keyword, String author, Integer authorOrder, boolean fuzzy, int page, int size) {
        var sql = new StringBuilder("""
                SELECT b.book_no, b.title, b.book_type, b.price, b.stock_qty, b.cover_url, b.publisher_name
                FROM
                """);
        var parameters = new ArrayList<Object>();
        String compact = q == null ? "" : q.replaceAll("[\\s-]", "");
        boolean isbn = compact.matches("(?:978|979)[0-9]{10}");
        if (q != null && !q.isBlank() && !isbn) {
            // 各分支独立匹配书号并去重；不在分支中截取，保持附加筛选和任意页语义。
            sql.append("""
                    (
                        SELECT book_no FROM book WHERE book_no = ?
                        UNION
                        SELECT book_no FROM book WHERE title LIKE ? ESCAPE '!'
                        UNION
                        SELECT ba.book_no FROM author a
                        JOIN book_author ba ON ba.author_id = a.author_id
                        WHERE a.author_name LIKE ? ESCAPE '!'
                        UNION
                        SELECT book_no FROM book_keyword WHERE keyword_text LIKE ? ESCAPE '!'
                    ) matched
                    STRAIGHT_JOIN v_book_catalog b ON b.book_no = matched.book_no
                    """);
            parameters.add(q);
            String pattern = containsPattern(q);
            parameters.add(pattern);
            parameters.add(pattern);
            parameters.add(pattern);
        } else {
            sql.append("v_book_catalog b\n");
        }
        sql.append(" WHERE 1=1");
        if (isbn) filter(sql, parameters, "b.book_no", compact, false);
        filter(sql, parameters, "b.book_no", bookNo, false);
        filter(sql, parameters, "b.title", title, fuzzy);
        filter(sql, parameters, "b.publisher_name", publisher, fuzzy);
        if (keyword != null && !keyword.isBlank()) {
            sql.append(" AND EXISTS (SELECT 1 FROM book_keyword k WHERE k.book_no = b.book_no");
            filter(sql, parameters, "k.keyword_text", keyword, fuzzy);
            sql.append(")");
        }
        if (authorOrder != null || (author != null && !author.isBlank())) {
            sql.append("""
                     AND EXISTS (SELECT 1 FROM book_author ba JOIN author a ON a.author_id = ba.author_id
                                 WHERE ba.book_no = b.book_no
                    """);
            filter(sql, parameters, "a.author_name", author, fuzzy);
            if (authorOrder != null) {
                sql.append(" AND ba.author_order = ?");
                parameters.add(authorOrder);
            }
            sql.append(")");
        }
        sql.append(" ORDER BY b.book_no LIMIT ? OFFSET ?");
        parameters.add(size);
        parameters.add(StoreSupport.offset(page, size));
        return db.jdbc.queryForList(sql.toString(), parameters.toArray());
    }

    private void filter(StringBuilder sql, List<Object> parameters, String column, String value, boolean fuzzy) {
        if (value == null || value.isBlank()) {
            return;
        }
        sql.append(" AND ").append(column);
        sql.append(fuzzy ? " LIKE ? ESCAPE '!'" : " = ?");
        parameters.add(fuzzy ? containsPattern(value) : value);
    }

    private String containsPattern(String value) {
        return "%" + value.replace("!", "!!").replace("%", "!%").replace("_", "!_") + "%";
    }

    public Map<String, Object> detailHeader(String bookNo) {
        return db.one("""
                        SELECT * FROM v_book_catalog WHERE book_no = ?
                        """, bookNo);
    }

    public Map<String, Object> staffHeader(String bookNo) {
        return db.one("SELECT b.*,p.publisher_name FROM book b JOIN publisher p ON p.publisher_id=b.publisher_id WHERE b.book_no=?",bookNo);
    }

    public List<Map<String, Object>> authors(String bookNo) {
        return db.jdbc.queryForList("""
                        SELECT ba.author_order, a.author_id, a.author_name FROM book_author ba
                        JOIN author a ON a.author_id = ba.author_id
                        WHERE ba.book_no = ? ORDER BY ba.author_order
                        """, bookNo);
    }

    public List<String> keywords(String bookNo) {
        return db.jdbc.queryForList("""
                        SELECT keyword_text FROM book_keyword WHERE book_no = ? ORDER BY keyword_no
                        """, String.class, bookNo);
    }

    public List<Map<String, Object>> volumes(String bookNo) {
        return db.jdbc.queryForList("""
                        SELECT volume_no, volume_title FROM book_volume WHERE book_no = ? ORDER BY volume_no
                        """, bookNo);
    }

}

