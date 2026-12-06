-- Database views and role access settings.
GO

USE CarShowroomDB;
GO

IF SCHEMA_ID(N'sales')     IS NULL EXEC (N'CREATE SCHEMA sales     AUTHORIZATION dbo');
IF SCHEMA_ID(N'workshop')  IS NULL EXEC (N'CREATE SCHEMA workshop  AUTHORIZATION dbo');
IF SCHEMA_ID(N'inventory') IS NULL EXEC (N'CREATE SCHEMA inventory AUTHORIZATION dbo');
IF SCHEMA_ID(N'finance')   IS NULL EXEC (N'CREATE SCHEMA finance   AUTHORIZATION dbo');
IF SCHEMA_ID(N'shared')    IS NULL EXEC (N'CREATE SCHEMA shared    AUTHORIZATION dbo');
IF SCHEMA_ID(N'rpt')       IS NULL EXEC (N'CREATE SCHEMA rpt       AUTHORIZATION dbo');
GO

CREATE OR ALTER FUNCTION dbo.fn_currentBranch() RETURNS INT
AS BEGIN
    RETURN COALESCE(TRY_CAST(SESSION_CONTEXT(N'branchId') AS INT),
                    (SELECT branchId FROM dbo.users WHERE userId = dbo.fn_currentUser()));
END;
GO

CREATE OR ALTER FUNCTION dbo.fn_isAdmin() RETURNS BIT
AS BEGIN
    RETURN CASE WHEN EXISTS (SELECT 1 FROM dbo.users u JOIN dbo.roles r ON r.roleId = u.roleId
                             WHERE u.userId = dbo.fn_currentUser() AND r.roleName = N'Administrator')
                THEN 1 ELSE 0 END;
END;
GO

CREATE OR ALTER VIEW sales.vw_MyLeads AS
SELECT q.inquiryId, q.inquiryTime, q.inquiryType, q.source, q.status, q.priority,
       CASE q.priority WHEN 'Hot' THEN 1 WHEN 'High' THEN 2 WHEN 'Normal' THEN 3 ELSE 4 END AS priorityRank,
       c.fullName AS customerName, c.phone AS customerPhone,
       m.makeName, m.modelName, var.variantName, br.branchName,
       con.consultantId AS assignedConsultantId, u.fullName AS assignedConsultant,
       DATEDIFF(HOUR, q.inquiryTime, SYSDATETIME()) AS ageHours
FROM dbo.inquiries q
JOIN dbo.customers c  ON c.customerId = q.customerId
JOIN dbo.branches  br ON br.branchId  = q.branchId
LEFT JOIN dbo.variants  var ON var.variantId = q.variantId
LEFT JOIN dbo.carModels m   ON m.modelId     = var.modelId
LEFT JOIN dbo.consultantAssignments a ON a.inquiryId = q.inquiryId AND a.status IN ('Assigned','InProgress')
LEFT JOIN dbo.consultants con ON con.consultantId = a.consultantId
LEFT JOIN dbo.users u ON u.userId = con.userId
WHERE q.branchId = dbo.fn_currentBranch()
  AND q.status NOT IN ('Delivered','Lost')
  AND (a.assignmentId IS NULL OR con.userId = dbo.fn_currentUser());
GO

CREATE OR ALTER VIEW sales.vw_AvailableVehicles AS
SELECT v.vehicleId, v.vin, m.makeName, m.modelName, var.variantName, var.transmission,
       v.colour, v.vehicleCondition, v.mfgYear, v.mileage, v.sellingPrice,
       br.branchId, br.branchName, br.city
FROM dbo.vehicles v
JOIN dbo.variants  var ON var.variantId = v.variantId
JOIN dbo.carModels m   ON m.modelId     = var.modelId
JOIN dbo.branches  br  ON br.branchId   = v.branchId
WHERE v.status = 'Available';
GO

CREATE OR ALTER VIEW sales.vw_MyBookings AS
SELECT b.bookingId, b.bookingDate, b.status, c.fullName AS customerName,
       v.vin, m.makeName, m.modelName, var.variantName,
       v.sellingPrice, b.discountAmount,
       v.sellingPrice - b.discountAmount AS netPrice,
       b.advanceAmount,
       v.sellingPrice - b.discountAmount - b.advanceAmount AS balanceDue
