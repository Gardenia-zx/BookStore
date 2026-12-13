#requires -Version 7.4
param(
    [Parameter(Mandatory)] [string]$Java,
    [string]$MysqlBin = 'C:\Program Files\MySQL\MySQL Server 8.0\bin',
    [string]$Jar = 'bookstore-backend/target/bookstore-backend-0.1.0.jar',
    [switch]$Review
)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\..')).Path
$mysql = Join-Path $MysqlBin 'mysql.exe'
$mysqld = Join-Path $MysqlBin 'mysqld.exe'
$runName = 'bookstore-smoke-' + [Guid]::NewGuid().ToString('N')
$runPath = Join-Path $root $runName
$memory = 'Bookstore' + $runName
$staffPassword = [Guid]::NewGuid().ToString('N')
$buyerPassword = [Guid]::NewGuid().ToString('N')
$dbPassword = [Guid]::NewGuid().ToString('N')
$server = $null
$app = $null
$dbReady = $false
$OutputEncoding = [System.Text.UTF8Encoding]::new($false)

function FreePort {
    $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
    try { $listener.Start(); return $listener.LocalEndpoint.Port }
    finally { $listener.Stop() }
}

function Sql([string]$command) {
    $result = $command | & $mysql --no-defaults --protocol=MEMORY "--shared-memory-base-name=$memory" --user=root --batch --skip-column-names --default-character-set=utf8mb4 2>&1
    if ($LASTEXITCODE -ne 0) { throw ($result | Out-String) }
    return $result
}

function Check($condition, [string]$label) {
    if (-not $condition) { throw $label }
    Write-Output "PASS $label"
}

function Api($method, $route, $body, $client, $status) {
    $parameters = @{ Method=$method; Uri="$url$route"; SkipHttpErrorCheck=$true; NoProxy=$true; TimeoutSec=8; Headers=@{Origin='http://127.0.0.1:5173'} }
    if ($null -ne $client) {
        $parameters.WebSession = $client.Session
        $parameters.Headers[$client.Header] = $client.Token
    }
    if ($null -ne $body) {
        $parameters.Body = ConvertTo-Json -InputObject $body -Depth 8 -Compress
        $parameters.ContentType = 'application/json; charset=utf-8'
    }
    $response = Invoke-WebRequest @parameters
    if ($response.StatusCode -ne $status) {
        throw "$method $route expected $status, got $($response.StatusCode): $($response.Content)"
    }
    $content = $response.Content
    if ($content -is [byte[]]) { $content = [Text.Encoding]::UTF8.GetString($content) }
    if ($content) { return ,(ConvertFrom-Json -InputObject $content -AsHashtable -NoEnumerate) }
}

function Client($session) {
    if ($null -eq $session) { $session = [Microsoft.PowerShell.Commands.WebRequestSession]::new() }
    $csrf = Invoke-RestMethod "$url/api/auth/csrf" -WebSession $session -Headers @{Origin='http://127.0.0.1:5173'} -NoProxy -TimeoutSec 5
    return @{ Session=$session; Header=$csrf.headerName; Token=$csrf.token }
}

function Login($login, $password) {
    $client = Client
    $params = @{
        Method='Post'; WebSession=$client.Session; Headers=@{ $client.Header = $client.Token; Origin='http://127.0.0.1:5173' }
        NoProxy=$true; TimeoutSec=8; SkipHttpErrorCheck=$true; ContentType='application/x-www-form-urlencoded'
        Body=@{username=$login; password=$password}
    }
    $response = Invoke-WebRequest "$url/api/auth/login" @params
    if ($response.StatusCode -ne 204) { throw "Login failed for smoke account $login ($($response.StatusCode))" }
    return Client $client.Session
}

function Buyer($login) {
    $registration = @{loginId=$login; password=$buyerPassword; name=$login; address='test address'}
    $result = Api Post '/api/auth/register' $registration (Client) 201
    return @{ Id=$result.customerId; Client=(Login $login $buyerPassword) }
}

function Order($buyer, $key, $book, $qty) {
    $body = @{requestNo=$key; shippingAddress='snapshot address'; items=@(@{bookNo=$book; quantity=$qty})}
    return (Api Post '/api/me/orders' $body $buyer.Client 201).orderId
}

