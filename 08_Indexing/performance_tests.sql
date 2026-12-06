-- Performance tests for the Smart Car Showroom database.
GO

USE CarShowroomDB;
GO
SET NOCOUNT ON; SET QUOTED_IDENTIFIER ON; SET ANSI_NULLS ON; SET ANSI_WARNINGS ON; SET ARITHABORT ON;
GO
IF OBJECT_ID(N'perf.timingResults') IS NULL
CREATE TABLE perf.timingResults (
    resultId BIGINT IDENTITY(1,1) PRIMARY KEY, runId UNIQUEIDENTIFIER NOT NULL, phase NVARCHAR(30) NOT NULL, area NVARCHAR(20) NOT NULL,
    testName NVARCHAR(100) NOT NULL, runNo INT NOT NULL, elapsedMs DECIMAL(12,2) NOT NULL, logicalReads BIGINT NULL,
    rowsReturned BIGINT NULL, ranAt DATETIME2 NOT NULL DEFAULT SYSDATETIME());
GO

CREATE OR ALTER PROCEDURE perf.usp_Time
    @runId UNIQUEIDENTIFIER, @phase NVARCHAR(30), @area NVARCHAR(20), @test NVARCHAR(100), @sql NVARCHAR(MAX),
    @option NVARCHAR(100) = N'', @runs INT = 5
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @i INT = 1, @t0 DATETIME2(7), @r0 BIGINT, @r1 BIGINT, @c BIGINT, @wrapped NVARCHAR(MAX);
    SET @wrapped = N'SELECT @c = COUNT_BIG(*) FROM (' + @sql + N') q ' + @option + N';';
    WHILE @i <= @runs
    BEGIN
        IF @i = 1
        BEGIN
            BEGIN TRY CHECKPOINT; DBCC DROPCLEANBUFFERS WITH NO_INFOMSGS; END TRY
            BEGIN CATCH PRINT N'(cold cache not available for this login - run 1 is only the first run)'; END CATCH;
        END;
        SELECT @r0 = logical_reads FROM sys.dm_exec_requests WHERE session_id = @@SPID;
        SET @t0 = SYSDATETIME();
        EXEC sys.sp_executesql @wrapped, N'@c BIGINT OUTPUT', @c = @c OUTPUT;
        DECLARE @ms DECIMAL(12,2) = DATEDIFF_BIG(MICROSECOND, @t0, SYSDATETIME()) / 1000.0;
        SELECT @r1 = logical_reads FROM sys.dm_exec_requests WHERE session_id = @@SPID;
        INSERT perf.timingResults (runId, phase, area, testName, runNo, elapsedMs, logicalReads, rowsReturned)
        VALUES (@runId, @phase, @area, @test, @i, @ms, @r1 - @r0, @c);
        SET @i += 1;
    END;
END;
GO