FROM dbo.bookings b
JOIN dbo.consultants con ON con.consultantId = b.consultantId
JOIN dbo.customers   c   ON c.customerId     = b.customerId
JOIN dbo.vehicles    v   ON v.vehicleId      = b.vehicleId
JOIN dbo.variants    var ON var.variantId    = v.variantId
JOIN dbo.carModels   m   ON m.modelId        = var.modelId
WHERE con.userId = dbo.fn_currentUser();
GO

CREATE OR ALTER VIEW sales.vw_MyPerformance AS
SELECT con.consultantId, u.fullName, con.specialization, con.availabilityStatus, con.discountLimit,
       (SELECT COUNT(*) FROM dbo.consultantAssignments a WHERE a.consultantId = con.consultantId) AS leadsHandled,
       (SELECT COUNT(*) FROM dbo.bookings b WHERE b.consultantId = con.consultantId AND b.status <> 'Cancelled') AS bookings,
       (SELECT COUNT(*) FROM dbo.bookings b WHERE b.consultantId = con.consultantId AND b.status = 'Delivered')  AS delivered,
       (SELECT COALESCE(SUM(v.sellingPrice - b.discountAmount), 0)
          FROM dbo.bookings b JOIN dbo.vehicles v ON v.vehicleId = b.vehicleId
         WHERE b.consultantId = con.consultantId AND b.status IN ('Confirmed','Delivered')) AS salesValue,
       (SELECT COUNT(*) FROM dbo.consultantActivities x WHERE x.consultantId = con.consultantId) AS activities
FROM dbo.consultants con
JOIN dbo.users u ON u.userId = con.userId
WHERE con.userId = dbo.fn_currentUser();
GO

CREATE OR ALTER VIEW workshop.vw_BayStatus AS
SELECT b.bayId, b.branchId, br.branchName, b.bayNumber, b.bayType, b.status AS bayStatus,
       j.jobId, j.jobType, j.priority, j.dueAt, v.vin,
       CASE WHEN j.jobId IS NOT NULL AND j.dueAt < SYSDATETIME() THEN 1 ELSE 0 END AS isOverdue
FROM dbo.serviceBays b
JOIN dbo.branches br ON br.branchId = b.branchId
LEFT JOIN dbo.serviceJobs j ON j.bayId = b.bayId AND j.status = 'InProgress'
LEFT JOIN dbo.vehicles    v ON v.vehicleId = j.vehicleId
WHERE b.branchId = dbo.fn_currentBranch();
GO

CREATE OR ALTER VIEW workshop.vw_OpenJobs AS
SELECT j.jobId, j.branchId, j.jobType, j.priority, j.status, j.openedAt, j.dueAt,
       v.vin, m.modelName, c.fullName AS customerName, b.bayNumber,
       CASE WHEN j.dueAt < SYSDATETIME() THEN 1 ELSE 0 END AS isOverdue,
       CASE WHEN j.dueAt < SYSDATETIME() THEN DATEDIFF(MINUTE, j.dueAt, SYSDATETIME()) ELSE 0 END AS minutesOverdue,
       CASE WHEN EXISTS (SELECT 1 FROM dbo.jobEscalations e WHERE e.jobId = j.jobId AND e.resolvedAt IS NULL)
            THEN 1 ELSE 0 END AS isEscalated
FROM dbo.serviceJobs j
JOIN dbo.vehicles  v   ON v.vehicleId  = j.vehicleId
JOIN dbo.variants  var ON var.variantId = v.variantId
JOIN dbo.carModels m   ON m.modelId    = var.modelId
JOIN dbo.customers c   ON c.customerId = j.customerId
LEFT JOIN dbo.serviceBays b ON b.bayId = j.bayId
WHERE j.status IN ('Open','InProgress') AND j.branchId = dbo.fn_currentBranch();
GO

CREATE OR ALTER VIEW workshop.vw_BranchLoad AS
SELECT br.branchId, br.branchName, bays.usableBays, bays.occupiedBays, bays.freeBays,
       jobs.openJobs, jobs.urgentJobs, jobs.overdueJobs,
       CAST(100.0 * bays.occupiedBays / NULLIF(bays.usableBays, 0) AS DECIMAL(5,1)) AS loadPct
FROM dbo.branches br
CROSS APPLY (SELECT COUNT(CASE WHEN b.status <> 'Maintenance' THEN 1 END) AS usableBays,
                    COUNT(CASE WHEN b.status = 'Occupied' THEN 1 END)     AS occupiedBays,
                    COUNT(CASE WHEN b.status = 'Free' THEN 1 END)         AS freeBays
             FROM dbo.serviceBays b WHERE b.branchId = br.branchId) bays
