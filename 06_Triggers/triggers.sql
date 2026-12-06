-- Database triggers and trigger functions.
GO

USE CarShowroomDB;
GO

CREATE OR ALTER FUNCTION dbo.fn_currentUser() RETURNS INT
AS BEGIN RETURN TRY_CAST(SESSION_CONTEXT(N'userId') AS INT); END;
GO

CREATE OR ALTER FUNCTION dbo.fn_largeProcurementLimit() RETURNS DECIMAL(12,2)
AS BEGIN RETURN 2000000.00; END;
GO

CREATE OR ALTER FUNCTION dbo.fn_paymentBranch(@paymentId INT) RETURNS TABLE
AS RETURN
    SELECT COALESCE(v.branchId, j.branchId, u.branchId) AS branchId
    FROM dbo.payments p
    LEFT JOIN dbo.invoices    i ON i.invoiceId = p.invoiceId
    LEFT JOIN dbo.bookings    b ON b.bookingId = COALESCE(p.bookingId, i.bookingId)
    LEFT JOIN dbo.vehicles    v ON v.vehicleId = b.vehicleId
    LEFT JOIN dbo.serviceJobs j ON j.jobId     = i.jobId
    JOIN      dbo.users       u ON u.userId    = p.receivedBy
    WHERE p.paymentId = @paymentId;
GO

CREATE OR ALTER FUNCTION dbo.fn_invoicePaid(@invoiceId INT) RETURNS TABLE
AS RETURN
    SELECT
      (SELECT COALESCE(SUM(p.amount),0) FROM dbo.payments p
        WHERE p.invoiceId = ib.invoiceId OR (p.invoiceId IS NULL AND p.bookingId = ib.bookingId))
    - (SELECT COALESCE(SUM(r.amount),0) FROM dbo.refunds r
        JOIN dbo.payments p2 ON p2.paymentId = r.paymentId
        WHERE r.status = 'Processed'
          AND (p2.invoiceId = ib.invoiceId OR (p2.invoiceId IS NULL AND p2.bookingId = ib.bookingId))) AS paid
    FROM dbo.invoices ib
    WHERE ib.invoiceId = @invoiceId;
GO

CREATE OR ALTER FUNCTION dbo.fn_bookingAdvance(@bookingId INT) RETURNS TABLE
AS RETURN
    SELECT
      (SELECT COALESCE(SUM(amount),0) FROM dbo.payments
        WHERE bookingId = @bookingId AND paymentType = 'Advance')
    - (SELECT COALESCE(SUM(r.amount),0) FROM dbo.refunds r
        JOIN dbo.payments p ON p.paymentId = r.paymentId
        WHERE r.status = 'Processed' AND p.bookingId = @bookingId AND p.paymentType = 'Advance') AS advance;
GO

CREATE OR ALTER TRIGGER dbo.trg_inquiries_status ON dbo.inquiries
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM deleted)
    BEGIN
        INSERT dbo.inquiryStatusHistory (inquiryId, changedBy, oldStatus, newStatus)
        SELECT inquiryId, dbo.fn_currentUser(), NULL, status FROM inserted;
        RETURN;
    END;
    IF NOT UPDATE(status) RETURN;

    IF EXISTS (
        SELECT 1
        FROM inserted i JOIN deleted d ON d.inquiryId = i.inquiryId
        CROSS APPLY (VALUES (
            CASE i.status WHEN 'New' THEN 1 WHEN 'Contacted' THEN 2 WHEN 'TestDrive' THEN 3
                          WHEN 'Negotiation' THEN 4 WHEN 'Booked' THEN 5 WHEN 'Delivered' THEN 6 ELSE 7 END,
            CASE d.status WHEN 'New' THEN 1 WHEN 'Contacted' THEN 2 WHEN 'TestDrive' THEN 3
                          WHEN 'Negotiation' THEN 4 WHEN 'Booked' THEN 5 WHEN 'Delivered' THEN 6 ELSE 7 END
        )) r(newRank, oldRank)
        WHERE i.status <> d.status
          AND ( d.status IN ('Delivered','Lost')
             OR (i.status <> 'Lost' AND r.newRank <= r.oldRank) ))
    BEGIN
        ROLLBACK TRANSACTION;
        THROW 50010, 'Invalid inquiry status change (cannot go backwards or reopen a closed inquiry).', 1;
    END;

    INSERT dbo.inquiryStatusHistory (inquiryId, changedBy, oldStatus, newStatus)
    SELECT i.inquiryId, dbo.fn_currentUser(), d.status, i.status
    FROM inserted i JOIN deleted d ON d.inquiryId = i.inquiryId
    WHERE i.status <> d.status;
END;
GO

CREATE OR ALTER TRIGGER dbo.trg_assignments_status ON dbo.consultantAssignments
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM deleted)
    BEGIN
        IF EXISTS (SELECT 1 FROM inserted i JOIN dbo.consultants c ON c.consultantId = i.consultantId
                   WHERE c.availabilityStatus NOT IN ('Available','Completed'))
        BEGIN
            ROLLBACK TRANSACTION;
            THROW 50011, 'Consultant is not available for a new assignment.', 1;
        END;
        IF EXISTS (SELECT 1 FROM inserted i
                   JOIN dbo.consultants c ON c.consultantId = i.consultantId
                   JOIN dbo.inquiries   q ON q.inquiryId    = i.inquiryId
                   WHERE c.branchId <> q.branchId)
        BEGIN
            ROLLBACK TRANSACTION;
            THROW 50012, 'Consultant works at a different branch than the inquiry.', 1;
        END;
        UPDATE c SET availabilityStatus = 'Assigned'
        FROM dbo.consultants c JOIN inserted i ON i.consultantId = c.consultantId
        WHERE i.status = 'Assigned';
        RETURN;
    END;

    IF NOT UPDATE(status) RETURN;
    UPDATE c SET availabilityStatus =
           CASE i.status WHEN 'InProgress' THEN 'Busy'
                         WHEN 'Completed'  THEN 'Completed'
                         WHEN 'Reassigned' THEN 'Available' END
    FROM dbo.consultants c
    JOIN inserted i ON i.consultantId = c.consultantId
    JOIN deleted  d ON d.assignmentId = i.assignmentId
    WHERE i.status <> d.status AND i.status IN ('InProgress','Completed','Reassigned');

    UPDATE a SET completedAt = SYSDATETIME()
    FROM dbo.consultantAssignments a JOIN inserted i ON i.assignmentId = a.assignmentId
    WHERE i.status IN ('Completed','Reassigned') AND a.completedAt IS NULL;