DECLARE @runId UNIQUEIDENTIFIER = NEWID();
DECLARE @q TABLE (id INT IDENTITY(1,1), name NVARCHAR(100), sql NVARCHAR(MAX));
INSERT @q (name, sql) VALUES
 (N'A01 lead queue: Hot new leads of a branch',       N'SELECT inquiryId, customerId, variantId FROM dbo.inquiries WHERE branchId = 1 AND status = ''New'' AND priority = ''Hot'''),
 (N'A02 stock search: model + branch + available',    N'SELECT vehicleId, sellingPrice, colour FROM dbo.vehicles WHERE variantId = 3 AND branchId = 2 AND status = ''Available'''),
 (N'A03 sales of the last 90 days',                   N'SELECT bookingId, vehicleId, discountAmount FROM dbo.bookings WHERE bookingDate >= DATEADD(DAY, -90, SYSDATETIME())'),
 (N'A04 history of one customer',                     N'SELECT inquiryId, status, inquiryTime FROM dbo.inquiries WHERE customerId = 4242'),
 (N'A05 audit trail of one record',                   N'SELECT auditId, actionType, actionTime FROM dbo.auditLogs WHERE tableName = N''bookings'' AND recordId = N''5000'''),
 (N'A06 audit trail of one user, last 30 days',       N'SELECT auditId, tableName FROM dbo.auditLogs WHERE userId = 5 AND actionTime >= DATEADD(DAY, -30, SYSDATETIME())'),
 (N'A07 open and overdue service jobs',               N'SELECT jobId, priority, dueAt FROM dbo.serviceJobs WHERE branchId = 1 AND status IN (''Open'',''InProgress'') AND dueAt < SYSDATETIME()'),
 (N'A08 stock ageing: available > 180 days',          N'SELECT vehicleId, arrivalDate FROM dbo.vehicles WHERE branchId = 1 AND status = ''Available'' AND arrivalDate < DATEADD(DAY, -180, CAST(SYSDATETIME() AS DATE))'),
 (N'A09 paid invoices with their payments (30 days)', N'SELECT i.invoiceId, p.paymentId, p.amount FROM dbo.invoices i JOIN dbo.payments p ON p.invoiceId = i.invoiceId WHERE i.status = ''Paid'' AND i.issuedAt >= DATEADD(DAY, -30, SYSDATETIME())'),
 (N'A10 approval inbox of the Administrator role',    N'SELECT approvalId, requestedAt, requestType FROM dbo.approvalRequests WHERE status = ''Pending'' AND requiredRoleId = (SELECT roleId FROM dbo.roles WHERE roleName = N''Administrator'')'),
 (N'A11 lead response time (join with history)',      N'SELECT i.inquiryId, h.changedAt FROM dbo.inquiries i JOIN dbo.inquiryStatusHistory h ON h.inquiryId = i.inquiryId AND h.newStatus = ''Contacted'' WHERE i.branchId = 2 AND i.inquiryTime >= DATEADD(DAY, -60, SYSDATETIME())'),
 (N'A12 budget vs actual: one branch + category',     N'SELECT expenseId, amount FROM dbo.expenses WHERE branchId = 1 AND expenseCategory = ''Transport'' AND expenseDate >= DATEFROMPARTS(YEAR(SYSDATETIME()), 1, 1)');

DECLARE @id INT = 1, @n INT = (SELECT COUNT(*) FROM @q), @name NVARCHAR(100), @sql NVARCHAR(MAX);
DECLARE @t0 DATETIME2, @ms DECIMAL(12,2);

PRINT 'Part 1a: dropping custom indexes (primary keys, unique constraints and UX_* business rules stay)...';
EXEC perf.usp_DropCustomIndexes @dropIndexedView = 1;
EXEC sys.sp_updatestats;
SET @id = 1;
WHILE @id <= @n
BEGIN
    SELECT @name = name, @sql = sql FROM @q WHERE id = @id;
    EXEC perf.usp_Time @runId, N'1 no index', N'Index', @name, @sql;
    SET @id += 1;
END;

IF OBJECT_ID(N'perf.audit_copy') IS NOT NULL DROP TABLE perf.audit_copy;
SELECT TOP (0) userId, actionType, tableName, recordId, oldValue, newValue, actionTime, ipAddress INTO perf.audit_copy FROM dbo.auditLogs;
SET @t0 = SYSDATETIME();
INSERT perf.audit_copy (userId, actionType, tableName, recordId, oldValue, newValue, actionTime, ipAddress)
SELECT TOP (100000) userId, actionType, tableName, recordId, oldValue, newValue, actionTime, ipAddress FROM dbo.auditLogs ORDER BY auditId;
SET @ms = DATEDIFF_BIG(MICROSECOND, @t0, SYSDATETIME()) / 1000.0;
INSERT perf.timingResults (runId, phase, area, testName, runNo, elapsedMs, rowsReturned) VALUES (@runId, N'1 no index', N'Insert', N'I1 insert 100,000 audit rows into a scratch table', 1, @ms, 100000);
TRUNCATE TABLE perf.audit_copy;