CROSS APPLY (SELECT COUNT(*) AS openJobs,
                    COUNT(CASE WHEN j.priority = 'Urgent' THEN 1 END)      AS urgentJobs,
                    COUNT(CASE WHEN j.dueAt < SYSDATETIME() THEN 1 END)    AS overdueJobs
             FROM dbo.serviceJobs j WHERE j.branchId = br.branchId AND j.status IN ('Open','InProgress')) jobs;
GO

CREATE OR ALTER VIEW workshop.vw_JobPartsUsage AS
SELECT jp.jobId, j.branchId, si.sku, si.itemName, jp.qtyIssued, jp.qtyConsumed,
       jp.qtyIssued - jp.qtyConsumed AS qtyUnused
FROM dbo.jobParts jp
JOIN dbo.serviceJobs j  ON j.jobId  = jp.jobId
JOIN dbo.stockItems  si ON si.itemId = jp.itemId
WHERE j.branchId = dbo.fn_currentBranch();
GO

CREATE OR ALTER VIEW inventory.vw_VehicleStock AS
SELECT v.vehicleId, v.vin, m.makeName, m.modelName, var.variantName, v.colour, v.vehicleCondition,
       v.status, br.branchId, br.branchName, w.warehouseName,
       v.purchaseCost, v.sellingPrice, v.sellingPrice - v.purchaseCost AS grossMargin,
       DATEDIFF(DAY, v.arrivalDate, CAST(SYSDATETIME() AS DATE)) AS ageDays
FROM dbo.vehicles v
JOIN dbo.variants  var ON var.variantId = v.variantId
JOIN dbo.carModels m   ON m.modelId     = var.modelId
JOIN dbo.branches  br  ON br.branchId   = v.branchId
LEFT JOIN dbo.warehouses w ON w.warehouseId = v.warehouseId;
GO

CREATE OR ALTER VIEW inventory.vw_PartsStock AS
SELECT bs.branchId, br.branchName, si.itemId, si.sku, si.itemName, si.itemType,
       bs.quantityOnHand, bs.reorderLevel,
       CASE WHEN bs.quantityOnHand <= bs.reorderLevel THEN 1 ELSE 0 END AS isLow,
       CASE WHEN bs.quantityOnHand < bs.reorderLevel THEN bs.reorderLevel - bs.quantityOnHand ELSE 0 END AS shortfall,
       COALESCE((SELECT SUM(ws.quantityOnHand) FROM dbo.warehouseStock ws
                 JOIN dbo.warehouses w ON w.warehouseId = ws.warehouseId
                 WHERE w.branchId = bs.branchId AND ws.itemId = bs.itemId), 0) AS warehouseQty,
       si.unitCost, si.unitPrice
FROM dbo.branchStock bs
JOIN dbo.branches   br ON br.branchId = bs.branchId
JOIN dbo.stockItems si ON si.itemId   = bs.itemId;
GO

CREATE OR ALTER VIEW inventory.vw_LowStockAlerts AS
SELECT a.alertId, a.createdAt, br.branchName,
       CASE WHEN a.itemId IS NOT NULL THEN 'Part/Accessory' ELSE 'Vehicle variant' END AS alertKind,
       COALESCE(si.itemName, m.makeName + N' ' + m.modelName + N' ' + var.variantName) AS itemDescription,
       a.currentQty, a.thresholdQty, a.thresholdQty - a.currentQty AS shortBy
FROM dbo.inventoryAlerts a
JOIN dbo.branches br ON br.branchId = a.branchId
LEFT JOIN dbo.stockItems si ON si.itemId = a.itemId
LEFT JOIN dbo.variants  var ON var.variantId = a.variantId
LEFT JOIN dbo.carModels m   ON m.modelId = var.modelId
WHERE a.isResolved = 0;
GO

CREATE OR ALTER VIEW inventory.vw_PendingTransfers AS
SELECT 'Vehicle' AS transferKind, t.transferId, v.vin AS itemDescription, 1 AS quantity,
       fb.branchName AS fromBranch, tb.branchName AS toBranch,
       t.status, ar.status AS approvalStatus, t.requestedAt