END;
GO

CREATE OR ALTER TRIGGER dbo.trg_testDrives_rules ON dbo.testDrives
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (
        SELECT 1 FROM inserted i
        JOIN dbo.testDrives t ON t.vehicleId = i.vehicleId AND t.testDriveId <> i.testDriveId
        WHERE i.outcome = 'Scheduled' AND t.outcome = 'Scheduled'
          AND ABS(DATEDIFF(MINUTE, t.scheduledAt, i.scheduledAt)) < 60)
    BEGIN
        ROLLBACK TRANSACTION;
        THROW 50013, 'This vehicle already has a test drive within one hour of that time.', 1;
    END;
    IF EXISTS (SELECT 1 FROM inserted i JOIN dbo.vehicles v ON v.vehicleId = i.vehicleId
               WHERE i.outcome = 'Scheduled' AND v.status NOT IN ('Available','Reserved'))
    BEGIN
        ROLLBACK TRANSACTION;
        THROW 50014, 'Vehicle is not available for a test drive.', 1;
    END;
    UPDATE q SET status = 'TestDrive'
    FROM dbo.inquiries q JOIN inserted i ON i.inquiryId = q.inquiryId
    WHERE q.status IN ('New','Contacted');
END;
GO

CREATE OR ALTER TRIGGER dbo.trg_vehicles_status_guard ON dbo.vehicles
AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT UPDATE(status) RETURN;
    IF EXISTS (
        SELECT 1 FROM inserted i JOIN deleted d ON d.vehicleId = i.vehicleId
        WHERE i.status <> d.status
          AND NOT EXISTS (SELECT 1 FROM (VALUES
                ('Available','Reserved'),('Available','InTransit'),
                ('Reserved','Available'),('Reserved','InTransit'),('Reserved','Sold'),
                ('InTransit','Available'),('InTransit','Reserved'),
                ('Sold','Delivered')) ok(fromS, toS)
              WHERE ok.fromS = d.status AND ok.toS = i.status))
    BEGIN
        ROLLBACK TRANSACTION;
        THROW 50020, 'Illegal vehicle status change (sold or reserved cars cannot be sold again).', 1;
    END;
END;
GO

CREATE OR ALTER TRIGGER dbo.trg_vehicles_stock_alert ON dbo.vehicles
AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @c TABLE (branchId INT, variantId INT, qty INT, minQty INT, PRIMARY KEY (branchId, variantId));
    INSERT @c (branchId, variantId, qty, minQty)
    SELECT a.branchId, a.variantId,
           (SELECT COUNT(*) FROM dbo.vehicles v
             WHERE v.branchId = a.branchId AND v.variantId = a.variantId AND v.status = 'Available'),
           t.minQty
    FROM (SELECT branchId, variantId FROM inserted UNION SELECT branchId, variantId FROM deleted) a
    JOIN dbo.variantThresholds t ON t.branchId = a.branchId AND t.variantId = a.variantId;

    INSERT dbo.inventoryAlerts (branchId, variantId, currentQty, thresholdQty)
    SELECT c.branchId, c.variantId, c.qty, c.minQty FROM @c c
    WHERE c.qty <= c.minQty
      AND NOT EXISTS (SELECT 1 FROM dbo.inventoryAlerts x
                      WHERE x.branchId = c.branchId AND x.variantId = c.variantId AND x.isResolved = 0);

    UPDATE x SET currentQty = c.qty, isResolved = CASE WHEN c.qty > c.minQty THEN 1 ELSE 0 END
    FROM dbo.inventoryAlerts x
    JOIN @c c ON c.branchId = x.branchId AND c.variantId = x.variantId
    WHERE x.isResolved = 0;
END;
GO

CREATE OR ALTER TRIGGER dbo.trg_bookings_rules ON dbo.bookings
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @isInsert BIT = CASE WHEN EXISTS (SELECT 1 FROM deleted) THEN 0 ELSE 1 END;

    IF @isInsert = 1
    BEGIN
        IF EXISTS (SELECT 1 FROM inserted i JOIN dbo.vehicles v ON v.vehicleId = i.vehicleId
                   WHERE v.status <> 'Available')
        BEGIN
            ROLLBACK TRANSACTION;
            THROW 50021, 'Vehicle is not available (already reserved, sold or in transit).', 1;
        END;
        IF EXISTS (SELECT 1 FROM inserted i JOIN dbo.inquiries q ON q.inquiryId = i.inquiryId
                   WHERE q.customerId <> i.customerId)
        BEGIN
            ROLLBACK TRANSACTION;
            THROW 50022, 'Booking customer does not match the inquiry customer.', 1;
        END;
    END;

    IF @isInsert = 1 OR UPDATE(discountAmount) OR UPDATE(approvalId)
    BEGIN
        IF EXISTS (
            SELECT 1 FROM inserted i
            JOIN dbo.vehicles    v ON v.vehicleId    = i.vehicleId
            JOIN dbo.consultants c ON c.consultantId = i.consultantId
            WHERE i.discountAmount > v.sellingPrice * c.discountLimit / 100.0
              AND NOT EXISTS (SELECT 1 FROM dbo.approvalRequests a
                              WHERE a.approvalId = i.approvalId AND a.requestType = 'Discount'
                                AND a.status IN ('Approved','Executed')))
        BEGIN
            ROLLBACK TRANSACTION;
            THROW 50023, 'Discount is above the consultant limit and has no approved Discount request.', 1;
        END;
    END;

    IF @isInsert = 1
    BEGIN
        UPDATE v SET status = 'Reserved'
        FROM dbo.vehicles v JOIN inserted i ON i.vehicleId = v.vehicleId;

        UPDATE q SET status = 'Booked'
        FROM dbo.inquiries q JOIN inserted i ON i.inquiryId = q.inquiryId
        WHERE q.status IN ('New','Contacted','TestDrive','Negotiation');
        RETURN;
    END;

    IF NOT UPDATE(status) RETURN;

    IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.bookingId = i.bookingId
               JOIN dbo.vehicles v ON v.vehicleId = i.vehicleId
               WHERE i.status = 'Cancelled' AND d.status <> 'Cancelled' AND v.status IN ('Sold','Delivered'))
    BEGIN
        ROLLBACK TRANSACTION;
        THROW 50024, 'A booking for a sold or delivered vehicle cannot be cancelled (use a refund).', 1;
    END;
    UPDATE v SET status = 'Available'
    FROM dbo.vehicles v
    JOIN inserted i ON i.vehicleId = v.vehicleId
    JOIN deleted  d ON d.bookingId = i.bookingId
    WHERE i.status = 'Cancelled' AND d.status <> 'Cancelled' AND v.status = 'Reserved';

    UPDATE q SET status = 'Lost'
    FROM dbo.inquiries q
    JOIN inserted i ON i.inquiryId = q.inquiryId
    JOIN deleted  d ON d.bookingId = i.bookingId
    WHERE i.status = 'Cancelled' AND d.status <> 'Cancelled' AND q.status = 'Booked';