DECLARE @k INT = 1, @cnic NVARCHAR(15), @fn NVARCHAR(100), @inq INT, @cust INT, @cons INT;
SET @t0 = SYSDATETIME();
WHILE @k <= 300
BEGIN
    SET @cnic = CONCAT('91', RIGHT(CONCAT('000', @k), 3), '-', RIGHT(CONCAT('0000000', @k), 7), '-1');
    SET @fn = CONCAT(N'Perf Test ', @k);
    EXEC app.usp_SubmitInquiry @fullName = @fn, @cnic = @cnic, @phone = N'0300-2222222', @branchId = 1, @inquiryType = N'Purchase',
         @variantId = 2, @inquiryId = @inq OUTPUT, @customerId = @cust OUTPUT, @assignedConsultantId = @cons OUTPUT;
    SET @k += 1;
END;
SET @ms = DATEDIFF_BIG(MICROSECOND, @t0, SYSDATETIME()) / 1000.0;
INSERT perf.timingResults (runId, phase, area, testName, runNo, elapsedMs, rowsReturned) VALUES (@runId, N'1 no index', N'Insert', N'I2 300 x app.usp_SubmitInquiry (full procedure)', 1, @ms, 300);

PRINT 'Part 1b: building the tuned index set (without the indexed view)...';
EXEC perf.usp_CreateCustomIndexes @withIndexedView = 0;
EXEC sys.sp_updatestats;
SET @id = 1;
WHILE @id <= @n
BEGIN
    SELECT @name = name, @sql = sql FROM @q WHERE id = @id;
    EXEC perf.usp_Time @runId, N'2 with index', N'Index', @name, @sql;
    SET @id += 1;
END;

CREATE INDEX IX_ac_time  ON perf.audit_copy (actionTime) INCLUDE (userId, tableName, actionType);
CREATE INDEX IX_ac_table ON perf.audit_copy (tableName, recordId);
CREATE INDEX IX_ac_user  ON perf.audit_copy (userId, actionTime);
SET @t0 = SYSDATETIME();
INSERT perf.audit_copy (userId, actionType, tableName, recordId, oldValue, newValue, actionTime, ipAddress)
SELECT TOP (100000) userId, actionType, tableName, recordId, oldValue, newValue, actionTime, ipAddress FROM dbo.auditLogs ORDER BY auditId;
SET @ms = DATEDIFF_BIG(MICROSECOND, @t0, SYSDATETIME()) / 1000.0;
INSERT perf.timingResults (runId, phase, area, testName, runNo, elapsedMs, rowsReturned) VALUES (@runId, N'2 with index', N'Insert', N'I1 insert 100,000 audit rows into a scratch table', 1, @ms, 100000);
DROP TABLE perf.audit_copy;

SET @k = 301;
SET @t0 = SYSDATETIME();
WHILE @k <= 600
BEGIN
    SET @cnic = CONCAT('91', RIGHT(CONCAT('000', @k), 3), '-', RIGHT(CONCAT('0000000', @k), 7), '-1');
    SET @fn = CONCAT(N'Perf Test ', @k);
    EXEC app.usp_SubmitInquiry @fullName = @fn, @cnic = @cnic, @phone = N'0300-2222222', @branchId = 1, @inquiryType = N'Purchase',
         @variantId = 2, @inquiryId = @inq OUTPUT, @customerId = @cust OUTPUT, @assignedConsultantId = @cons OUTPUT;
    SET @k += 1;
END;
SET @ms = DATEDIFF_BIG(MICROSECOND, @t0, SYSDATETIME()) / 1000.0;
INSERT perf.timingResults (runId, phase, area, testName, runNo, elapsedMs, rowsReturned) VALUES (@runId, N'2 with index', N'Insert', N'I2 300 x app.usp_SubmitInquiry (full procedure)', 1, @ms, 300);