FROM dbo.vehicleTransfers t
JOIN dbo.vehicles v ON v.vehicleId = t.vehicleId
JOIN dbo.branches fb ON fb.branchId = t.fromBranchId
JOIN dbo.branches tb ON tb.branchId = t.toBranchId
JOIN dbo.approvalRequests ar ON ar.approvalId = t.approvalId
WHERE t.status IN ('Pending','Approved','InTransit')
UNION ALL
SELECT 'Part/Accessory', t.transferId, si.itemName, t.quantity,
       fb.branchName, tb.branchName, t.status, ar.status, t.requestedAt
FROM dbo.stockTransfers t
JOIN dbo.stockItems si ON si.itemId = t.itemId
JOIN dbo.branches fb ON fb.branchId = t.fromBranchId
JOIN dbo.branches tb ON tb.branchId = t.toBranchId
JOIN dbo.approvalRequests ar ON ar.approvalId = t.approvalId
WHERE t.status IN ('Pending','Approved','InTransit');
GO

CREATE OR ALTER VIEW inventory.vw_StockAgeing AS
SELECT v.vehicleId, v.vin, m.modelName, var.variantName, br.branchName, v.status, v.arrivalDate,
       DATEDIFF(DAY, v.arrivalDate, CAST(SYSDATETIME() AS DATE)) AS ageDays,
       CASE WHEN DATEDIFF(DAY, v.arrivalDate, CAST(SYSDATETIME() AS DATE)) <= 30  THEN '0-30 days'
            WHEN DATEDIFF(DAY, v.arrivalDate, CAST(SYSDATETIME() AS DATE)) <= 60  THEN '31-60 days'
            WHEN DATEDIFF(DAY, v.arrivalDate, CAST(SYSDATETIME() AS DATE)) <= 90  THEN '61-90 days'
            ELSE '90+ days' END AS ageBucket
FROM dbo.vehicles v
JOIN dbo.variants  var ON var.variantId = v.variantId
JOIN dbo.carModels m   ON m.modelId     = var.modelId
JOIN dbo.branches  br  ON br.branchId   = v.branchId
WHERE v.status IN ('Available','Reserved','InTransit');
GO

CREATE OR ALTER VIEW finance.vw_InvoiceBalance AS
SELECT i.invoiceId, i.invoiceType, i.issuedAt, c.fullName AS customerName, i.status,
       i.totalAmount, p.paid AS amountPaid, i.totalAmount - p.paid AS balanceDue
FROM dbo.invoices i
JOIN dbo.customers c ON c.customerId = i.customerId
CROSS APPLY dbo.fn_invoicePaid(i.invoiceId) p;
GO

CREATE OR ALTER VIEW finance.vw_LedgerDetail AS
SELECT ft.transactionId, ft.transactionTime, br.branchName, ft.category, ft.direction, ft.amount,
       CASE WHEN ft.direction = 'In' THEN ft.amount ELSE -ft.amount END AS signedAmount,
       ft.sourceTable, ft.sourceId, u.fullName AS recordedBy
FROM dbo.financialTransactions ft
JOIN dbo.branches br ON br.branchId = ft.branchId
LEFT JOIN dbo.users u ON u.userId = ft.createdBy;
GO

CREATE OR ALTER VIEW finance.vw_BudgetVsActual AS
SELECT bb.branchId, br.branchName, bb.fiscalYear, bb.budgetCategory, bb.allocatedAmount,
       a.spent, bb.allocatedAmount - a.spent AS remaining,
       CAST(100.0 * a.spent / NULLIF(bb.allocatedAmount, 0) AS DECIMAL(6,1)) AS usedPct,
       CASE WHEN a.spent > bb.allocatedAmount THEN 1 ELSE 0 END AS isOverBudget
FROM dbo.branchBudgets bb
JOIN dbo.branches br ON br.branchId = bb.branchId
CROSS APPLY (SELECT COALESCE(SUM(e.amount), 0) AS spent
             FROM dbo.expenses e
             WHERE e.branchId = bb.branchId AND e.expenseCategory = bb.budgetCategory
               AND YEAR(e.expenseDate) = bb.fiscalYear) a;
GO

CREATE OR ALTER VIEW finance.vw_VehicleProfit AS
SELECT v.vehicleId, v.vin, m.modelName, var.variantName, br.branchName, b.bookingId, v.status,
       v.purchaseCost, v.sellingPrice, b.discountAmount,
       v.sellingPrice - b.discountAmount AS netRevenue,
       v.sellingPrice - b.discountAmount - v.purchaseCost AS grossProfit,
       CAST(100.0 * (v.sellingPrice - b.discountAmount - v.purchaseCost)
            / NULLIF(v.sellingPrice - b.discountAmount, 0) AS DECIMAL(6,2)) AS marginPct
