# 由 smoke.ps1 在独立临时 MySQL 中调用。覆盖视图粒度、计算、事务与权限。
$viewNames="'v_book_catalog','v_purchase_item_progress','v_shortage_overview','v_order_summary'"
$viewMeta=Sql "USE bookstore; SELECT CONCAT(TABLE_NAME,':',IS_UPDATABLE,':',SECURITY_TYPE) FROM information_schema.VIEWS WHERE TABLE_SCHEMA='bookstore' AND TABLE_NAME IN ($viewNames) ORDER BY TABLE_NAME;"
Check ($viewMeta.Count -eq 4 -and @($viewMeta | Where-Object { -not $_.EndsWith(':INVOKER') }).Count -eq 0) 'four business views exist with invoker security'
Write-Output ('VIEW metadata ' + ($viewMeta -join ', '))

$aBook=@{bookNo='VIEW-A';title='视图用书甲';publisherName='视图出版社';price=10;bookType='SINGLE';authors=@(@{name='视图作者甲'},@{name='视图作者乙'});keywords=@('视图','数据库','检索');volumes=@()}
$bBook=@{bookNo='VIEW-B';title='视图用书乙';publisherName='视图出版社';price=20;bookType='SINGLE';authors=@(@{name='视图作者甲'});keywords=@('视图');volumes=@()}
$null=Api Post '/api/staff/books' $aBook $staff 201
$null=Api Post '/api/staff/books' $bBook $staff 201
$filtered=Api Get '/api/books?author=%E8%A7%86%E5%9B%BE%E4%BD%9C%E8%80%85%E4%B9%99&keyword=%E6%A3%80%E7%B4%A2&fuzzy=false' $null $null 200
Check ($filtered.Count -eq 1 -and $filtered[0].book_no -eq 'VIEW-A' -and (Sql "USE bookstore; SELECT COUNT(*) FROM v_book_catalog WHERE book_no='VIEW-A';") -eq '1') 'multiple authors and keywords still produce one catalog row per book'
$null=Api Put '/api/staff/books/VIEW-B/availability' @{active=$false} $staff 200
$null=Api Get '/api/books/VIEW-B' $null $null 404
Check ((Sql "USE bookstore; SELECT COUNT(*) FROM v_book_catalog WHERE book_no='VIEW-B';") -eq '0' -and (Api Get '/api/staff/books/VIEW-B' $null $staff 200).book.book_no -eq 'VIEW-B') 'catalog view hides inactive books while staff can maintain them'
$null=Api Put '/api/staff/books/VIEW-B/availability' @{active=$true} $staff 200

# 基础过滤视图可更新性：只在显式事务内改题名，随后回滚；不绕过库存业务写数量。
Check (@($viewMeta | Where-Object {$_ -eq 'v_book_catalog:YES:INVOKER'}).Count -eq 1) 'catalog view reports its actual updatability'
$changed=Sql "USE bookstore; START TRANSACTION; UPDATE v_book_catalog SET title='视图临时题名' WHERE book_no='VIEW-A'; SELECT title FROM book WHERE book_no='VIEW-A'; ROLLBACK;"
Check ($changed -eq '视图临时题名' -and (Api Get '/api/books/VIEW-A' $null $null 200).book.title -eq '视图用书甲') 'catalog title update through view follows base-table transaction rollback'
function ViewSqlFails($command,$errors) {
    $result=$command | & $mysql --no-defaults --protocol=MEMORY "--shared-memory-base-name=$memory" --user=root --batch --skip-column-names --default-character-set=utf8mb4 2>&1
    if ($LASTEXITCODE -eq 0 -or ($result | Out-String) -notmatch "ERROR ($errors)") { throw 'Expected database view rejection was not observed' }
}
ViewSqlFails "USE bookstore; UPDATE v_book_catalog SET is_active=FALSE WHERE book_no='VIEW-A';" '1369'
Check ((Sql "USE bookstore; SELECT is_active FROM book WHERE book_no='VIEW-A';") -eq '1') 'catalog check option rejects changes outside the active-book view'