function Shipment($key, $book) {
    return @{ requestNo=$key; items=@(@{bookNo=$book; quantity=1}) }
}

function Deposit($buyer, $key, $amount) {
    $null = Api Post "/api/staff/customers/$($buyer.Id)/deposits" @{receiptNo=$key; amount=$amount} $staff 200
}

function Race($orderA, $orderB, $bodyA, $bodyB) {
    $requests = @(
        @{Path="/api/staff/orders/$orderA/shipments"; Body=$bodyA; Client=$staff},
        @{Path="/api/staff/orders/$orderB/shipments"; Body=$bodyB; Client=$staff2}
    )
    $results = $requests | ForEach-Object -Parallel {
        $base = $using:url
        $headerName = $_.Client.Header
        $parameters = @{
            Uri="$base$($_.Path)"; Method='Post'; NoProxy=$true; TimeoutSec=10; SkipHttpErrorCheck=$true
            WebSession=$_.Client.Session; Headers=@{$headerName=$_.Client.Token; Origin='http://127.0.0.1:5173'}
            Body=(ConvertTo-Json -InputObject $_.Body -Depth 8 -Compress); ContentType='application/json; charset=utf-8'
        }
        [int](Invoke-WebRequest @parameters).StatusCode
    } -ThrottleLimit 2
    return ($results | Sort-Object) -join ','
}