FROM dbo.vehicles v
JOIN dbo.bookings  b   ON b.vehicleId = v.vehicleId AND b.status IN ('Confirmed','Delivered')
JOIN dbo.variants  var ON var.variantId = v.variantId
JOIN dbo.carModels m   ON m.modelId = var.modelId
JOIN dbo.branches  br  ON br.branchId = v.branchId
WHERE v.status IN ('Sold','Delivered');
GO

CREATE OR ALTER VIEW finance.vw_InstallmentsDue AS
SELECT s.installmentId, s.dueDate, s.amountDue, s.status,
       DATEDIFF(DAY, s.dueDate, CAST(SYSDATETIME() AS DATE)) AS daysLate,
       c.fullName AS customerName, f.financeType, f.bankName, b.bookingId
FROM dbo.installmentSchedule s
JOIN dbo.financingDetails f ON f.financeId = s.financeId
JOIN dbo.bookings  b ON b.bookingId  = f.bookingId
JOIN dbo.customers c ON c.customerId = b.customerId
WHERE s.status <> 'Paid';
GO

CREATE OR ALTER VIEW shared.vw_Branches AS
SELECT branchId, branchName, city, address, phone FROM dbo.branches;
GO

CREATE OR ALTER VIEW shared.vw_Catalog AS
SELECT var.variantId, m.makeName, m.modelName, m.bodyType, var.variantName, var.engineType,
       var.transmission, var.basePrice
FROM dbo.variants var JOIN dbo.carModels m ON m.modelId = var.modelId;
GO

CREATE OR ALTER VIEW shared.vw_MyApprovalInbox AS
SELECT a.approvalId, a.requestType, a.amount, a.remarks, a.requestedAt,
       DATEDIFF(HOUR, a.requestedAt, SYSDATETIME()) AS waitingHours,
       u.fullName AS requestedBy, br.branchName, r.roleName AS requiredRole
FROM dbo.approvalRequests a
JOIN dbo.users u    ON u.userId   = a.requestedBy
JOIN dbo.branches br ON br.branchId = u.branchId
JOIN dbo.roles r    ON r.roleId   = a.requiredRoleId
WHERE a.status = 'Pending' AND a.requestedBy <> dbo.fn_currentUser()
  AND (dbo.fn_isAdmin() = 1
       OR a.requiredRoleId = (SELECT roleId FROM dbo.users WHERE userId = dbo.fn_currentUser()));
GO

CREATE OR ALTER VIEW shared.vw_MyRequests AS
SELECT a.approvalId, a.requestType, a.amount, a.status, a.requestedAt,
       h.decision, h.comments, h.decidedAt, du.fullName AS decidedBy
FROM dbo.approvalRequests a
LEFT JOIN dbo.approvalHistory h ON h.approvalId = a.approvalId
LEFT JOIN dbo.users du ON du.userId = h.decidedBy
WHERE a.requestedBy = dbo.fn_currentUser();
GO

CREATE OR ALTER VIEW rpt.vw_SalesByBranchModel AS
SELECT br.branchId, br.branchName, m.makeName, m.modelName,
       YEAR(b.bookingDate) AS yr, MONTH(b.bookingDate) AS mth,
       COUNT(*) AS bookings,
       SUM(CASE WHEN b.status = 'Delivered' THEN 1 ELSE 0 END) AS delivered,
       SUM(v.sellingPrice - b.discountAmount) AS revenue
FROM dbo.bookings b
JOIN dbo.vehicles  v   ON v.vehicleId  = b.vehicleId
JOIN dbo.variants  var ON var.variantId = v.variantId
JOIN dbo.carModels m   ON m.modelId    = var.modelId
JOIN dbo.branches  br  ON br.branchId  = v.branchId
WHERE b.status <> 'Cancelled'
GROUP BY br.branchId, br.branchName, m.makeName, m.modelName, YEAR(b.bookingDate), MONTH(b.bookingDate);
GO

