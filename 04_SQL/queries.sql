-- Application and reporting queries.
SELECT inquiryId, customerId, variantId FROM dbo.inquiries WHERE branchId = 1 AND status = 'New' AND priority = 'Hot';

SELECT inquiryId, status, inquiryTime FROM dbo.inquiries WHERE customerId = 4242;

SELECT i.inquiryId, h.changedAt FROM dbo.inquiries i JOIN dbo.inquiryStatusHistory h ON h.inquiryId = i.inquiryId AND h.newStatus = 'Contacted' WHERE i.branchId = 2 AND i.inquiryTime >= DATEADD(DAY, -60, SYSDATETIME());

SELECT vehicleId, sellingPrice, colour FROM dbo.vehicles WHERE variantId = 3 AND branchId = 2 AND status = 'Available';

SELECT vehicleId, arrivalDate FROM dbo.vehicles WHERE branchId = 1 AND status = 'Available' AND arrivalDate < DATEADD(DAY, -180, CAST(SYSDATETIME() AS DATE));

SELECT bookingId, vehicleId, discountAmount FROM dbo.bookings WHERE bookingDate >= DATEADD(DAY, -90, SYSDATETIME());

SELECT i.invoiceId, p.paymentId, p.amount FROM dbo.invoices i JOIN dbo.payments p ON p.invoiceId = i.invoiceId WHERE i.status = 'Paid' AND i.issuedAt >= DATEADD(DAY, -30, SYSDATETIME());

SELECT auditId, actionType, actionTime FROM dbo.auditLogs WHERE tableName = N'bookings' AND recordId = N'5000';

SELECT auditId, tableName FROM dbo.auditLogs WHERE userId = 5 AND actionTime >= DATEADD(DAY, -30, SYSDATETIME());

SELECT jobId, priority, dueAt FROM dbo.serviceJobs WHERE branchId = 1 AND status IN ('Open','InProgress') AND dueAt < SYSDATETIME();

SELECT approvalId, requestedAt, requestType FROM dbo.approvalRequests WHERE status = 'Pending' AND requiredRoleId = (SELECT roleId FROM dbo.roles WHERE roleName = N'Administrator');

SELECT expenseId, amount FROM dbo.expenses WHERE branchId = 1 AND expenseCategory = 'Transport' AND expenseDate >= DATEFROMPARTS(YEAR(SYSDATETIME()), 1, 1);

DECLARE @runId UNIQUEIDENTIFIER = (SELECT TOP 1 runId FROM perf.timingResults ORDER BY resultId DESC);

WITH w AS (
    SELECT testName, phase, AVG(elapsedMs) AS ms, AVG(CAST(logicalReads AS FLOAT)) AS reads, MAX(rowsReturned) AS rowsOut
    FROM perf.timingResults WHERE runId = @runId AND area = N'Index' AND runNo > 1 GROUP BY testName, phase)
SELECT n.testName AS [query], n.rowsOut AS [rows],
       CAST(n.ms AS DECIMAL(12,2))  AS ms_no_index,   CAST(i.ms AS DECIMAL(12,2))  AS ms_with_index,
       CAST(n.ms / NULLIF(i.ms, 0) AS DECIMAL(12,1)) AS speedup_x,
       CAST(n.reads AS BIGINT) AS reads_no_index,     CAST(i.reads AS BIGINT) AS reads_with_index,
       CAST(n.reads / NULLIF(i.reads, 0) AS DECIMAL(12,1)) AS reads_reduction_x
FROM w n JOIN w i ON i.testName = n.testName AND i.phase = N'2 with index'
WHERE n.phase = N'1 no index' ORDER BY n.testName;

WITH w AS (SELECT testName, phase, AVG(elapsedMs) AS ms, AVG(CAST(logicalReads AS FLOAT)) AS reads
           FROM perf.timingResults WHERE runId = @runId AND area = N'View' AND runNo > 1 GROUP BY testName, phase)
SELECT b.testName AS [report],
       CAST(b.ms AS DECIMAL(12,2)) AS ms_base_tables, CAST(v.ms AS DECIMAL(12,2)) AS ms_plain_view, CAST(x.ms AS DECIMAL(12,2)) AS ms_indexed_view,
       CAST(b.reads AS BIGINT) AS reads_base, CAST(v.reads AS BIGINT) AS reads_plain_view, CAST(x.reads AS BIGINT) AS reads_indexed_view,
       CAST(b.ms / NULLIF(x.ms, 0) AS DECIMAL(12,1)) AS indexed_view_speedup_x
FROM w b LEFT JOIN w v ON v.testName = b.testName AND v.phase = N'4 plain view'
         LEFT JOIN w x ON x.testName = b.testName AND x.phase = N'5 indexed view'
WHERE b.phase = N'3 base tables' ORDER BY b.testName;

SELECT n.testName AS [write test], CAST(n.elapsedMs AS DECIMAL(12,0)) AS ms_no_index, CAST(i.elapsedMs AS DECIMAL(12,0)) AS ms_with_index,
       CAST(100.0 * (i.elapsedMs - n.elapsedMs) / NULLIF(n.elapsedMs, 0) AS DECIMAL(12,1)) AS pct_slower_with_indexes
FROM perf.timingResults n JOIN perf.timingResults i ON i.runId = n.runId AND i.testName = n.testName AND i.phase = N'2 with index'
WHERE n.runId = @runId AND n.area = N'Insert' AND n.phase = N'1 no index';

SELECT TOP (20) tableName, indexName, type_desc, sizeMB, reads, writes
FROM perf.vw_IndexUsage WHERE indexName LIKE N'IX[_]%' OR indexName LIKE N'UCX[_]%' ORDER BY COALESCE(reads, 0) DESC;
SELECT tableName, indexName, sizeMB, COALESCE(reads, 0) AS reads, writes AS write_cost
FROM perf.vw_IndexUsage WHERE (indexName LIKE N'IX[_]%') AND COALESCE(reads, 0) = 0 ORDER BY writes DESC;
GO

SELECT 'views' AS objectKind, COUNT(*) AS total FROM sys.views WHERE schema_id IN
       (SCHEMA_ID('sales'),SCHEMA_ID('workshop'),SCHEMA_ID('inventory'),SCHEMA_ID('finance'),SCHEMA_ID('shared'),SCHEMA_ID('rpt'))
UNION ALL SELECT 'permissions', COUNT(*) FROM dbo.permissions
UNION ALL SELECT 'rolePermissions', COUNT(*) FROM dbo.rolePermissions;
GO

GO

SELECT COUNT(*) AS tableCount FROM sys.tables WHERE schema_id = SCHEMA_ID('dbo');
GO

GO
GO

GO