END;
GO

CREATE OR ALTER TRIGGER dbo.trg_deliveries_complete ON dbo.deliveries
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM inserted i JOIN dbo.bookings b ON b.bookingId = i.bookingId
               WHERE b.vehicleId <> i.vehicleId)
    BEGIN
        ROLLBACK TRANSACTION;
        THROW 50025, 'Delivery vehicle does not match the booked vehicle.', 1;
    END;

    IF EXISTS (SELECT 1 FROM inserted i
               JOIN dbo.vehicles v ON v.vehicleId = i.vehicleId
               JOIN dbo.bookings b ON b.bookingId = i.bookingId
               LEFT JOIN deleted d ON d.deliveryId = i.deliveryId
               WHERE i.status = 'Delivered' AND (d.deliveryId IS NULL OR d.status <> 'Delivered')
                 AND (v.status <> 'Sold' OR b.status <> 'Confirmed'))
    BEGIN
        ROLLBACK TRANSACTION;
        THROW 50026, 'Delivery needs a fully paid (Sold) vehicle and a Confirmed booking.', 1;
    END;

    UPDATE d SET deliveredAt = SYSDATETIME()
    FROM dbo.deliveries d JOIN inserted i ON i.deliveryId = d.deliveryId
    WHERE i.status = 'Delivered' AND d.deliveredAt IS NULL;

    UPDATE v SET status = 'Delivered'
    FROM dbo.vehicles v JOIN inserted i ON i.vehicleId = v.vehicleId
    WHERE i.status = 'Delivered' AND v.status = 'Sold';

    UPDATE b SET status = 'Delivered'
    FROM dbo.bookings b JOIN inserted i ON i.bookingId = b.bookingId
    WHERE i.status = 'Delivered' AND b.status = 'Confirmed';

    UPDATE q SET status = 'Delivered'
    FROM dbo.inquiries q
    JOIN dbo.bookings b ON b.inquiryId = q.inquiryId
    JOIN inserted i ON i.bookingId = b.bookingId
    WHERE i.status = 'Delivered' AND q.status = 'Booked';

    UPDATE a SET status = 'Completed'
    FROM dbo.consultantAssignments a
    JOIN dbo.bookings b ON b.inquiryId = a.inquiryId
    JOIN inserted i ON i.bookingId = b.bookingId
    WHERE i.status = 'Delivered' AND a.status IN ('Assigned','InProgress');
END;
GO

CREATE OR ALTER TRIGGER dbo.trg_invoices_rules ON dbo.invoices
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (
        SELECT 1 FROM inserted i
        LEFT JOIN dbo.bookings    b ON b.bookingId = i.bookingId
        LEFT JOIN dbo.serviceJobs j ON j.jobId     = i.jobId
        WHERE (i.invoiceType = 'Sale'    AND i.bookingId IS NULL)
           OR (i.invoiceType = 'Service' AND i.jobId     IS NULL)
           OR (i.bookingId IS NOT NULL AND b.customerId <> i.customerId)
           OR (i.jobId     IS NOT NULL AND j.customerId <> i.customerId))
    BEGIN
        ROLLBACK TRANSACTION;
        THROW 50030, 'Invoice type or customer does not match its booking / service job.', 1;
    END;
END;
GO

CREATE OR ALTER TRIGGER dbo.trg_invoiceItems_rules ON dbo.invoiceItems
AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;

    IF EXISTS (SELECT 1 FROM inserted ii
               JOIN dbo.invoices i ON i.invoiceId = ii.invoiceId
               LEFT JOIN dbo.bookings b ON b.bookingId = i.bookingId
               WHERE ii.vehicleId IS NOT NULL AND (b.bookingId IS NULL OR b.vehicleId <> ii.vehicleId))
    BEGIN
        ROLLBACK TRANSACTION;
        THROW 50031, 'Invoice vehicle line does not match the booked vehicle.', 1;
    END;

    UPDATE i SET totalAmount = COALESCE((SELECT SUM(x.lineTotal) FROM dbo.invoiceItems x WHERE x.invoiceId = i.invoiceId), 0)
    FROM dbo.invoices i
    WHERE i.invoiceId IN (SELECT invoiceId FROM inserted UNION SELECT invoiceId FROM deleted);

    UPDATE i SET status = CASE WHEN i.totalAmount > 0 AND p.paid >= i.totalAmount THEN 'Paid'
                               WHEN p.paid > 0 THEN 'Partial' ELSE 'Unpaid' END
    FROM dbo.invoices i
    CROSS APPLY dbo.fn_invoicePaid(i.invoiceId) p
    WHERE i.status <> 'Cancelled'
      AND i.invoiceId IN (SELECT invoiceId FROM inserted UNION SELECT invoiceId FROM deleted);

    DECLARE @d TABLE (branchId INT, itemId INT, delta INT, PRIMARY KEY (branchId, itemId));
    INSERT @d (branchId, itemId, delta)
    SELECT v.branchId, x.itemId, SUM(x.q)
    FROM (SELECT invoiceId, itemId, quantity AS q FROM inserted WHERE itemId IS NOT NULL
          UNION ALL
          SELECT invoiceId, itemId, -quantity FROM deleted WHERE itemId IS NOT NULL) x
    JOIN dbo.invoices i ON i.invoiceId = x.invoiceId AND i.invoiceType = 'Sale'
    JOIN dbo.bookings b ON b.bookingId = i.bookingId
    JOIN dbo.vehicles v ON v.vehicleId = b.vehicleId
    GROUP BY v.branchId, x.itemId
    HAVING SUM(x.q) <> 0;

    IF EXISTS (SELECT 1 FROM @d d WHERE d.delta > 0 AND NOT EXISTS
               (SELECT 1 FROM dbo.branchStock s WHERE s.branchId = d.branchId AND s.itemId = d.itemId))
    BEGIN
        ROLLBACK TRANSACTION;
        THROW 50032, 'Item is not stocked at this branch.', 1;
    END;
    IF EXISTS (SELECT 1 FROM @d d JOIN dbo.branchStock s ON s.branchId = d.branchId AND s.itemId = d.itemId
               WHERE s.quantityOnHand < d.delta)
    BEGIN
        ROLLBACK TRANSACTION;
        THROW 50033, 'Insufficient stock for this sale.', 1;
    END;
    UPDATE s SET quantityOnHand = s.quantityOnHand - d.delta
    FROM dbo.branchStock s JOIN @d d ON d.branchId = s.branchId AND d.itemId = s.itemId;