CREATE OR ALTER VIEW rpt.vw_InventoryUtilization AS
SELECT br.branchId, br.branchName, m.modelName, var.variantName,
       COUNT(*) AS totalUnits,
       SUM(CASE WHEN v.status = 'Available' THEN 1 ELSE 0 END) AS available,
       SUM(CASE WHEN v.status = 'Reserved'  THEN 1 ELSE 0 END) AS reserved,
       SUM(CASE WHEN v.status = 'InTransit' THEN 1 ELSE 0 END) AS inTransit,
       SUM(CASE WHEN v.status = 'Sold'      THEN 1 ELSE 0 END) AS sold,
       SUM(CASE WHEN v.status = 'Delivered' THEN 1 ELSE 0 END) AS delivered,
       CAST(100.0 * SUM(CASE WHEN v.status IN ('Reserved','Sold','Delivered') THEN 1 ELSE 0 END)
            / COUNT(*) AS DECIMAL(5,1)) AS utilizationPct,
       AVG(CASE WHEN v.status IN ('Available','Reserved')
                THEN DATEDIFF(DAY, v.arrivalDate, CAST(SYSDATETIME() AS DATE)) END) AS avgUnsoldAgeDays
FROM dbo.vehicles v
JOIN dbo.variants  var ON var.variantId = v.variantId
JOIN dbo.carModels m   ON m.modelId     = var.modelId
JOIN dbo.branches  br  ON br.branchId   = v.branchId
GROUP BY br.branchId, br.branchName, m.modelName, var.variantName;
GO

CREATE OR ALTER VIEW rpt.vw_StockAgeingSummary AS
SELECT branchName, ageBucket, COUNT(*) AS units
FROM inventory.vw_StockAgeing
GROUP BY branchName, ageBucket;
GO

CREATE OR ALTER VIEW rpt.vw_LeadResponse AS
SELECT q.inquiryId, q.branchId, br.branchName, q.inquiryType, q.priority, q.source, q.inquiryTime,
       YEAR(q.inquiryTime) AS yr, MONTH(q.inquiryTime) AS mth,
       fc.firstContactAt,
       DATEDIFF(MINUTE, q.inquiryTime, fc.firstContactAt) AS responseMinutes
FROM dbo.inquiries q
JOIN dbo.branches br ON br.branchId = q.branchId
OUTER APPLY (SELECT MIN(h.changedAt) AS firstContactAt
             FROM dbo.inquiryStatusHistory h
             WHERE h.inquiryId = q.inquiryId AND h.newStatus <> 'New') fc;
GO

CREATE OR ALTER VIEW rpt.vw_LeadResponseByBranch AS
SELECT branchId, branchName, yr, mth,
       COUNT(*) AS totalLeads,
       COUNT(responseMinutes) AS contactedLeads,
       AVG(CAST(responseMinutes AS FLOAT)) AS avgResponseMinutes,
       MAX(responseMinutes) AS maxResponseMinutes,
       CAST(100.0 * COUNT(CASE WHEN responseMinutes <= 60 THEN 1 END) / COUNT(*) AS DECIMAL(5,1)) AS pctWithin60Min
FROM rpt.vw_LeadResponse
GROUP BY branchId, branchName, yr, mth;
GO

CREATE OR ALTER VIEW rpt.vw_DeliveryTime AS
SELECT d.deliveryId, br.branchId, br.branchName, m.modelName, var.variantName,
       b.bookingDate, d.deliveredAt,
       YEAR(d.deliveredAt) AS yr, MONTH(d.deliveredAt) AS mth,
       DATEDIFF(DAY, b.bookingDate, d.deliveredAt) AS daysToDeliver
FROM dbo.deliveries d
JOIN dbo.bookings  b   ON b.bookingId  = d.bookingId
JOIN dbo.vehicles  v   ON v.vehicleId  = d.vehicleId
JOIN dbo.variants  var ON var.variantId = v.variantId
JOIN dbo.carModels m   ON m.modelId    = var.modelId
JOIN dbo.branches  br  ON br.branchId  = v.branchId
WHERE d.status = 'Delivered';
GO

CREATE OR ALTER VIEW rpt.vw_DeliveryTimeSummary AS
SELECT branchName, modelName, COUNT(*) AS deliveries,
       AVG(CAST(daysToDeliver AS FLOAT)) AS avgDays, MIN(daysToDeliver) AS fastestDays, MAX(daysToDeliver) AS slowestDays
FROM rpt.vw_DeliveryTime
GROUP BY branchName, modelName;
GO