DECLARE @v TABLE (id INT IDENTITY(1,1), name NVARCHAR(100), baseSql NVARCHAR(MAX), viewSql NVARCHAR(MAX));
INSERT @v (name, baseSql, viewSql) VALUES
 (N'V1 available cars of a branch (join of 4 tables)',
  N'SELECT v.vehicleId, v.vin, m.makeName, m.modelName, v.sellingPrice FROM dbo.vehicles v JOIN dbo.variants var ON var.variantId = v.variantId JOIN dbo.carModels m ON m.modelId = var.modelId JOIN dbo.branches br ON br.branchId = v.branchId WHERE v.status = ''Available'' AND v.branchId = 2',
  N'SELECT vehicleId, vin, makeName, modelName, sellingPrice FROM sales.vw_AvailableVehicles WHERE branchId = 2'),
 (N'V2 sales by branch / model / month',
  N'SELECT br.branchId, br.branchName, m.makeName, m.modelName, YEAR(b.bookingDate) AS yr, MONTH(b.bookingDate) AS mth, COUNT(*) AS bookings, SUM(CASE WHEN b.status = ''Delivered'' THEN 1 ELSE 0 END) AS delivered, SUM(v.sellingPrice - b.discountAmount) AS revenue FROM dbo.bookings b JOIN dbo.vehicles v ON v.vehicleId = b.vehicleId JOIN dbo.variants var ON var.variantId = v.variantId JOIN dbo.carModels m ON m.modelId = var.modelId JOIN dbo.branches br ON br.branchId = v.branchId WHERE b.status <> ''Cancelled'' GROUP BY br.branchId, br.branchName, m.makeName, m.modelName, YEAR(b.bookingDate), MONTH(b.bookingDate)',
  N'SELECT branchId, branchName, makeName, modelName, yr, mth, bookings, delivered, revenue FROM rpt.vw_SalesByBranchModel'),
 (N'V3 monthly financial summary',
  N'SELECT ft.branchId, br.branchName, YEAR(ft.transactionTime) AS yr, MONTH(ft.transactionTime) AS mth, SUM(CASE WHEN ft.category = ''Sale'' THEN ft.amount ELSE 0 END) AS salesIn, SUM(CASE WHEN ft.direction = ''In'' THEN ft.amount ELSE -ft.amount END) AS netCash, COUNT(*) AS transactions FROM dbo.financialTransactions ft JOIN dbo.branches br ON br.branchId = ft.branchId GROUP BY ft.branchId, br.branchName, YEAR(ft.transactionTime), MONTH(ft.transactionTime)',
  N'SELECT branchId, branchName, yr, mth, salesIn, netCash, transactions FROM rpt.vw_FinancialSummary');
SET @id = 1;
WHILE @id <= (SELECT COUNT(*) FROM @v)
BEGIN
    SELECT @name = name FROM @v WHERE id = @id;
    SELECT @sql = baseSql FROM @v WHERE id = @id;  EXEC perf.usp_Time @runId, N'3 base tables', N'View', @name, @sql;
    SELECT @sql = viewSql FROM @v WHERE id = @id;  EXEC perf.usp_Time @runId, N'4 plain view',  N'View', @name, @sql;
    SET @id += 1;
END;

PRINT 'Part 2: building the indexed view...';
EXEC perf.usp_CreateCustomIndexes @withIndexedView = 1;
EXEC perf.usp_Time @runId, N'3 base tables', N'View', N'V4 sales summary by branch / model / status / month',
     N'SELECT v.branchId, var.modelId, b.status, YEAR(b.bookingDate) AS yr, MONTH(b.bookingDate) AS mth, COUNT_BIG(*) AS bookings, SUM(v.sellingPrice - b.discountAmount) AS revenue FROM dbo.bookings b JOIN dbo.vehicles v ON v.vehicleId = b.vehicleId JOIN dbo.variants var ON var.variantId = v.variantId GROUP BY v.branchId, var.modelId, b.status, YEAR(b.bookingDate), MONTH(b.bookingDate)',
     N'OPTION (EXPAND VIEWS)';
EXEC perf.usp_Time @runId, N'5 indexed view', N'View', N'V4 sales summary by branch / model / status / month',
     N'SELECT branchId, modelId, status, yr, mth, bookings, revenue FROM rpt.vw_SalesSummaryMaterialized WITH (NOEXPAND)';

PRINT CONCAT(N'Done. runId = ', CONVERT(NVARCHAR(40), @runId));
GO

GO