END;
GO

CREATE OR ALTER TRIGGER dbo.trg_payments_after_insert ON dbo.payments
AFTER INSERT
AS
BEGIN
    SET NOCOUNT ON;

    INSERT dbo.financialTransactions (branchId, createdBy, category, direction, amount, sourceTable, sourceId)
    SELECT bch.branchId, i.receivedBy, 'Sale', 'In', i.amount, 'payments', i.paymentId
    FROM inserted i CROSS APPLY dbo.fn_paymentBranch(i.paymentId) bch;

    UPDATE b SET status = 'Confirmed'
    FROM dbo.bookings b
    WHERE b.status = 'Pending' AND b.bookingId IN (SELECT bookingId FROM inserted WHERE bookingId IS NOT NULL);

    UPDATE b SET advanceAmount = a.advance
    FROM dbo.bookings b
    CROSS APPLY dbo.fn_bookingAdvance(b.bookingId) a
    WHERE b.bookingId IN (SELECT bookingId FROM inserted WHERE bookingId IS NOT NULL AND paymentType = 'Advance');

    DECLARE @inv TABLE (invoiceId INT PRIMARY KEY);
    INSERT @inv
    SELECT invoiceId FROM inserted WHERE invoiceId IS NOT NULL
    UNION
    SELECT i.invoiceId FROM dbo.invoices i
    JOIN inserted p ON p.bookingId = i.bookingId
    WHERE p.bookingId IS NOT NULL AND i.invoiceType = 'Sale';

    IF EXISTS (SELECT 1 FROM dbo.invoices i JOIN @inv x ON x.invoiceId = i.invoiceId
               CROSS APPLY dbo.fn_invoicePaid(i.invoiceId) p
               WHERE i.totalAmount > 0 AND p.paid > i.totalAmount)
    BEGIN
        ROLLBACK TRANSACTION;
        THROW 50034, 'Payment would exceed the invoice total.', 1;
    END;

    UPDATE i SET status = CASE WHEN i.totalAmount > 0 AND p.paid >= i.totalAmount THEN 'Paid'
                               WHEN p.paid > 0 THEN 'Partial' ELSE 'Unpaid' END
    FROM dbo.invoices i JOIN @inv x ON x.invoiceId = i.invoiceId
    CROSS APPLY dbo.fn_invoicePaid(i.invoiceId) p
    WHERE i.status <> 'Cancelled';

    UPDATE v SET status = 'Sold'
    FROM dbo.vehicles v
    JOIN dbo.bookings b ON b.vehicleId = v.vehicleId
    JOIN dbo.invoices i ON i.bookingId = b.bookingId AND i.invoiceType = 'Sale' AND i.status = 'Paid'
    JOIN @inv x ON x.invoiceId = i.invoiceId
    WHERE v.status = 'Reserved';
END;
GO

CREATE OR ALTER TRIGGER dbo.trg_refunds_rules ON dbo.refunds
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @isInsert BIT = CASE WHEN EXISTS (SELECT 1 FROM deleted) THEN 0 ELSE 1 END;

    IF EXISTS (SELECT 1 FROM inserted i
               JOIN dbo.approvalRequests a ON a.approvalId = i.approvalId
               WHERE a.requestType <> 'Refund')
    BEGIN
        ROLLBACK TRANSACTION;
        THROW 50035, 'Refund must be linked to a Refund approval request.', 1;
    END;

    IF EXISTS (SELECT 1 FROM inserted i JOIN dbo.payments p ON p.paymentId = i.paymentId
               WHERE i.status <> 'Rejected'
                 AND i.amount + COALESCE((SELECT SUM(r.amount) FROM dbo.refunds r
                                          WHERE r.paymentId = i.paymentId AND r.status <> 'Rejected'
                                            AND r.refundId <> i.refundId), 0) > p.amount)
    BEGIN
        ROLLBACK TRANSACTION;
        THROW 50036, 'Total refunds would exceed the original payment.', 1;
    END;

    IF @isInsert = 1 OR NOT UPDATE(status) RETURN;

    IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.refundId = i.refundId
               JOIN dbo.approvalRequests a ON a.approvalId = i.approvalId
               WHERE i.status IN ('Approved','Processed') AND d.status <> i.status
                 AND a.status NOT IN ('Approved','Executed'))
    BEGIN
        ROLLBACK TRANSACTION;
        THROW 50037, 'Refund can only be executed after its approval request is Approved.', 1;
    END;

    UPDATE r SET processedAt = SYSDATETIME()
    FROM dbo.refunds r
    JOIN inserted i ON i.refundId = r.refundId JOIN deleted d ON d.refundId = i.refundId
    WHERE i.status = 'Processed' AND d.status <> 'Processed';

    INSERT dbo.financialTransactions (branchId, createdBy, category, direction, amount, sourceTable, sourceId)
    SELECT bch.branchId, dbo.fn_currentUser(), 'Refund', 'Out', i.amount, 'refunds', i.refundId
    FROM inserted i JOIN deleted d ON d.refundId = i.refundId
    CROSS APPLY dbo.fn_paymentBranch(i.paymentId) bch
    WHERE i.status = 'Processed' AND d.status <> 'Processed';

    UPDATE a SET status = 'Executed'
    FROM dbo.approvalRequests a
    JOIN inserted i ON i.approvalId = a.approvalId JOIN deleted d ON d.refundId = i.refundId
    WHERE i.status = 'Processed' AND d.status <> 'Processed' AND a.status = 'Approved';

    UPDATE b SET advanceAmount = a.advance
    FROM dbo.bookings b CROSS APPLY dbo.fn_bookingAdvance(b.bookingId) a
    WHERE b.bookingId IN (SELECT p.bookingId FROM inserted i JOIN dbo.payments p ON p.paymentId = i.paymentId
                          WHERE i.status = 'Processed' AND p.bookingId IS NOT NULL AND p.paymentType = 'Advance');

    UPDATE inv SET status = CASE WHEN inv.totalAmount > 0 AND pd.paid >= inv.totalAmount THEN 'Paid'
                                 WHEN pd.paid > 0 THEN 'Partial' ELSE 'Unpaid' END
    FROM dbo.invoices inv
    CROSS APPLY dbo.fn_invoicePaid(inv.invoiceId) pd
    WHERE inv.status <> 'Cancelled'
      AND inv.invoiceId IN (SELECT COALESCE(p.invoiceId, i2.invoiceId)
                            FROM inserted i
                            JOIN dbo.payments p ON p.paymentId = i.paymentId
                            LEFT JOIN dbo.invoices i2 ON i2.bookingId = p.bookingId AND i2.invoiceType = 'Sale'
                            WHERE i.status = 'Processed');
