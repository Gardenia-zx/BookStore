# 由 smoke.ps1 在隔离实例中调用；普通搜索按书名、作者、关键词取并集。
$searchBooks=@(
    @{bookNo='SEARCH-A';title='统一检索标记题名 %_!';authors=@(@{name='统一检索标记作者'});keywords=@('统一检索标记','统一检索标记词')},
    @{bookNo='SEARCH-B';title='普通书乙';authors=@(@{name='统一检索标记作者甲'},@{name='统一检索标记作者乙'});keywords=@('仅乙')},
    @{bookNo='SEARCH-C';title='普通书丙';authors=@(@{name='其他作者'});keywords=@('统一检索标记甲','统一检索标记乙','仅丙')},
    @{bookNo='SEARCH-HIDDEN';title='统一检索标记下架';authors=@(@{name='其他作者'});keywords=@()},
    @{bookNo='9787000000001';title='书号识别测试';authors=@(@{name='书号测试作者'});keywords=@()}
)
foreach($searchBook in $searchBooks) {
    $searchBook.publisherName='统一搜索测试出版社';$searchBook.price=10;$searchBook.bookType='SINGLE';$searchBook.volumes=@()
    $null=Api Post '/api/staff/books' $searchBook $staff 201
}
$null=Api Put '/api/staff/books/SEARCH-HIDDEN/availability' @{active=$false} $staff 200
function SearchBooks([string]$query,[string]$extra='') {
    return ,(Api Get ('/api/books?q='+[Uri]::EscapeDataString($query)+$extra) $null $null 200)
}
$searchRows=SearchBooks '统一检索标记'
Check (($searchRows.book_no -join ',') -eq 'SEARCH-A,SEARCH-B,SEARCH-C') 'unified search returns title, author and keyword matches as one deduplicated union'
Check ((SearchBooks '标记作者甲').book_no -eq 'SEARCH-B') 'unified search accepts partial author names without a field selector'
Check ((SearchBooks '标记乙').book_no -eq 'SEARCH-C') 'unified search accepts partial keywords without a field selector'
Check (@($searchRows | Where-Object {$_.book_no -eq 'SEARCH-HIDDEN'}).Count -eq 0) 'unified search excludes inactive books'
$searchPage1=SearchBooks '统一检索标记' '&size=2&page=0'
$searchPage2=SearchBooks '统一检索标记' '&size=2&page=1'
Check (((@($searchPage1.book_no)+@($searchPage2.book_no)) -join ',') -eq 'SEARCH-A,SEARCH-B,SEARCH-C') 'unified search deduplicates before pagination without missing or repeating books'
Check ((SearchBooks '统一检索标记' ('&keyword='+[Uri]::EscapeDataString('仅丙'))).book_no -eq 'SEARCH-C') 'unified search composes with exact category and advanced filters'
Check (((SearchBooks '  统一检索标记  ').book_no -join ',') -eq 'SEARCH-A,SEARCH-B,SEARCH-C') 'unified search trims surrounding whitespace'
Check ((SearchBooks '978-7-000-00000-1').book_no -eq '9787000000001' -and (SearchBooks '978 7 000 00000 1').book_no -eq '9787000000001') 'unified search recognizes complete ISBN with spaces or hyphens'
Check ((SearchBooks 'SEARCH-A').book_no -eq 'SEARCH-A') 'unified search accepts a complete non-ISBN book number'
Check ((SearchBooks '%_!').book_no -eq 'SEARCH-A') 'unified search treats percent underscore and escape characters literally'
Check ((SearchBooks "' OR 1=1 --").Count -eq 0 -and (SearchBooks '绝无匹配的检索输入').Count -eq 0) 'unified search parameterizes SQL and returns empty unmatched results'
$searchDefault=Api Get '/api/books' $null $null 200
Check (((SearchBooks '   ').book_no -join ',') -eq ($searchDefault.book_no -join ',')) 'blank unified search preserves ordinary catalog browsing'
$null=Api Get ('/api/books?q='+('x'*256)) $null $null 400
Check $true 'unified search rejects overlong input'