Push-Location -LiteralPath $root
try {
    New-Item -ItemType Directory -Path $runPath | Out-Null
    $dbPort = FreePort
    $appPort = FreePort
    while ($appPort -eq $dbPort) { $appPort = FreePort }
    $url = "http://127.0.0.1:$appPort"
    $baseDir = (Split-Path -Parent $MysqlBin).Replace('\','/')
    & $mysqld --no-defaults --initialize-insecure "--basedir=$baseDir" "--datadir=./$runName/data" --log-error=initialize.log --innodb-redo-log-capacity=33554432
    if ($LASTEXITCODE -ne 0) { throw 'Could not initialize isolated MySQL' }
    $dbArgs = @('--no-defaults','--console',('"--basedir=' + $baseDir + '"'),"--datadir=./$runName/data",
        '--bind-address=127.0.0.1',"--port=$dbPort",'--shared-memory',"--shared-memory-base-name=$memory",
        '--mysqlx=OFF','--skip-log-bin','--innodb-redo-log-capacity=33554432','--pid-file=smoke.pid')
    $server = Start-Process -FilePath $mysqld -ArgumentList $dbArgs -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $runPath 'mysql.out') -RedirectStandardError (Join-Path $runPath 'mysql.err')
    for ($attempt=0; $attempt -lt 32 -and -not $server.HasExited; $attempt++) {
        Start-Sleep -Milliseconds 250
        try { Sql 'SELECT 1;' | Out-Null; $dbReady=$true; break } catch {}
    }
    if (-not $dbReady) { throw 'Isolated MySQL could not start' }
    foreach ($schema in @('bookstore_lab15.sql','bookstore_customer_orders.sql','bookstore_procurement.sql','bookstore_operations.sql','bookstore_business_views.sql','bookstore_performance.sql')) {
        Sql (Get-Content -LiteralPath $schema -Raw -Encoding utf8) | Out-Null
    }
    Sql @"
CREATE USER 'bookstore_smoke'@'127.0.0.1' IDENTIFIED BY '$dbPassword';
GRANT SELECT, INSERT, UPDATE, DELETE, EXECUTE ON bookstore.* TO 'bookstore_smoke'@'127.0.0.1';
"@ | Out-Null
    Sql @'
USE bookstore;
INSERT INTO publisher(publisher_id,publisher_name) VALUES(1,'Smoke press');
INSERT INTO book(book_no,title,publisher_id,price,stock_qty) VALUES
 ('LAB-100','Database Lab',1,100,1),('LAB-RACE','Race Lab',1,10,1),
 ('LAB-CASH-A','First cash book',1,10,1),('LAB-CASH-B','Second cash book',1,10,1),
 ('LAB-FAIL','Rollback book',1,10,1);
INSERT INTO author(author_id,author_name) VALUES(1,'Smoke author');
INSERT INTO book_author(book_no,author_order,author_id) VALUES('LAB-100',1,1);
INSERT INTO book_keyword VALUES('LAB-100',1,'databases');
'@ | Out-Null
    $appEnv = @{
        BOOKSTORE_DB_URL="jdbc:mysql://127.0.0.1:$dbPort/bookstore?sslMode=DISABLED&allowPublicKeyRetrieval=true"
        BOOKSTORE_DB_USER='bookstore_smoke'; BOOKSTORE_DB_PASSWORD=$dbPassword
        BOOKSTORE_STAFF_LOGIN='smoke_staff'; BOOKSTORE_STAFF_PASSWORD=$staffPassword
        BOOKSTORE_MIN_STOCK_QTY='2'; BOOKSTORE_BIND_ADDRESS='127.0.0.1'
        BOOKSTORE_SECURE_COOKIE='false'; SERVER_PORT="$appPort"
        BOOKSTORE_ALLOWED_ORIGINS='http://127.0.0.1:5173,http://127.0.0.1:5174'; BOOKSTORE_COOKIE_SAME_SITE='lax'
        BOOKSTORE_FORWARD_HEADERS_STRATEGY='framework'
    }
    $app = Start-Process -FilePath $Java -ArgumentList @('-jar',$Jar) -Environment $appEnv -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $runPath 'java.out') -RedirectStandardError (Join-Path $runPath 'java.err')
    $ready=$false
    for ($attempt=0; $attempt -lt 56 -and -not $app.HasExited; $attempt++) {
        Start-Sleep -Milliseconds 250
        try {
            $null=Client
            $staffCount=Sql "USE bookstore; SELECT COUNT(*) FROM app_account WHERE login_id='smoke_staff';"
            if ($staffCount -eq '1') { $ready=$true; break }
        } catch {}
    }
    if (-not $ready) { throw 'Spring Boot or its CSRF endpoint is not reachable' }

    $landing = Get-Content -LiteralPath (Join-Path $root 'bookstore-frontend/dist/index.html') -Raw -Encoding utf8
    Check ($landing -match 'id=("login-form"|login-form)' -and $landing -match 'assets/app\.[a-f0-9]+\.js') 'independent frontend production build'
    $corsHeaders = @{Origin='http://127.0.0.1:5173'; 'Access-Control-Request-Method'='POST'; 'Access-Control-Request-Headers'='content-type,x-csrf-token'}
    $preflight = Invoke-WebRequest "$url/api/auth/login" -Method Options -Headers $corsHeaders -NoProxy -TimeoutSec 8
    Check ($preflight.Headers['Access-Control-Allow-Origin'] -eq 'http://127.0.0.1:5173' -and $preflight.Headers['Access-Control-Allow-Credentials'] -eq 'true') 'allowed frontend origin with credentials and CSRF preflight'
    $deniedOrigin = Invoke-WebRequest "$url/api/books" -Headers @{Origin='https://untrusted.example'} -SkipHttpErrorCheck -NoProxy -TimeoutSec 8
    Check ($deniedOrigin.StatusCode -eq 403 -and -not $deniedOrigin.Headers.ContainsKey('Access-Control-Allow-Origin')) 'unlisted origin is rejected'
    $proxyResponse = Invoke-WebRequest "$url/api/books" -Headers @{Origin='https://shop.example.com'; 'X-Forwarded-Host'='shop.example.com'; 'X-Forwarded-Proto'='https'} -NoProxy -TimeoutSec 8
    Check ($proxyResponse.StatusCode -eq 200) 'HTTPS frontend origin behind trusted reverse proxy'

    $staff = Login 'smoke_staff' $staffPassword
    $staff2 = Login 'smoke_staff' $staffPassword
    $alice = Buyer 'smoke_alice'
    $bob = Buyer 'smoke_bob'
    $cash = Buyer 'smoke_cash'
    Check ((Sql "USE bookstore; SELECT COUNT(*) FROM app_account WHERE LEFT(password_hash,9)=CONCAT(CHAR(36),'argon2id');") -eq '4') 'Argon2id account hashes'
    $null = Api Get '/api/staff/customers' $null $alice.Client 403
    $null = Api Post '/api/me/orders' @{} $null 403
    $books = Api Get '/api/books?title=base&author=Smoke%20author&authorOrder=1&keyword=databases&fuzzy=true' $null $null 200
    Check ($books.Count -eq 1 -and $books[0].book_no -eq 'LAB-100') 'catalog filters and author order'
    $inquiry = Api Post '/api/me/inquiries' @{bookNo='UNKNOWN'; quantity=1} $alice.Client 201
    $null = Api Put "/api/staff/inquiries/$($inquiry.inquiryId)/reply" @{text='Can supply'; unitPrice=2.50} $staff 204
    Check ((Api Get '/api/me/inquiries' $null $alice.Client 200)[0].status -eq 'QUOTED') 'inquiry and staff quote'
    $supplier = Api Post '/api/staff/suppliers' @{name='Test supplier';loginId='smoke_supplier';password=$buyerPassword} $staff 201
    $supplierClient = Login 'smoke_supplier' $buyerPassword
    $null = Api Put '/api/supplier/catalog/SUP-1' @{title='Supplier book'; offerPrice=55; availableQty=3; published=$true} $supplierClient 204
    $null = Api Put "/api/staff/suppliers/$($supplier.supplierId)/catalog/SUP-1/match" @{bookNo='LAB-100'} $staff 204
    Check ((Api Get '/api/supplier/catalog' $null $supplierClient 200)[0].local_book_no -eq 'LAB-100') 'supplier publication and local matching'

    $null = Api Put "/api/staff/customers/$($alice.Id)/credit" @{gradeNo=3; creditLimit=50} $staff 204
    $first = Order $alice 'order-example' 'LAB-100' 2
    Check ((Order $alice 'order-example' 'LAB-100' 2) -eq $first) 'idempotent online order'
    $null = Api Get "/api/me/orders/$first" $null $bob.Client 404
    Deposit $alice 'deposit1' 50
    Deposit $alice 'deposit1' 50
    $route = "/api/staff/orders/$first/shipments"
    $body = Shipment 'shipment-example' 'LAB-100'
    $null = Api Put "/api/staff/customers/$($alice.Id)/credit" @{gradeNo=2} $staff 204
    $null = Api Post $route $body $staff 409
    Check ((Api Get '/api/me/profile' $null $alice.Client 200).balance -eq 50) 'no debit with insufficient balance, deposit retry posts once'
    $null = Api Put "/api/staff/customers/$($alice.Id)/credit" @{gradeNo=3; creditLimit=50} $staff 204
    $readyShipment = Api Post $route $body $staff 200
    $repeatShipment = Api Post $route $body $staff2 200
    Check ($readyShipment.amount -eq 85 -and $readyShipment.shipment_no -eq $repeatShipment.shipment_no -and (Api Get '/api/me/profile' $null $alice.Client 200).balance -eq -35) 'limited overdraft and idempotent shipment'
    Check ((Sql "USE bookstore; SELECT COUNT(*) FROM shortage_record WHERE book_no='LAB-100' AND active_flag=1;") -eq '1') 'stock threshold from configuration'
    $null = Api Post "$route/1/dispatch" @{trackingNo='TEST-1'} $staff 200
    $null = Api Post "$route/1/dispatch" @{trackingNo='TEST-1'} $staff2 200
    Check ((Api Get "/api/me/orders/$first" $null $alice.Client 200).order.status -eq 'PARTIAL') 'partial dispatch and ownership'

    Deposit $alice 'deposit2' 75
    Deposit $bob 'deposit3' 20
    $a = Order $alice 'race-a' 'LAB-RACE' 1
    $b = Order $bob 'race-b' 'LAB-RACE' 1
    Check ((Race $a $b (Shipment 'stock-a' 'LAB-RACE') (Shipment 'stock-b' 'LAB-RACE')) -eq '200,409') 'concurrent orders cannot consume last stock twice'
    Check ((Sql "USE bookstore; SELECT CONCAT(stock_qty,':',(SELECT COUNT(*) FROM stock_movement WHERE book_no='LAB-RACE')) FROM book WHERE book_no='LAB-RACE';") -eq '0:1') 'one stock movement in the stock race'

    Deposit $cash 'deposit4' 10
    $a = Order $cash 'cash-a' 'LAB-CASH-A' 1
    $b = Order $cash 'cash-b' 'LAB-CASH-B' 1
    Check ((Race $a $b (Shipment 'balance-a' 'LAB-CASH-A') (Shipment 'balance-b' 'LAB-CASH-B')) -eq '200,409' -and (Api Get '/api/me/profile' $null $cash.Client 200).balance -eq 1) 'concurrent orders cannot spend the same balance'

    $failed = Order $bob 'order-fail' 'LAB-FAIL' 1
    $balance = (Api Get '/api/me/profile' $null $bob.Client 200).balance
    Sql @'