$null=Api Post '/api/staff/inventory/receipts' @{requestNo='view-seed';items=@(@{bookNo='VIEW-A';quantity=3},@{bookNo='VIEW-B';quantity=2})} $staff 200
$viewer=Buyer 'view_customer'
Deposit $viewer 'view-deposit' 200
$placed=Api Post '/api/me/orders' @{requestNo='view-order';shippingAddress='view address';items=@(@{bookNo='VIEW-A';quantity=3},@{bookNo='VIEW-B';quantity=2})} $viewer.Client 201
$viewOrder=$placed.orderId
$route="/api/staff/orders/$viewOrder/shipments"
$batch1=Api Post $route @{requestNo='view-ship-1';items=@(@{bookNo='VIEW-A';quantity=1},@{bookNo='VIEW-B';quantity=1})} $staff 200
$summary=(Api Get "/api/me/orders/$viewOrder" $null $viewer.Client 200).order
Check ($summary.amount -eq 63 -and $summary.ordered_qty -eq 5 -and $summary.prepared_qty -eq 2 -and $summary.dispatched_qty -eq 0) 'order view separates prepared inventory from actual dispatch'
$batch2=Api Post $route (ReceiptBody 'view-ship-2' 'VIEW-A' 1) $staff 200
$null=Api Post "$route/$($batch1.shipment_no)/dispatch" @{trackingNo='VIEW-TRACK-1'} $staff 200
$batch3=Api Post $route @{requestNo='view-ship-3';items=@(@{bookNo='VIEW-A';quantity=1},@{bookNo='VIEW-B';quantity=1})} $staff 200
$aBook.price=50;$null=Api Put '/api/staff/books/VIEW-A' $aBook $staff 200
$summary=(Api Get "/api/me/orders/$viewOrder" $null $viewer.Client 200).order
Check ($summary.amount -eq 63 -and $summary.ordered_qty -eq 5 -and $summary.prepared_qty -eq 5 -and $summary.dispatched_qty -eq 2) 'multiple items and shipment batches do not multiply order amount or quantities'
Check ((Api Get '/api/books/VIEW-A' $null $null 200).book.price -eq 50 -and $summary.amount -eq 63) 'catalog repricing updates its view but keeps order historical prices'
$null=Api Get "/api/me/orders/$viewOrder" $null $alice.Client 404
Check ((Api Get '/api/me/orders' $null $viewer.Client 200).Count -eq 1) 'order view keeps customer identity filtering in the API'
$null=Api Post "$route/$($batch2.shipment_no)/dispatch" @{trackingNo='VIEW-TRACK-2'} $staff 200
$null=Api Post "$route/$($batch3.shipment_no)/dispatch" @{trackingNo='VIEW-TRACK-3'} $staff 200
$summary=(Api Get "/api/me/orders/$viewOrder" $null $viewer.Client 200).order
Check ($summary.dispatched_qty -eq 5 -and $summary.status -eq 'SHIPPED' -and $summary.amount -eq 63) 'order summary follows final dispatch with one row per order'
$empty=Sql "USE bookstore; START TRANSACTION; INSERT INTO customer_order(customer_id,request_no,shipping_address,discount_percent) VALUES($($viewer.Id),'view-empty','empty',10); SELECT CONCAT(amount,':',ordered_qty,':',prepared_qty,':',dispatched_qty) FROM v_order_summary WHERE order_id=LAST_INSERT_ID(); ROLLBACK;"
Check ($empty -eq '0.00:0:0:0') 'empty order summary has zero totals instead of nulls'

