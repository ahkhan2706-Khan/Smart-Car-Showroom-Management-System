-- Database indexes and index tools.
GO

USE CarShowroomDB;
GO
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
GO
IF SCHEMA_ID(N'perf') IS NULL EXEC (N'CREATE SCHEMA perf AUTHORIZATION dbo');
GO

CREATE OR ALTER PROCEDURE perf.usp_CreateCustomIndexes
    @withIndexedView BIT = 1
AS
BEGIN
    SET NOCOUNT ON;
    SET QUOTED_IDENTIFIER ON; SET ANSI_NULLS ON; SET ANSI_PADDING ON; SET ANSI_WARNINGS ON;
    SET ARITHABORT ON; SET CONCAT_NULL_YIELDS_NULL ON; SET NUMERIC_ROUNDABORT OFF;

    DECLARE @ix TABLE (indexName SYSNAME, tableName SYSNAME, ddl NVARCHAR(MAX));
    INSERT @ix (indexName, tableName, ddl) VALUES

    (N'IX_vehicles_branch',               N'vehicles', N'CREATE INDEX IX_vehicles_branch ON dbo.vehicles (branchId)'),
    (N'IX_vehicles_status',               N'vehicles', N'CREATE INDEX IX_vehicles_status ON dbo.vehicles (status)'),
    (N'IX_vehicles_variant',              N'vehicles', N'CREATE INDEX IX_vehicles_variant ON dbo.vehicles (variantId)'),
    (N'IX_vehicles_variant_branch_status',N'vehicles', N'CREATE INDEX IX_vehicles_variant_branch_status ON dbo.vehicles (variantId, branchId, status) INCLUDE (sellingPrice, colour)'),
    (N'IX_vehicles_branch_status_arrival',N'vehicles', N'CREATE INDEX IX_vehicles_branch_status_arrival ON dbo.vehicles (branchId, status, arrivalDate)'),
    (N'IX_variants_model',                N'variants', N'CREATE INDEX IX_variants_model ON dbo.variants (modelId)'),

    (N'IX_inquiries_time',                N'inquiries', N'CREATE INDEX IX_inquiries_time ON dbo.inquiries (inquiryTime)'),
    (N'IX_inquiries_customer',            N'inquiries', N'CREATE INDEX IX_inquiries_customer ON dbo.inquiries (customerId)'),
    (N'IX_inquiries_variant',             N'inquiries', N'CREATE INDEX IX_inquiries_variant ON dbo.inquiries (variantId)'),
    (N'IX_inquiries_branch_status_prio',  N'inquiries', N'CREATE INDEX IX_inquiries_branch_status_prio ON dbo.inquiries (branchId, status, priority, inquiryTime) INCLUDE (customerId, variantId, inquiryType)'),
    (N'IX_inqhist_inquiry_time',          N'inquiryStatusHistory', N'CREATE INDEX IX_inqhist_inquiry_time ON dbo.inquiryStatusHistory (inquiryId, changedAt) INCLUDE (newStatus)'),

    (N'IX_consultants_branch_avail',      N'consultants', N'CREATE INDEX IX_consultants_branch_avail ON dbo.consultants (branchId, availabilityStatus, specialization)'),
    (N'IX_assign_consultant_status',      N'consultantAssignments', N'CREATE INDEX IX_assign_consultant_status ON dbo.consultantAssignments (consultantId, status)'),
    (N'IX_activities_consultant_time',    N'consultantActivities', N'CREATE INDEX IX_activities_consultant_time ON dbo.consultantActivities (consultantId, activityTime)'),
    (N'IX_testDrives_vehicle_time',       N'testDrives', N'CREATE INDEX IX_testDrives_vehicle_time ON dbo.testDrives (vehicleId, scheduledAt)'),

    (N'IX_bookings_vehicle',              N'bookings', N'CREATE INDEX IX_bookings_vehicle ON dbo.bookings (vehicleId)'),
    (N'IX_bookings_customer',             N'bookings', N'CREATE INDEX IX_bookings_customer ON dbo.bookings (customerId)'),
    (N'IX_bookings_inquiry',              N'bookings', N'CREATE INDEX IX_bookings_inquiry ON dbo.bookings (inquiryId)'),
    (N'IX_bookings_consultant_status',    N'bookings', N'CREATE INDEX IX_bookings_consultant_status ON dbo.bookings (consultantId, status)'),
    (N'IX_bookings_date',                 N'bookings', N'CREATE INDEX IX_bookings_date ON dbo.bookings (bookingDate) INCLUDE (vehicleId, status, discountAmount, consultantId)'),
    (N'IX_deliveries_deliveredAt',        N'deliveries', N'CREATE INDEX IX_deliveries_deliveredAt ON dbo.deliveries (deliveredAt, status)'),

    (N'IX_stockItems_type',               N'stockItems', N'CREATE INDEX IX_stockItems_type ON dbo.stockItems (itemType)'),
    (N'IX_branchStock_item',              N'branchStock', N'CREATE INDEX IX_branchStock_item ON dbo.branchStock (itemId, branchId) INCLUDE (quantityOnHand)'),
    (N'IX_alerts_open',                   N'inventoryAlerts', N'CREATE INDEX IX_alerts_open ON dbo.inventoryAlerts (branchId, createdAt) WHERE isResolved = 0'),
    (N'IX_vtransfers_status',             N'vehicleTransfers', N'CREATE INDEX IX_vtransfers_status ON dbo.vehicleTransfers (status, requestedAt)'),
    (N'IX_vtransfers_vehicle',            N'vehicleTransfers', N'CREATE INDEX IX_vtransfers_vehicle ON dbo.vehicleTransfers (vehicleId)'),
    (N'IX_stransfers_status',             N'stockTransfers', N'CREATE INDEX IX_stransfers_status ON dbo.stockTransfers (status, requestedAt)'),
    (N'IX_stransfers_item',               N'stockTransfers', N'CREATE INDEX IX_stransfers_item ON dbo.stockTransfers (itemId)'),

    (N'IX_jobs_branch_status_due',        N'serviceJobs', N'CREATE INDEX IX_jobs_branch_status_due ON dbo.serviceJobs (branchId, status, dueAt) INCLUDE (priority, bayId)'),
    (N'IX_jobs_vehicle',                  N'serviceJobs', N'CREATE INDEX IX_jobs_vehicle ON dbo.serviceJobs (vehicleId)'),
    (N'IX_jobEscalations_job',            N'jobEscalations', N'CREATE INDEX IX_jobEscalations_job ON dbo.jobEscalations (jobId)'),

    (N'IX_payments_invoice',              N'payments', N'CREATE INDEX IX_payments_invoice ON dbo.payments (invoiceId) INCLUDE (amount)'),
    (N'IX_payments_booking',              N'payments', N'CREATE INDEX IX_payments_booking ON dbo.payments (bookingId, paymentType) INCLUDE (amount)'),
    (N'IX_payments_paidAt',               N'payments', N'CREATE INDEX IX_payments_paidAt ON dbo.payments (paidAt)'),
    (N'IX_invoices_customer',             N'invoices', N'CREATE INDEX IX_invoices_customer ON dbo.invoices (customerId)'),
    (N'IX_invoices_status_issued',        N'invoices', N'CREATE INDEX IX_invoices_status_issued ON dbo.invoices (status, issuedAt)'),
    (N'IX_invoiceItems_invoice',          N'invoiceItems', N'CREATE INDEX IX_invoiceItems_invoice ON dbo.invoiceItems (invoiceId)'),
    (N'IX_ft_branch_time',                N'financialTransactions', N'CREATE INDEX IX_ft_branch_time ON dbo.financialTransactions (branchId, transactionTime) INCLUDE (category, direction, amount)'),
    (N'IX_expenses_branch_cat_date',      N'expenses', N'CREATE INDEX IX_expenses_branch_cat_date ON dbo.expenses (branchId, expenseCategory, expenseDate) INCLUDE (amount)'),
    (N'IX_installments_due',              N'installmentSchedule', N'CREATE INDEX IX_installments_due ON dbo.installmentSchedule (status, dueDate)'),
    (N'IX_refunds_payment',               N'refunds', N'CREATE INDEX IX_refunds_payment ON dbo.refunds (paymentId, status) INCLUDE (amount)'),

    (N'IX_approvals_status_role',         N'approvalRequests', N'CREATE INDEX IX_approvals_status_role ON dbo.approvalRequests (status, requiredRoleId) INCLUDE (requestedAt, requestType)'),
    (N'IX_approvals_requestedBy',         N'approvalRequests', N'CREATE INDEX IX_approvals_requestedBy ON dbo.approvalRequests (requestedBy)'),
    (N'IX_approvalHistory_approval',      N'approvalHistory', N'CREATE INDEX IX_approvalHistory_approval ON dbo.approvalHistory (approvalId)'),
    (N'IX_audit_time',                    N'auditLogs', N'CREATE INDEX IX_audit_time ON dbo.auditLogs (actionTime) INCLUDE (userId, tableName, actionType)'),
    (N'IX_audit_table_record',            N'auditLogs', N'CREATE INDEX IX_audit_table_record ON dbo.auditLogs (tableName, recordId)'),
    (N'IX_audit_user_time',               N'auditLogs', N'CREATE INDEX IX_audit_user_time ON dbo.auditLogs (userId, actionTime)'),
    (N'IX_login_user_time',               N'loginSessions', N'CREATE INDEX IX_login_user_time ON dbo.loginSessions (userId, loginTime)');

    DECLARE @name SYSNAME, @tbl SYSNAME, @sql NVARCHAR(MAX);
    DECLARE c CURSOR LOCAL FAST_FORWARD FOR SELECT indexName, tableName, ddl FROM @ix;
    OPEN c; FETCH NEXT FROM c INTO @name, @tbl, @sql;
    WHILE @@FETCH_STATUS = 0
    BEGIN
        IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = @name AND object_id = OBJECT_ID(N'dbo.' + @tbl))
            EXEC sys.sp_executesql @sql;
        FETCH NEXT FROM c INTO @name, @tbl, @sql;
    END;
    CLOSE c; DEALLOCATE c;

    IF @withIndexedView = 1
       AND NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'UCX_vw_SalesSummaryMaterialized'
                       AND object_id = OBJECT_ID(N'rpt.vw_SalesSummaryMaterialized'))
        EXEC (N'CREATE UNIQUE CLUSTERED INDEX UCX_vw_SalesSummaryMaterialized
                ON rpt.vw_SalesSummaryMaterialized (branchId, modelId, status, yr, mth)');
END;
GO

CREATE OR ALTER PROCEDURE perf.usp_DropCustomIndexes
    @dropIndexedView BIT = 1
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @sql NVARCHAR(MAX) = N'';

    SELECT @sql += N'DROP INDEX ' + QUOTENAME(i.name) + N' ON ' + QUOTENAME(SCHEMA_NAME(o.schema_id)) + N'.' + QUOTENAME(o.name) + N';' + CHAR(10)
    FROM sys.indexes i
    JOIN sys.objects o ON o.object_id = i.object_id
    WHERE i.name LIKE N'IX[_]%' AND o.type = 'U' AND i.is_primary_key = 0 AND i.is_unique_constraint = 0;

    IF @dropIndexedView = 1
       AND EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'UCX_vw_SalesSummaryMaterialized'
                   AND object_id = OBJECT_ID(N'rpt.vw_SalesSummaryMaterialized'))
        SET @sql += N'DROP INDEX UCX_vw_SalesSummaryMaterialized ON rpt.vw_SalesSummaryMaterialized;' + CHAR(10);

    IF LEN(@sql) > 0 EXEC sys.sp_executesql @sql;
END;
GO

CREATE UNIQUE INDEX UX_assign_active_inquiry ON dbo.consultantAssignments(inquiryId)
    WHERE status <> 'Completed' AND status <> 'Reassigned';

CREATE UNIQUE INDEX UX_booking_active_vehicle ON dbo.bookings(vehicleId)
    WHERE status <> 'Cancelled' AND status <> 'Delivered';

CREATE UNIQUE INDEX UX_job_active_bay ON dbo.serviceJobs(bayId)
    WHERE status = 'InProgress' AND bayId IS NOT NULL;

CREATE UNIQUE INDEX UX_invoice_sale_booking ON dbo.invoices(bookingId)
    WHERE invoiceType = 'Sale' AND bookingId IS NOT NULL;

EXEC perf.usp_CreateCustomIndexes @withIndexedView = 1;
GO

SELECT 'custom nonclustered indexes' AS item, COUNT(*) AS total
FROM sys.indexes WHERE name LIKE N'IX[_]%' AND object_id IN (SELECT object_id FROM sys.tables)
UNION ALL
SELECT 'indexed views', COUNT(DISTINCT object_id) FROM sys.indexes
WHERE name = N'UCX_vw_SalesSummaryMaterialized';
GO

GO