END;
GO

CREATE OR ALTER TRIGGER dbo.trg_expenses_ledger ON dbo.expenses
AFTER INSERT
AS
BEGIN
    SET NOCOUNT ON;
    INSERT dbo.financialTransactions (branchId, createdBy, category, direction, amount, sourceTable, sourceId)
    SELECT branchId, createdBy, 'Expense', 'Out', amount, 'expenses', expenseId
    FROM inserted
    WHERE orderId IS NULL;
END;
GO

CREATE OR ALTER TRIGGER dbo.trg_procOrders_rules ON dbo.procurementOrders
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (
        SELECT 1 FROM inserted i
        LEFT JOIN deleted d ON d.orderId = i.orderId
        WHERE i.status IN ('Ordered','Received')
          AND (d.orderId IS NULL OR d.status <> i.status)
          AND i.totalCost >= dbo.fn_largeProcurementLimit()
          AND NOT EXISTS (SELECT 1 FROM dbo.approvalRequests a
                          WHERE a.approvalId = i.approvalId AND a.requestType = 'Procurement'
                            AND a.status IN ('Approved','Executed')))
    BEGIN
        ROLLBACK TRANSACTION;
        THROW 50040, 'Large procurement order needs an approved Procurement request before it is placed.', 1;
    END;

    INSERT dbo.financialTransactions (branchId, createdBy, category, direction, amount, sourceTable, sourceId)
    SELECT i.branchId, i.createdBy, 'Procurement', 'Out', i.totalCost, 'procurementOrders', i.orderId
    FROM inserted i JOIN deleted d ON d.orderId = i.orderId
    WHERE i.status = 'Received' AND d.status <> 'Received' AND i.totalCost > 0;

    UPDATE a SET status = 'Executed'
    FROM dbo.approvalRequests a
    JOIN inserted i ON i.approvalId = a.approvalId JOIN deleted d ON d.orderId = i.orderId
    WHERE i.status = 'Received' AND d.status <> 'Received' AND a.status = 'Approved';
END;
GO

CREATE OR ALTER TRIGGER dbo.trg_procItems_receive ON dbo.procurementOrderItems
AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT UPDATE(receivedQuantity) RETURN;

    DECLARE @d TABLE (branchId INT, itemId INT, delta INT, PRIMARY KEY (branchId, itemId));
    INSERT @d (branchId, itemId, delta)
    SELECT o.branchId, i.itemId, SUM(i.receivedQuantity - d.receivedQuantity)
    FROM inserted i
    JOIN deleted d ON d.orderItemId = i.orderItemId
    JOIN dbo.procurementOrders o ON o.orderId = i.orderId
    WHERE i.itemId IS NOT NULL AND i.receivedQuantity <> d.receivedQuantity
    GROUP BY o.branchId, i.itemId;

    MERGE dbo.branchStock AS s
    USING @d AS d ON s.branchId = d.branchId AND s.itemId = d.itemId
    WHEN MATCHED THEN UPDATE SET quantityOnHand = s.quantityOnHand + d.delta
    WHEN NOT MATCHED AND d.delta > 0 THEN INSERT (branchId, itemId, quantityOnHand) VALUES (d.branchId, d.itemId, d.delta);

    UPDATE o SET status = 'Received'
    FROM dbo.procurementOrders o
    WHERE o.status = 'Ordered'
      AND o.orderId IN (SELECT orderId FROM inserted)
      AND NOT EXISTS (SELECT 1 FROM dbo.procurementOrderItems x
                      WHERE x.orderId = o.orderId AND x.receivedQuantity < x.quantity);
END;
GO

CREATE OR ALTER TRIGGER dbo.trg_approvalHistory_decide ON dbo.approvalHistory
AFTER INSERT
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM inserted i JOIN dbo.approvalRequests a ON a.approvalId = i.approvalId
               WHERE a.status <> 'Pending')
    BEGIN
        ROLLBACK TRANSACTION;
        THROW 50050, 'This request has already been decided.', 1;
    END;
    IF EXISTS (SELECT 1 FROM inserted i
               JOIN dbo.approvalRequests a ON a.approvalId = i.approvalId
               JOIN dbo.users u ON u.userId = i.decidedBy
               JOIN dbo.roles r ON r.roleId = u.roleId
               WHERE u.roleId <> a.requiredRoleId AND r.roleName <> N'Administrator')
    BEGIN
        ROLLBACK TRANSACTION;
        THROW 50051, 'You do not hold the role required to decide this request.', 1;
    END;
    IF EXISTS (SELECT 1 FROM inserted i JOIN dbo.approvalRequests a ON a.approvalId = i.approvalId
               WHERE a.requestedBy = i.decidedBy)
    BEGIN
        ROLLBACK TRANSACTION;
        THROW 50052, 'Nobody can approve their own request.', 1;
    END;
    UPDATE a SET status = i.decision
    FROM dbo.approvalRequests a JOIN inserted i ON i.approvalId = a.approvalId;
END;
GO