$needA=Api Post '/api/staff/shortages' @{requestNo='view-need-a';bookNo='VIEW-A';quantity=10;supplierId=$supplier.supplierId} $staff 200
$needB=Api Post '/api/staff/shortages' @{requestNo='view-need-b';bookNo='VIEW-B';quantity=7;supplierId=$supplier.supplierId} $staff 200
$po1=Api Post '/api/staff/purchases' @{requestNo='view-po-1';supplierId=$supplier.supplierId;items=@(@{shortageId=$needA.shortage_id;quantity=6},@{shortageId=$needB.shortage_id;quantity=7})} $staff 200
$po2=Api Post '/api/staff/purchases' (PurchaseBody 'view-po-2' $needA.shortage_id 4) $staff 200
$p1=$po1.purchase.purchase_order_id;$p2=$po2.purchase.purchase_order_id
$null=Api Post "/api/staff/purchases/$p1/receipts" @{requestNo='view-arrive-1';items=@(@{bookNo='VIEW-A';quantity=4},@{bookNo='VIEW-B';quantity=3})} $staff 200
$null=Api Post "/api/staff/purchases/$p1/receipts" @{requestNo='view-arrive-2';items=@(@{bookNo='VIEW-A';quantity=2},@{bookNo='VIEW-B';quantity=1})} $staff 200
$null=Api Post "/api/staff/purchases/$p2/receipts" (ReceiptBody 'view-arrive-3' 'VIEW-A' 2) $staff 200
$progress=Sql "USE bookstore; SELECT CONCAT(book_no,':',ordered_qty,':',received_qty,':',remaining_qty,':',open_qty) FROM v_purchase_item_progress WHERE purchase_order_id=$p1 ORDER BY book_no;"
Check (($progress -join ',') -eq 'VIEW-A:6:6:0:0,VIEW-B:7:4:3:3') 'purchase view aggregates multiple books and arrival batches at purchase-line grain'
$overview=Sql "USE bookstore; SELECT CONCAT(manual_remaining_qty,':',needed_qty,':',open_qty,':',available_qty) FROM v_shortage_overview WHERE shortage_id=$($needA.shortage_id);"
Check ($overview -eq '2:2:2:0') 'shortage overview sums outstanding quantities across multiple purchase orders'
Check ((Sql "USE bookstore; SELECT COUNT(*) FROM v_purchase_item_progress;") -eq (Sql "USE bookstore; SELECT COUNT(*) FROM purchase_order_item;")) 'purchase progress has exactly one row per purchase item'
ViewSqlFails "USE bookstore; UPDATE v_purchase_item_progress SET ordered_qty=100 WHERE purchase_order_id=$p1;" '1288|1348|1471'
Check (@($viewMeta | Where-Object {$_ -eq 'v_purchase_item_progress:NO:INVOKER'}).Count -eq 1) 'aggregate purchase progress cannot be updated as an ordinary table'
$null=Api Post "/api/staff/purchases/$p1/close" $null $staff 200
$null=Api Post "/api/staff/purchases/$p2/close" $null $staff 200
Check ((Sql "USE bookstore; SELECT CONCAT(remaining_qty,':',open_qty) FROM v_purchase_item_progress WHERE purchase_order_id=$p2;") -eq '2:0') 'closed purchase retains unreceived quantity but contributes zero in transit'
Check ((Sql "USE bookstore; SELECT CONCAT(manual_remaining_qty,':',needed_qty,':',open_qty,':',available_qty) FROM v_shortage_overview WHERE shortage_id=$($needA.shortage_id);") -eq '2:2:0:2') 'closing purchases restores uncovered demand through the shared view calculation'
$null=Api Post "/api/staff/shortages/$($needA.shortage_id)/cancel" $null $staff 200
$null=Api Post "/api/staff/shortages/$($needB.shortage_id)/cancel" $null $staff 200
Check ((Sql "USE bookstore; SELECT SUM(needed_qty+available_qty) FROM v_shortage_overview WHERE status IN ('RESOLVED','CANCELLED');") -eq '0') 'ended shortage history has no purchasable demand'
$withoutPolicy=Sql "USE bookstore; START TRANSACTION; DELETE FROM inventory_policy WHERE policy_id=1; SELECT COUNT(*) FROM v_shortage_overview; ROLLBACK;"
Check ($withoutPolicy -eq (Sql "USE bookstore; SELECT COUNT(*) FROM shortage_record;")) 'shortage view retains all rows when policy is not yet initialized'

# 不同数据库用户验证权限。INVOKER需要底表权限；单独授予视图SELECT不提升权限。
$readerPassword=[Guid]::NewGuid().ToString('N')
function ReaderSql($query,$expectedSuccess) {
    $oldPwd=$env:MYSQL_PWD
    try {
        $env:MYSQL_PWD=$readerPassword
        $result=$query | & $mysql --no-defaults --protocol=MEMORY "--shared-memory-base-name=$memory" --user=view_reader --batch --skip-column-names --default-character-set=utf8mb4 2>&1
        if (($LASTEXITCODE -eq 0) -ne $expectedSuccess) { throw 'Unexpected view reader permission result' }
        if($expectedSuccess) { return $result }
    } finally { $env:MYSQL_PWD=$oldPwd }
}
Sql "CREATE USER 'view_reader'@'localhost' IDENTIFIED BY '$readerPassword'; GRANT SELECT ON bookstore.v_book_catalog TO 'view_reader'@'localhost';" | Out-Null
try {
    ReaderSql 'USE bookstore; SELECT COUNT(*) FROM v_book_catalog;' $false
    Sql "GRANT SELECT ON bookstore.book TO 'view_reader'@'localhost'; GRANT SELECT ON bookstore.publisher TO 'view_reader'@'localhost';" | Out-Null
    Check ((ReaderSql 'USE bookstore; SELECT COUNT(*) FROM v_book_catalog;' $true) -eq (Sql 'USE bookstore; SELECT COUNT(*) FROM v_book_catalog;')) 'invoker view honors explicit underlying-table read permissions'
    ReaderSql "USE bookstore; UPDATE v_book_catalog SET title='forbidden' WHERE book_no='VIEW-A';" $false
    ReaderSql 'USE bookstore; SELECT password_hash FROM app_account LIMIT 1;' $false
    ReaderSql 'USE bookstore; SELECT * FROM v_shortage_overview LIMIT 1;' $false
    Check ((Api Get '/api/books/VIEW-A' $null $null 200).book.title -eq '视图用书甲') 'read-only view account cannot write data or read account hashes and staff views'
} finally { Sql "DROP USER 'view_reader'@'localhost';" | Out-Null }