CREATE OR ALTER VIEW rpt.vw_FinancialSummary AS
SELECT ft.branchId, br.branchName, YEAR(ft.transactionTime) AS yr, MONTH(ft.transactionTime) AS mth,
       SUM(CASE WHEN ft.category = 'Sale'        THEN ft.amount ELSE 0 END) AS salesIn,
       SUM(CASE WHEN ft.category = 'Expense'     THEN ft.amount ELSE 0 END) AS expensesOut,
       SUM(CASE WHEN ft.category = 'Procurement' THEN ft.amount ELSE 0 END) AS procurementOut,
       SUM(CASE WHEN ft.category = 'Refund'      THEN ft.amount ELSE 0 END) AS refundsOut,
       SUM(CASE WHEN ft.direction = 'In' THEN ft.amount ELSE -ft.amount END) AS netCash,
       COUNT(*) AS transactions
FROM dbo.financialTransactions ft
JOIN dbo.branches br ON br.branchId = ft.branchId
GROUP BY ft.branchId, br.branchName, YEAR(ft.transactionTime), MONTH(ft.transactionTime);
GO

CREATE OR ALTER VIEW rpt.vw_ApprovalWorkflow AS
SELECT a.requestType, YEAR(a.requestedAt) AS yr, MONTH(a.requestedAt) AS mth,
       COUNT(*) AS totalRequests,
       SUM(CASE WHEN a.status = 'Pending'  THEN 1 ELSE 0 END) AS pending,
       SUM(CASE WHEN a.status = 'Approved' THEN 1 ELSE 0 END) AS approved,
       SUM(CASE WHEN a.status = 'Rejected' THEN 1 ELSE 0 END) AS rejected,
       SUM(CASE WHEN a.status = 'Executed' THEN 1 ELSE 0 END) AS executed,
       AVG(CAST(DATEDIFF(MINUTE, a.requestedAt, h.decidedAt) AS FLOAT)) / 60.0 AS avgDecisionHours
FROM dbo.approvalRequests a
OUTER APPLY (SELECT MIN(x.decidedAt) AS decidedAt FROM dbo.approvalHistory x WHERE x.approvalId = a.approvalId) h
GROUP BY a.requestType, YEAR(a.requestedAt), MONTH(a.requestedAt);
GO

CREATE OR ALTER VIEW rpt.vw_ConsultantPerformance AS
SELECT con.consultantId, u.fullName, br.branchName, con.specialization,
       COUNT(DISTINCT a.assignmentId) AS leadsHandled,
       COUNT(DISTINCT CASE WHEN b.status <> 'Cancelled' THEN b.bookingId END) AS bookings,
       COUNT(DISTINCT CASE WHEN b.status = 'Delivered'  THEN b.bookingId END) AS delivered,
       COALESCE(SUM(CASE WHEN b.status IN ('Confirmed','Delivered') THEN v.sellingPrice - b.discountAmount END), 0) AS salesValue
FROM dbo.consultants con
JOIN dbo.users    u  ON u.userId   = con.userId
JOIN dbo.branches br ON br.branchId = con.branchId
LEFT JOIN dbo.consultantAssignments a ON a.consultantId = con.consultantId
LEFT JOIN dbo.bookings b ON b.consultantId = con.consultantId
LEFT JOIN dbo.vehicles v ON v.vehicleId = b.vehicleId
GROUP BY con.consultantId, u.fullName, br.branchName, con.specialization;
GO

CREATE OR ALTER VIEW rpt.vw_AuditTrail AS
SELECT a.auditId, a.actionTime, a.userId, u.username, u.fullName, r.roleName,
       a.actionType, a.tableName, a.recordId, a.oldValue, a.newValue, a.ipAddress
FROM dbo.auditLogs a
LEFT JOIN dbo.users u ON u.userId = a.userId
LEFT JOIN dbo.roles r ON r.roleId = u.roleId;
GO

DECLARE @r TABLE (roleName SYSNAME);
INSERT @r VALUES ('role_Administrator'),('role_SalesConsultant'),('role_WorkshopManager'),
                 ('role_InventoryManager'),('role_FinanceOfficer');
DECLARE @n SYSNAME;
DECLARE rc CURSOR LOCAL FAST_FORWARD FOR SELECT roleName FROM @r;
OPEN rc; FETCH NEXT FROM rc INTO @n;
WHILE @@FETCH_STATUS = 0
BEGIN
    IF DATABASE_PRINCIPAL_ID(@n) IS NULL EXEC (N'CREATE ROLE ' + @n);
    FETCH NEXT FROM rc INTO @n;