CREATE OR ALTER TRIGGER dbo.trg_approvalRequests_guard ON dbo.approvalRequests
AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT UPDATE(status) RETURN;
    IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.approvalId = i.approvalId
               WHERE i.status <> d.status
                 AND NOT ( (d.status = 'Pending'  AND i.status IN ('Approved','Rejected'))
                        OR (d.status = 'Approved' AND i.status = 'Executed') ))
       OR EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.approvalId = i.approvalId
                  WHERE i.status IN ('Approved','Rejected') AND d.status = 'Pending'
                    AND NOT EXISTS (SELECT 1 FROM dbo.approvalHistory h
                                    WHERE h.approvalId = i.approvalId AND h.decision = i.status))
    BEGIN
        ROLLBACK TRANSACTION;
        THROW 50053, 'Approval status can only change through a recorded decision.', 1;
    END;
END;
GO

CREATE OR ALTER TRIGGER dbo.trg_vehicleTransfers_flow ON dbo.vehicleTransfers
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM deleted)
    BEGIN
        IF EXISTS (SELECT 1 FROM inserted i JOIN dbo.vehicles v ON v.vehicleId = i.vehicleId
                   WHERE v.branchId <> i.fromBranchId)
        BEGIN
            ROLLBACK TRANSACTION;
            THROW 50041, 'Vehicle is not at the stated source branch.', 1;
        END;
        IF EXISTS (SELECT 1 FROM inserted i JOIN dbo.approvalRequests a ON a.approvalId = i.approvalId
                   WHERE a.requestType <> 'Transfer')
        BEGIN
            ROLLBACK TRANSACTION;
            THROW 50042, 'Transfer must be linked to a Transfer approval request.', 1;
        END;
        RETURN;
    END;
    IF NOT UPDATE(status) RETURN;

    IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.transferId = i.transferId
               WHERE i.status <> d.status
                 AND NOT EXISTS (SELECT 1 FROM (VALUES ('Pending','Approved'),('Pending','Rejected'),
                                 ('Approved','InTransit'),('InTransit','Completed')) ok(f,t)
                                 WHERE ok.f = d.status AND ok.t = i.status))
    BEGIN
        ROLLBACK TRANSACTION;
        THROW 50043, 'Illegal transfer status change.', 1;
    END;
    IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.transferId = i.transferId
               JOIN dbo.approvalRequests a ON a.approvalId = i.approvalId
               WHERE i.status IN ('Approved','InTransit','Completed') AND i.status <> d.status
                 AND a.status NOT IN ('Approved','Executed'))
    BEGIN
        ROLLBACK TRANSACTION;
        THROW 50044, 'Transfer can only run after its approval request is Approved.', 1;
    END;

    UPDATE v SET status = 'InTransit'
    FROM dbo.vehicles v
    JOIN inserted i ON i.vehicleId = v.vehicleId JOIN deleted d ON d.transferId = i.transferId
    WHERE i.status = 'InTransit' AND d.status <> 'InTransit';

    UPDATE v SET branchId = i.toBranchId, warehouseId = NULL,
                 status = CASE WHEN EXISTS (SELECT 1 FROM dbo.bookings b
                                            WHERE b.vehicleId = v.vehicleId
                                              AND b.status IN ('Pending','Confirmed'))
                               THEN 'Reserved' ELSE 'Available' END
    FROM dbo.vehicles v
    JOIN inserted i ON i.vehicleId = v.vehicleId JOIN deleted d ON d.transferId = i.transferId
    WHERE i.status = 'Completed' AND d.status <> 'Completed';

    UPDATE t SET completedAt = SYSDATETIME()
    FROM dbo.vehicleTransfers t JOIN inserted i ON i.transferId = t.transferId
    WHERE i.status = 'Completed' AND t.completedAt IS NULL;

    UPDATE a SET status = 'Executed'
    FROM dbo.approvalRequests a
    JOIN inserted i ON i.approvalId = a.approvalId JOIN deleted d ON d.transferId = i.transferId
    WHERE i.status = 'Completed' AND d.status <> 'Completed' AND a.status = 'Approved';
END;
GO

CREATE OR ALTER TRIGGER dbo.trg_stockTransfers_flow ON dbo.stockTransfers
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM deleted)
    BEGIN
        IF EXISTS (SELECT 1 FROM inserted i JOIN dbo.approvalRequests a ON a.approvalId = i.approvalId
                   WHERE a.requestType <> 'Transfer')
        BEGIN
            ROLLBACK TRANSACTION;
            THROW 50042, 'Transfer must be linked to a Transfer approval request.', 1;
        END;
        RETURN;
    END;
    IF NOT UPDATE(status) RETURN;

    IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.transferId = i.transferId
               WHERE i.status <> d.status
                 AND NOT EXISTS (SELECT 1 FROM (VALUES ('Pending','Approved'),('Pending','Rejected'),
                                 ('Approved','InTransit'),('InTransit','Completed')) ok(f,t)
                                 WHERE ok.f = d.status AND ok.t = i.status))
    BEGIN
        ROLLBACK TRANSACTION;
        THROW 50043, 'Illegal transfer status change.', 1;
    END;
    IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.transferId = i.transferId
               JOIN dbo.approvalRequests a ON a.approvalId = i.approvalId
               WHERE i.status IN ('Approved','InTransit','Completed') AND i.status <> d.status
                 AND a.status NOT IN ('Approved','Executed'))
    BEGIN
        ROLLBACK TRANSACTION;
        THROW 50044, 'Transfer can only run after its approval request is Approved.', 1;
    END;

    IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.transferId = i.transferId
               WHERE i.status = 'InTransit' AND d.status <> 'InTransit'
                 AND NOT EXISTS (SELECT 1 FROM dbo.branchStock s
                                 WHERE s.branchId = i.fromBranchId AND s.itemId = i.itemId
                                   AND s.quantityOnHand >= i.quantity))
    BEGIN
        ROLLBACK TRANSACTION;
        THROW 50045, 'Source branch does not have enough stock for this transfer.', 1;
    END;
    UPDATE s SET quantityOnHand = s.quantityOnHand - i.quantity
    FROM dbo.branchStock s
    JOIN inserted i ON i.fromBranchId = s.branchId AND i.itemId = s.itemId
    JOIN deleted  d ON d.transferId = i.transferId
    WHERE i.status = 'InTransit' AND d.status <> 'InTransit';

    MERGE dbo.branchStock AS s
    USING (SELECT i.toBranchId AS branchId, i.itemId, SUM(i.quantity) AS qty
           FROM inserted i JOIN deleted d ON d.transferId = i.transferId
           WHERE i.status = 'Completed' AND d.status <> 'Completed'
           GROUP BY i.toBranchId, i.itemId) AS src
      ON s.branchId = src.branchId AND s.itemId = src.itemId
    WHEN MATCHED THEN UPDATE SET quantityOnHand = s.quantityOnHand + src.qty
    WHEN NOT MATCHED THEN INSERT (branchId, itemId, quantityOnHand) VALUES (src.branchId, src.itemId, src.qty);

    UPDATE t SET completedAt = SYSDATETIME()
    FROM dbo.stockTransfers t JOIN inserted i ON i.transferId = t.transferId
    WHERE i.status = 'Completed' AND t.completedAt IS NULL;

    UPDATE a SET status = 'Executed'
    FROM dbo.approvalRequests a
    JOIN inserted i ON i.approvalId = a.approvalId JOIN deleted d ON d.transferId = i.transferId
    WHERE i.status = 'Completed' AND d.status <> 'Completed' AND a.status = 'Approved';