USE bookstore;
INSERT INTO stock_movement(business_event_no,book_no,qty_change,operator_id)
SELECT 'OUT:forced-fail:1','LAB-FAIL',1,account_id FROM app_account WHERE login_id='smoke_staff';
'@ | Out-Null
    $null = Api Post "/api/staff/orders/$failed/shipments" (Shipment 'forced-fail' 'LAB-FAIL') $staff 409
    $state = Sql "USE bookstore; SELECT CONCAT(stock_qty,':',(SELECT COUNT(*) FROM shipment WHERE order_id=$failed),':',(SELECT COUNT(*) FROM customer_account_entry WHERE business_event_no='DEBIT:forced-fail')) FROM book WHERE book_no='LAB-FAIL';"
    Check ($state -eq '1:0:0' -and (Api Get '/api/me/profile' $null $bob.Client 200).balance -eq $balance) 'failure after debit rolls back balance, shipment and stock'
    . (Join-Path $PSScriptRoot 'operations-checks.ps1')
    . (Join-Path $PSScriptRoot 'views-checks.ps1')
    . (Join-Path $PSScriptRoot 'search-checks.ps1')
    if ($Review) {
        $reviewFile=Join-Path $root 'bookstore-backend/data/backups/operations-review.json'
        $stopFile=Join-Path $runPath 'finish-review'
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $reviewFile) | Out-Null
        @{url=$url;login='smoke_staff';password=$staffPassword;stopFile=$stopFile;appPid=$app.Id} | ConvertTo-Json | Set-Content -LiteralPath $reviewFile -Encoding utf8
        Write-Output "REVIEW ready: $url (temporary isolated database)"
        $deadline=[DateTime]::UtcNow.AddMinutes(25)
        while (-not (Test-Path -LiteralPath $stopFile) -and [DateTime]::UtcNow -lt $deadline -and -not $app.HasExited) { Start-Sleep -Milliseconds 500 }
        Remove-Item -LiteralPath $reviewFile -ErrorAction SilentlyContinue
    }
} catch {
    foreach ($log in @('java.out','java.err','mysql.err')) {
        $path = Join-Path $runPath $log
        if (Test-Path -LiteralPath $path) { Get-Content -LiteralPath $path -Tail 15 }
    }
    throw
} finally {
    if ($null -ne $app -and -not $app.HasExited) {
        Stop-Process -Id $app.Id -Force
        $app.WaitForExit(5000) | Out-Null
    }
    if ($dbReady) {
        try { Sql 'SHUTDOWN;' | Out-Null } catch {}
    }
    if ($null -ne $server -and -not $server.HasExited) {
        $server.WaitForExit(5000) | Out-Null
        if (-not $server.HasExited) { Stop-Process -Id $server.Id -Force; $server.WaitForExit(5000) | Out-Null }
    }
    if (Test-Path -LiteralPath $runPath) {
        $resolved = (Resolve-Path -LiteralPath $runPath).Path
        if ($resolved -ne (Join-Path $root $runName) -or -not $resolved.StartsWith($root + [IO.Path]::DirectorySeparatorChar)) {
            throw 'Unsafe cleanup path'
        }
        Remove-Item -LiteralPath $resolved -Recurse -Force
    }
    Pop-Location
}