END;
CLOSE rc; DEALLOCATE rc;
GO

DENY SELECT, INSERT, UPDATE, DELETE ON SCHEMA::dbo TO role_SalesConsultant, role_WorkshopManager,
                                                       role_InventoryManager, role_FinanceOfficer;
GRANT EXECUTE ON dbo.fn_currentUser   TO role_SalesConsultant, role_WorkshopManager, role_InventoryManager, role_FinanceOfficer, role_Administrator;
GRANT EXECUTE ON dbo.fn_currentBranch TO role_SalesConsultant, role_WorkshopManager, role_InventoryManager, role_FinanceOfficer, role_Administrator;
GRANT EXECUTE ON dbo.fn_isAdmin       TO role_SalesConsultant, role_WorkshopManager, role_InventoryManager, role_FinanceOfficer, role_Administrator;

GRANT SELECT ON SCHEMA::shared TO role_Administrator, role_SalesConsultant, role_WorkshopManager,
                                  role_InventoryManager, role_FinanceOfficer;

GRANT SELECT ON SCHEMA::sales TO role_SalesConsultant;
GRANT SELECT ON rpt.vw_SalesByBranchModel   TO role_SalesConsultant;
GRANT SELECT ON rpt.vw_InventoryUtilization TO role_SalesConsultant;

GRANT SELECT ON SCHEMA::workshop TO role_WorkshopManager;

GRANT SELECT ON SCHEMA::inventory TO role_InventoryManager;
GRANT SELECT ON rpt.vw_InventoryUtilization TO role_InventoryManager;
GRANT SELECT ON rpt.vw_StockAgeingSummary   TO role_InventoryManager;
GRANT SELECT ON rpt.vw_SalesByBranchModel   TO role_InventoryManager;

GRANT SELECT ON SCHEMA::finance TO role_FinanceOfficer;
GRANT SELECT ON SCHEMA::rpt     TO role_FinanceOfficer;
DENY  SELECT ON rpt.vw_AuditTrail TO role_FinanceOfficer;

GRANT SELECT ON SCHEMA::sales     TO role_Administrator;
GRANT SELECT ON SCHEMA::workshop  TO role_Administrator;
GRANT SELECT ON SCHEMA::inventory TO role_Administrator;
GRANT SELECT ON SCHEMA::finance   TO role_Administrator;
GRANT SELECT ON SCHEMA::rpt       TO role_Administrator;
GRANT SELECT, INSERT, UPDATE, DELETE ON SCHEMA::dbo TO role_Administrator;

GRANT UNMASK TO role_FinanceOfficer;
GRANT UNMASK TO role_Administrator;
GO

CREATE OR ALTER VIEW rpt.vw_SalesSummaryMaterialized
WITH SCHEMABINDING
AS
SELECT v.branchId, var.modelId, b.status,
       YEAR(b.bookingDate)  AS yr,
       MONTH(b.bookingDate) AS mth,
       COUNT_BIG(*)         AS bookings,
       SUM(v.sellingPrice - b.discountAmount) AS revenue
FROM dbo.bookings b
JOIN dbo.vehicles v   ON v.vehicleId  = b.vehicleId
JOIN dbo.variants var ON var.variantId = v.variantId
GROUP BY v.branchId, var.modelId, b.status, YEAR(b.bookingDate), MONTH(b.bookingDate);
GO

CREATE OR ALTER VIEW perf.vw_IndexUsage AS
SELECT OBJECT_NAME(i.object_id) AS tableName, i.name AS indexName, i.type_desc,
       i.is_unique, i.has_filter,
       CAST(SUM(ps.used_page_count) * 8 / 1024.0 AS DECIMAL(10,2)) AS sizeMB,
       MAX(us.user_seeks + us.user_scans + us.user_lookups) AS reads,
       MAX(us.user_updates) AS writes
FROM sys.indexes i
JOIN sys.dm_db_partition_stats ps ON ps.object_id = i.object_id AND ps.index_id = i.index_id
LEFT JOIN sys.dm_db_index_usage_stats us
       ON us.object_id = i.object_id AND us.index_id = i.index_id AND us.database_id = DB_ID()
WHERE OBJECTPROPERTY(i.object_id, 'IsUserTable') = 1 AND i.name IS NOT NULL
GROUP BY i.object_id, i.name, i.type_desc, i.is_unique, i.has_filter;
GO