END;
GO

CREATE OR ALTER TRIGGER dbo.trg_branchStock_alert ON dbo.branchStock
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    INSERT dbo.inventoryAlerts (branchId, itemId, currentQty, thresholdQty)
    SELECT i.branchId, i.itemId, i.quantityOnHand, i.reorderLevel FROM inserted i
    WHERE i.quantityOnHand <= i.reorderLevel
      AND NOT EXISTS (SELECT 1 FROM dbo.inventoryAlerts x
                      WHERE x.branchId = i.branchId AND x.itemId = i.itemId AND x.isResolved = 0);

    UPDATE x SET currentQty = i.quantityOnHand, isResolved = CASE WHEN i.quantityOnHand > i.reorderLevel THEN 1 ELSE 0 END
    FROM dbo.inventoryAlerts x
    JOIN inserted i ON i.branchId = x.branchId AND i.itemId = x.itemId
    WHERE x.isResolved = 0;
END;
GO

CREATE OR ALTER TRIGGER dbo.trg_serviceJobs_rules ON dbo.serviceJobs
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @isInsert BIT = CASE WHEN EXISTS (SELECT 1 FROM deleted) THEN 0 ELSE 1 END;

    IF @isInsert = 1
    BEGIN
        IF EXISTS (SELECT 1 FROM inserted WHERE status = 'InProgress')
        BEGIN
            ROLLBACK TRANSACTION;
            THROW 50065, 'Create the job as Open, then start it (this occupies the bay).', 1;
        END;
        IF EXISTS (SELECT 1 FROM inserted j JOIN dbo.vehicles v ON v.vehicleId = j.vehicleId
                   WHERE v.status NOT IN ('Sold','Delivered'))
        BEGIN
            ROLLBACK TRANSACTION;
            THROW 50060, 'Service jobs are only for vehicles sold by the showroom.', 1;
        END;
        IF EXISTS (SELECT 1 FROM inserted j JOIN dbo.bookings b ON b.vehicleId = j.vehicleId
                   WHERE b.status IN ('Confirmed','Delivered') AND b.customerId <> j.customerId)
        BEGIN
            ROLLBACK TRANSACTION;
            THROW 50061, 'Job customer is not the customer who bought this vehicle.', 1;
        END;
        IF EXISTS (SELECT 1 FROM inserted j JOIN dbo.serviceBays b ON b.bayId = j.bayId
                   WHERE b.branchId <> j.branchId)
        BEGIN
            ROLLBACK TRANSACTION;
            THROW 50062, 'Service bay belongs to a different branch.', 1;
        END;
    END;

    IF @isInsert = 0 AND UPDATE(status)
    BEGIN
        IF EXISTS (SELECT 1 FROM inserted j JOIN deleted d ON d.jobId = j.jobId
                   LEFT JOIN dbo.serviceBays b ON b.bayId = j.bayId
                   WHERE j.status = 'InProgress' AND d.status <> 'InProgress'
                     AND (b.bayId IS NULL OR b.status <> 'Free'))
        BEGIN
            ROLLBACK TRANSACTION;
            THROW 50063, 'A job needs a free service bay before it can start.', 1;
        END;

        UPDATE b SET status = 'Occupied'
        FROM dbo.serviceBays b
        JOIN inserted j ON j.bayId = b.bayId JOIN deleted d ON d.jobId = j.jobId
        WHERE j.status = 'InProgress' AND d.status <> 'InProgress';

        UPDATE b SET status = 'Free'
        FROM dbo.serviceBays b
        JOIN inserted j ON j.bayId = b.bayId JOIN deleted d ON d.jobId = j.jobId
        WHERE j.status IN ('Completed','Cancelled') AND d.status = 'InProgress' AND b.status = 'Occupied';

        UPDATE s SET completedAt = SYSDATETIME()
        FROM dbo.serviceJobs s JOIN inserted j ON j.jobId = s.jobId
        WHERE j.status = 'Completed' AND s.completedAt IS NULL;
    END;
END;
GO

CREATE OR ALTER TRIGGER dbo.trg_jobEscalations_urgent ON dbo.jobEscalations
AFTER INSERT
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE j SET priority = 'Urgent'
    FROM dbo.serviceJobs j JOIN inserted i ON i.jobId = j.jobId
    WHERE j.status IN ('Open','InProgress') AND j.priority <> 'Urgent';
END;
GO