$beforeViews=Sql "USE bookstore; SELECT CONCAT((SELECT SUM(stock_qty) FROM book),':',(SELECT SUM(balance) FROM customer),':',(SELECT COUNT(*) FROM stock_movement));"
Sql (Get-Content -LiteralPath (Join-Path $root 'bookstore_business_views.sql') -Raw -Encoding utf8) | Out-Null
Check ((Sql "USE bookstore; SELECT CONCAT((SELECT SUM(stock_qty) FROM book),':',(SELECT SUM(balance) FROM customer),':',(SELECT COUNT(*) FROM stock_movement));") -eq $beforeViews) 'repeated view migration preserves inventory, balances and ledger rows'


# P1: tied timestamps across multiple pages, historical aggregates and filter-before-pagination.
$pageBuyer=Buyer 'performance_page_customer'
Sql @"
USE bookstore;
INSERT INTO customer_order(customer_id,request_no,shipping_address,discount_percent,ordered_at,status)
WITH RECURSIVE n AS (SELECT 1 AS v UNION ALL SELECT v+1 FROM n WHERE v<25)
SELECT $($pageBuyer.Id),CONCAT('page-',LPAD(v,2,'0')),'page fixture',10,'2030-01-01',
       IF(MOD(v,2)=1,'CANCELLED','OPEN') FROM n;
INSERT INTO customer_order_item(order_id,book_no,ordered_qty,list_unit_price,sale_unit_price)
SELECT order_id,'VIEW-A',2,10,9 FROM customer_order WHERE customer_id=$($pageBuyer.Id);
"@ | Out-Null
$expectedPages=Sql "USE bookstore; SELECT order_id FROM customer_order WHERE customer_id=$($pageBuyer.Id) ORDER BY ordered_at DESC,order_id DESC;"
$allPages=@()
foreach($pageNo in 0..3) {
    $pageRows=Api Get "/api/me/orders?page=$pageNo&size=7" $null $pageBuyer.Client 200
    $allPages+=$pageRows
}
Check ($allPages.Count -eq 25 -and (($allPages.order_id -join ',') -eq ($expectedPages -join ','))) 'order pagination breaks timestamp ties by id without missing or repeating rows'
$cancelledResponse=Api Get '/api/staff/orders?status=CANCELLED&size=100' $null $staff 200
$cancelledPages=@($cancelledResponse | Where-Object {$_.customer_id -eq $pageBuyer.Id})
Check ($cancelledPages.Count -eq 13 -and @($cancelledPages | Where-Object {$_.amount -ne 18 -or $_.ordered_qty -ne 2 -or $_.prepared_qty -ne 0 -or $_.dispatched_qty -ne 0}).Count -eq 0) 'paged order filter keeps historical prices and zero shipment totals'
$otherPages=Api Get '/api/me/orders?size=100' $null $alice.Client 200
Check ((Api Get '/api/me/orders?page=99&size=7' $null $pageBuyer.Client 200).Count -eq 0 -and @($otherPages | Where-Object {$_.customer_id -eq $pageBuyer.Id}).Count -eq 0) 'paged order query returns empty distant pages and preserves customer ownership'
Sql (Get-Content -LiteralPath (Join-Path $root 'bookstore_performance.sql') -Raw -Encoding utf8) | Out-Null
Sql (Get-Content -LiteralPath (Join-Path $root 'bookstore_performance.sql') -Raw -Encoding utf8) | Out-Null
Check ((Sql "SELECT COUNT(*) FROM information_schema.STATISTICS WHERE TABLE_SCHEMA='bookstore' AND TABLE_NAME='customer_order' AND INDEX_NAME='idx_order_time';") -eq '1' -and (Api Get '/api/me/orders?size=100' $null $pageBuyer.Client 200).Count -eq 25) 'measured order time index migration is repeatable and preserves orders'