CREATE OR ALTER TRIGGER dbo.trg_jobParts_stock ON dbo.jobParts
AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM inserted i
               JOIN dbo.serviceJobs j ON j.jobId = i.jobId
               LEFT JOIN deleted d ON d.jobId = i.jobId AND d.itemId = i.itemId
               WHERE j.status NOT IN ('Open','InProgress')
                 AND i.qtyIssued > COALESCE(d.qtyIssued, 0))
    BEGIN
        ROLLBACK TRANSACTION;
        THROW 50064, 'Parts can only be issued to an open or in-progress job.', 1;
    END;

    DECLARE @d TABLE (branchId INT, itemId INT, delta INT, PRIMARY KEY (branchId, itemId));
    INSERT @d (branchId, itemId, delta)
    SELECT j.branchId, x.itemId, SUM(x.q)
    FROM (SELECT jobId, itemId, qtyIssued AS q FROM inserted
          UNION ALL
          SELECT jobId, itemId, -qtyIssued FROM deleted) x
    JOIN dbo.serviceJobs j ON j.jobId = x.jobId
    GROUP BY j.branchId, x.itemId
    HAVING SUM(x.q) <> 0;

    IF EXISTS (SELECT 1 FROM @d d WHERE d.delta > 0 AND NOT EXISTS
               (SELECT 1 FROM dbo.branchStock s WHERE s.branchId = d.branchId AND s.itemId = d.itemId))
    BEGIN
        ROLLBACK TRANSACTION;
        THROW 50046, 'Part is not stocked at this branch.', 1;
    END;
    IF EXISTS (SELECT 1 FROM @d d JOIN dbo.branchStock s ON s.branchId = d.branchId AND s.itemId = d.itemId
               WHERE s.quantityOnHand < d.delta)
    BEGIN
        ROLLBACK TRANSACTION;
        THROW 50047, 'Insufficient stock: parts inventory cannot go negative.', 1;
    END;
    UPDATE s SET quantityOnHand = s.quantityOnHand - d.delta
    FROM dbo.branchStock s JOIN @d d ON d.branchId = s.branchId AND d.itemId = s.itemId;
END;
GO

CREATE OR ALTER TRIGGER dbo.trg_tradeIns_rules ON dbo.tradeIns
AFTER INSERT
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM inserted i JOIN dbo.vehicles v ON v.vehicleId = i.vehicleId
               WHERE v.vehicleCondition <> 'TradeIn')
    BEGIN
        ROLLBACK TRANSACTION;
        THROW 50027, 'A trade-in must reference a vehicle whose condition is TradeIn.', 1;
    END;
END;
GO

DECLARE @t SYSNAME, @pk SYSNAME, @cols NVARCHAR(MAX), @sql NVARCHAR(MAX);
DECLARE c CURSOR LOCAL FAST_FORWARD FOR
    SELECT name FROM (VALUES
      ('users'),('customers'),('inquiries'),('consultants'),('consultantAssignments'),
      ('bookings'),('deliveries'),('vehicles'),('vehicleTransfers'),('stockTransfers'),
      ('serviceJobs'),('invoices'),('payments'),('refunds'),('financingDetails'),
      ('expenses'),('staffCommissions'),('procurementOrders'),('branchBudgets'),
      ('financialTransactions'),('approvalRequests'),('approvalHistory')) v(name);
OPEN c; FETCH NEXT FROM c INTO @t;
WHILE @@FETCH_STATUS = 0
BEGIN
    SELECT @pk = col.name
    FROM sys.indexes ix
    JOIN sys.index_columns ic ON ic.object_id = ix.object_id AND ic.index_id = ix.index_id
    JOIN sys.columns col ON col.object_id = ic.object_id AND col.column_id = ic.column_id
    WHERE ix.is_primary_key = 1 AND ix.object_id = OBJECT_ID(N'dbo.' + @t);

    SELECT @cols = STRING_AGG(CAST(QUOTENAME(name) AS NVARCHAR(MAX)), N',')
    FROM sys.columns
    WHERE object_id = OBJECT_ID(N'dbo.' + @t)
      AND name NOT IN (N'passwordHash', N'passwordSalt', N'cnic', N'phone', N'accountRefEncrypted');

    SET @sql = N'CREATE OR ALTER TRIGGER dbo.' + QUOTENAME(N'trg_audit_' + @t) + N' ON dbo.' + QUOTENAME(@t) + N'
AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inserted) AND NOT EXISTS (SELECT 1 FROM deleted) RETURN;
    INSERT dbo.auditLogs (userId, actionType, tableName, recordId, oldValue, newValue, ipAddress)
    SELECT dbo.fn_currentUser(),
           CASE WHEN i.' + QUOTENAME(@pk) + N' IS NULL THEN ''DELETE'' WHEN d.' + QUOTENAME(@pk) + N' IS NULL THEN ''INSERT'' ELSE ''UPDATE'' END,
           N''' + @t + N''',
           CAST(COALESCE(i.' + QUOTENAME(@pk) + N', d.' + QUOTENAME(@pk) + N') AS NVARCHAR(50)),
           (SELECT ' + @cols + N' FROM deleted  x WHERE x.' + QUOTENAME(@pk) + N' = COALESCE(i.' + QUOTENAME(@pk) + N', d.' + QUOTENAME(@pk) + N') FOR JSON PATH, WITHOUT_ARRAY_WRAPPER),
           (SELECT ' + @cols + N' FROM inserted y WHERE y.' + QUOTENAME(@pk) + N' = COALESCE(i.' + QUOTENAME(@pk) + N', d.' + QUOTENAME(@pk) + N') FOR JSON PATH, WITHOUT_ARRAY_WRAPPER),
           CAST(CONNECTIONPROPERTY(''client_net_address'') AS NVARCHAR(45))
    FROM inserted i FULL OUTER JOIN deleted d ON i.' + QUOTENAME(@pk) + N' = d.' + QUOTENAME(@pk) + N';
END;';
    EXEC sys.sp_executesql @sql;
    FETCH NEXT FROM c INTO @t;
END;
CLOSE c; DEALLOCATE c;
GO

DECLARE @n SYSNAME, @s NVARCHAR(MAX);
DECLARE c2 CURSOR LOCAL FAST_FORWARD FOR
    SELECT name FROM (VALUES ('payments'),('financialTransactions'),('auditLogs'),
                             ('approvalHistory'),('inquiryStatusHistory'),('transactionLogs')) v(name);
OPEN c2; FETCH NEXT FROM c2 INTO @n;
WHILE @@FETCH_STATUS = 0
BEGIN
    SET @s = N'CREATE OR ALTER TRIGGER dbo.' + QUOTENAME(N'trg_appendonly_' + @n) + N' ON dbo.' + QUOTENAME(@n) + N'
AFTER UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    ROLLBACK TRANSACTION;
    THROW 50070, ''This table is append-only: rows cannot be changed or deleted.'', 1;
END;';
    EXEC sys.sp_executesql @s;
    FETCH NEXT FROM c2 INTO @n;
END;
CLOSE c2; DEALLOCATE c2;
GO

SELECT name AS triggerName, OBJECT_NAME(parent_id) AS onTable
FROM sys.triggers WHERE parent_class = 1 ORDER BY onTable, name;
GO

GO
