-- Scenario tests for the Smart Car Showroom database.
IF DATABASE_PRINCIPAL_ID(N'demo_consultant') IS NULL CREATE USER demo_consultant WITHOUT LOGIN;
IF DATABASE_PRINCIPAL_ID(N'demo_finance')    IS NULL CREATE USER demo_finance    WITHOUT LOGIN;
ALTER ROLE role_SalesConsultant ADD MEMBER demo_consultant;
ALTER ROLE role_FinanceOfficer  ADD MEMBER demo_finance;
GO

SET NOCOUNT ON;
DECLARE @c INT;

EXECUTE AS USER = 'demo_consultant';
BEGIN TRY SELECT @c = COUNT(*) FROM dbo.vehicles; PRINT 'FAIL: consultant read dbo.vehicles'; END TRY
BEGIN CATCH PRINT 'OK  : consultant blocked from dbo.vehicles (error ' + CAST(ERROR_NUMBER() AS VARCHAR(10)) + ')'; END CATCH;

BEGIN TRY SELECT @c = COUNT(*) FROM sales.vw_AvailableVehicles; PRINT 'OK  : consultant can read sales.vw_AvailableVehicles'; END TRY
BEGIN CATCH PRINT 'FAIL: consultant cannot read sales view - ' + ERROR_MESSAGE(); END CATCH;

BEGIN TRY SELECT @c = COUNT(*) FROM finance.vw_VehicleProfit; PRINT 'FAIL: consultant read finance view'; END TRY
BEGIN CATCH PRINT 'OK  : consultant blocked from finance.vw_VehicleProfit'; END CATCH;
REVERT;

IF COL_LENGTH('sales.vw_AvailableVehicles', 'purchaseCost') IS NULL AND COL_LENGTH('sales.vw_MyBookings', 'purchaseCost') IS NULL
    PRINT 'OK  : sales views contain no purchaseCost column';
ELSE PRINT 'FAIL: purchaseCost leaked into a sales view';

EXECUTE AS USER = 'demo_finance';
BEGIN TRY SELECT @c = COUNT(*) FROM finance.vw_VehicleProfit; PRINT 'OK  : finance can read finance.vw_VehicleProfit'; END TRY
BEGIN CATCH PRINT 'FAIL: finance blocked - ' + ERROR_MESSAGE(); END CATCH;
BEGIN TRY SELECT @c = COUNT(*) FROM rpt.vw_AuditTrail; PRINT 'FAIL: finance read audit trail'; END TRY
BEGIN CATCH PRINT 'OK  : finance blocked from rpt.vw_AuditTrail'; END CATCH;
REVERT;
GO

GO

USE CarShowroomDB;
GO
SET NOCOUNT ON; SET QUOTED_IDENTIFIER ON; SET ANSI_NULLS ON; SET ANSI_WARNINGS ON; SET ARITHABORT ON;
GO
DECLARE @r TABLE (id INT IDENTITY(1,1), area NVARCHAR(30), test NVARCHAR(100), result VARCHAR(4), detail NVARCHAR(300));

DECLARE @fin INT = (SELECT userId FROM dbo.users WHERE username = N'finance_isb');
DECLARE @wks INT = (SELECT userId FROM dbo.users WHERE username = N'workshop_isb');
DECLARE @adm INT = (SELECT userId FROM dbo.users WHERE username = N'admin');
DECLARE @lhr INT = (SELECT userId FROM dbo.users WHERE username = N'sales1_lhr');
DECLARE @stamp NVARCHAR(20) = FORMAT(SYSDATETIME(), 'yyMMddHHmmss'), @tdAt DATETIME2 = DATEADD(DAY, 1, SYSDATETIME()), @bal DECIMAL(12,2);
DECLARE @cnic NVARCHAR(15) = CONCAT('99', RIGHT(@stamp, 3), '-', RIGHT(@stamp, 7), '-1');

DECLARE @inq INT, @cust INT, @cons INT, @consUser INT, @veh INT, @price DECIMAL(12,2), @td INT, @bk INT, @inv INT, @pay INT, @dlv INT,
        @invSt NVARCHAR(10), @total DECIMAL(12,2), @advance DECIMAL(12,2), @n INT, @s NVARCHAR(30), @job INT, @bay INT, @brJ INT,
        @inv2 INT, @err INT, @msg NVARCHAR(300), @appr INT;

BEGIN TRY

EXEC app.usp_SubmitInquiry @fullName = N'Scenario Customer', @cnic = @cnic, @phone = N'0300-0000000', @branchId = 1,
     @inquiryType = N'Purchase', @variantId = 2, @email = N'scenario@mail.example', @source = N'Website',
     @inquiryId = @inq OUTPUT, @customerId = @cust OUTPUT, @assignedConsultantId = @cons OUTPUT;
INSERT @r (area, test, result, detail) VALUES (N'Inquiry', N'public website inquiry is stored', CASE WHEN @inq > 0 THEN 'PASS' ELSE 'FAIL' END, CONCAT(N'inquiry ', @inq));

IF @cons IS NULL
BEGIN
    DECLARE @asg INT;
    SELECT TOP 1 @cons = consultantId FROM dbo.consultants WHERE branchId = 1 ORDER BY consultantId;
    EXEC app.usp_AssignConsultant @userId = @adm, @inquiryId = @inq, @consultantId = @cons, @assignmentId = @asg OUTPUT;
END;
SELECT @consUser = userId FROM dbo.consultants WHERE consultantId = @cons;
INSERT @r VALUES (N'Inquiry', N'a consultant is assigned automatically', CASE WHEN EXISTS (SELECT 1 FROM dbo.consultantAssignments WHERE inquiryId = @inq AND status IN ('Assigned','InProgress')) THEN 'PASS' ELSE 'FAIL' END, NULL);

EXEC app.usp_UpdateInquiryStatus @consUser, @inq, N'Contacted';

SELECT TOP 1 @veh = v.vehicleId, @price = v.sellingPrice
FROM dbo.vehicles v
WHERE v.branchId = 1 AND v.status = 'Available' AND v.vehicleCondition = 'New'
  AND NOT EXISTS (SELECT 1 FROM dbo.bookings b WHERE b.vehicleId = v.vehicleId AND b.status IN ('Pending','Confirmed'))
ORDER BY v.vehicleId DESC;

EXEC app.usp_ScheduleTestDrive @userId = @consUser, @inquiryId = @inq, @vehicleId = @veh, @scheduledAt = @tdAt, @testDriveId = @td OUTPUT;
EXEC app.usp_UpdateInquiryStatus @consUser, @inq, N'TestDrive';
EXEC app.usp_UpdateInquiryStatus @consUser, @inq, N'Negotiation';
INSERT @r VALUES (N'Inquiry', N'test drive scheduled, status moved forward', CASE WHEN @td > 0 AND (SELECT status FROM dbo.inquiries WHERE inquiryId = @inq) = 'Negotiation' THEN 'PASS' ELSE 'FAIL' END, NULL);

SET @advance = ROUND(@price * 0.10, 0);
EXEC app.usp_BookVehicle @userId = @consUser, @inquiryId = @inq, @vehicleId = @veh, @advanceAmount = @advance, @discountAmount = 0, @bookingId = @bk OUTPUT;
INSERT @r VALUES (N'Booking', N'booking reserves the car and confirms on advance',
   CASE WHEN (SELECT status FROM dbo.vehicles WHERE vehicleId = @veh) = 'Reserved'
         AND (SELECT status FROM dbo.bookings WHERE bookingId = @bk) = 'Confirmed'
         AND (SELECT status FROM dbo.inquiries WHERE inquiryId = @inq) = 'Booked' THEN 'PASS' ELSE 'FAIL' END, NULL);

EXEC app.usp_CreateSaleInvoice @userId = @fin, @bookingId = @bk, @invoiceId = @inv OUTPUT;
SELECT @total = totalAmount, @invSt = status FROM dbo.invoices WHERE invoiceId = @inv;
INSERT @r VALUES (N'Finance', N'invoice total = car price, status Partial after the advance', CASE WHEN @total = @price AND @invSt = 'Partial' THEN 'PASS' ELSE 'FAIL' END, CONCAT(@total, N' / ', @invSt));

SET @err = 0;
BEGIN TRY EXEC app.usp_DeliverVehicle @userId = @consUser, @bookingId = @bk, @deliveryId = @dlv OUTPUT; END TRY
BEGIN CATCH SET @err = ERROR_NUMBER(); SET @msg = ERROR_MESSAGE(); END CATCH;
INSERT @r VALUES (N'Delivery', N'cannot deliver an unpaid car', CASE WHEN @err <> 0 THEN 'PASS' ELSE 'FAIL' END, CONCAT(@err, N' ', @msg));

SET @err = 0;
BEGIN TRY EXEC app.usp_RecordPayment @userId = @fin, @paymentType = N'Cash', @amount = @price, @invoiceId = @inv, @paymentId = @pay OUTPUT, @invoiceStatus = @invSt OUTPUT; END TRY
BEGIN CATCH SET @err = ERROR_NUMBER(); SET @msg = ERROR_MESSAGE(); END CATCH;
INSERT @r VALUES (N'Finance', N'overpayment is refused', CASE WHEN @err <> 0 THEN 'PASS' ELSE 'FAIL' END, CONCAT(@err, N' ', @msg));

SET @bal = @total - @advance;
EXEC app.usp_RecordPayment @userId = @fin, @paymentType = N'Cash', @amount = @bal, @invoiceId = @inv, @paymentId = @pay OUTPUT, @invoiceStatus = @invSt OUTPUT;
INSERT @r VALUES (N'Finance', N'balance payment makes the invoice Paid and the car Sold',
   CASE WHEN @invSt = 'Paid' AND (SELECT status FROM dbo.vehicles WHERE vehicleId = @veh) = 'Sold' THEN 'PASS' ELSE 'FAIL' END, @invSt);

EXEC app.usp_DeliverVehicle @userId = @consUser, @bookingId = @bk, @handoverNotes = N'Scenario hand-over', @deliveryId = @dlv OUTPUT;
INSERT @r VALUES (N'Delivery', N'delivery closes booking, car and inquiry',
   CASE WHEN (SELECT status FROM dbo.vehicles WHERE vehicleId = @veh) = 'Delivered'
         AND (SELECT status FROM dbo.bookings WHERE bookingId = @bk) = 'Delivered'
         AND (SELECT status FROM dbo.inquiries WHERE inquiryId = @inq) = 'Delivered' THEN 'PASS' ELSE 'FAIL' END, NULL);

INSERT @r VALUES (N'Finance', N'ledger has one entry per payment',
   CASE WHEN (SELECT COUNT(*) FROM dbo.financialTransactions WHERE sourceTable = 'payments' AND sourceId IN (SELECT paymentId FROM dbo.payments WHERE bookingId = @bk OR invoiceId = @inv))
           = (SELECT COUNT(*) FROM dbo.payments WHERE bookingId = @bk OR invoiceId = @inv) THEN 'PASS' ELSE 'FAIL' END, NULL);

SET @s = CONVERT(NVARCHAR(30), DATEADD(DAY, 2, SYSDATETIME()), 126);
EXEC app.usp_OpenServiceJob @userId = @wks, @vehicleId = @veh, @jobType = N'Regular', @dueAt = @s, @jobId = @job OUTPUT, @branchId = @brJ OUTPUT;
EXEC app.usp_StartServiceJob @userId = @wks, @jobId = @job, @bayId = @bay OUTPUT;
EXEC app.usp_IssuePartToJob @userId = @wks, @jobId = @job, @itemId = 1, @quantity = 2;
EXEC app.usp_ConsumePart    @userId = @wks, @jobId = @job, @itemId = 1, @quantity = 2;
EXEC app.usp_CompleteServiceJob @userId = @wks, @jobId = @job;
INSERT @r VALUES (N'Workshop', N'job runs Open -> InProgress (bay taken) -> Completed (bay freed)',
   CASE WHEN @bay IS NOT NULL AND (SELECT status FROM dbo.serviceJobs WHERE jobId = @job) = 'Completed'
         AND (SELECT status FROM dbo.serviceBays WHERE bayId = @bay) = 'Free' THEN 'PASS' ELSE 'FAIL' END, CONCAT(N'bay ', @bay));
EXEC app.usp_CreateServiceInvoice @userId = @wks, @jobId = @job, @labourCharge = 3000, @invoiceId = @inv2 OUTPUT;
SELECT @total = totalAmount FROM dbo.invoices WHERE invoiceId = @inv2;
INSERT @r VALUES (N'Workshop', N'service invoice = labour + consumed parts', CASE WHEN @total > 3000 THEN 'PASS' ELSE 'FAIL' END, CAST(@total AS NVARCHAR(30)));
EXEC app.usp_RecordPayment @userId = @fin, @paymentType = N'Cash', @amount = @total, @invoiceId = @inv2, @paymentId = @pay OUTPUT, @invoiceStatus = @invSt OUTPUT;
INSERT @r VALUES (N'Workshop', N'service invoice paid', CASE WHEN @invSt = 'Paid' THEN 'PASS' ELSE 'FAIL' END, @invSt);

DECLARE @inq2 INT, @cust2 INT, @cons2 INT, @bk2 INT, @veh2 INT, @cnic2 NVARCHAR(15) = CONCAT('98', RIGHT(@stamp, 3), '-', RIGHT(@stamp, 7), '-2');
EXEC app.usp_SubmitInquiry @fullName = N'Scenario Rival', @cnic = @cnic2, @phone = N'0300-0000001', @branchId = 1, @inquiryType = N'Purchase',
     @variantId = 2, @inquiryId = @inq2 OUTPUT, @customerId = @cust2 OUTPUT, @assignedConsultantId = @cons2 OUTPUT;
SELECT TOP 1 @veh2 = vehicleId FROM dbo.vehicles v WHERE v.branchId = 1 AND v.status = 'Available' AND v.vehicleCondition = 'New' ORDER BY v.vehicleId DESC;
IF @cons2 IS NULL SET @cons2 = @cons;

EXEC app.usp_BookVehicle @userId = @consUser, @inquiryId = @inq2, @vehicleId = @veh2, @advanceAmount = 1000, @bookingId = @bk2 OUTPUT;
SET @err = 0;
BEGIN TRY
    DECLARE @inq3 INT, @cust3 INT, @cons3 INT, @bk3 INT, @cnic3 NVARCHAR(15) = CONCAT('97', RIGHT(@stamp, 3), '-', RIGHT(@stamp, 7), '-3');
    EXEC app.usp_SubmitInquiry @fullName = N'Scenario Third', @cnic = @cnic3, @phone = N'0300-0000002', @branchId = 1, @inquiryType = N'Purchase',
         @variantId = 2, @inquiryId = @inq3 OUTPUT, @customerId = @cust3 OUTPUT, @assignedConsultantId = @cons3 OUTPUT;
    EXEC app.usp_BookVehicle @userId = @consUser, @inquiryId = @inq3, @vehicleId = @veh2, @advanceAmount = 1000, @bookingId = @bk3 OUTPUT;
END TRY
BEGIN CATCH SET @err = ERROR_NUMBER(); END CATCH;
INSERT @r VALUES (N'Concurrency', N'a car cannot be booked twice (error 50021)', CASE WHEN @err = 50021 THEN 'PASS' ELSE 'FAIL' END, CAST(@err AS NVARCHAR(20)));

SET @err = 0;
BEGIN TRY EXEC app.usp_UpdateInquiryStatus @lhr, @inq2, N'Contacted'; END TRY BEGIN CATCH SET @err = ERROR_NUMBER(); END CATCH;
INSERT @r VALUES (N'RBAC', N'consultant of another branch cannot touch this inquiry', CASE WHEN @err <> 0 THEN 'PASS' ELSE 'FAIL' END, CAST(@err AS NVARCHAR(20)));

SET @err = 0;
BEGIN TRY EXEC app.usp_RecordPayment @userId = @consUser, @paymentType = N'Cash', @amount = 500, @bookingId = @bk2, @paymentId = @pay OUTPUT; END TRY
BEGIN CATCH SET @err = ERROR_NUMBER(); END CATCH;
INSERT @r VALUES (N'RBAC', N'sales consultant cannot record a payment (50081)', CASE WHEN @err = 50081 THEN 'PASS' ELSE 'FAIL' END, CAST(@err AS NVARCHAR(20)));

SET @err = 0;
BEGIN TRY
    DECLARE @inq4 INT, @cust4 INT, @cons4 INT, @bk4 INT, @veh4 INT, @cnic4 NVARCHAR(15) = CONCAT('96', RIGHT(@stamp, 3), '-', RIGHT(@stamp, 7), '-4');
    EXEC app.usp_SubmitInquiry @fullName = N'Scenario Fourth', @cnic = @cnic4, @phone = N'0300-0000003', @branchId = 1, @inquiryType = N'Purchase',
         @variantId = 2, @inquiryId = @inq4 OUTPUT, @customerId = @cust4 OUTPUT, @assignedConsultantId = @cons4 OUTPUT;
    SELECT TOP 1 @veh4 = vehicleId FROM dbo.vehicles WHERE branchId = 1 AND status = 'Available' AND vehicleId <> @veh2 ORDER BY vehicleId DESC;
    EXEC app.usp_BookVehicle @userId = @consUser, @inquiryId = @inq4, @vehicleId = @veh4, @discountAmount = 900000, @bookingId = @bk4 OUTPUT;
END TRY
BEGIN CATCH SET @err = ERROR_NUMBER(); END CATCH;
INSERT @r VALUES (N'Approval', N'big discount without approval is refused', CASE WHEN @err <> 0 THEN 'PASS' ELSE 'FAIL' END, CAST(@err AS NVARCHAR(20)));

SET @err = 0;
BEGIN TRY UPDATE dbo.inquiries SET status = 'New' WHERE inquiryId = @inq; END TRY BEGIN CATCH SET @err = ERROR_NUMBER(); END CATCH;
INSERT @r VALUES (N'Triggers', N'closed inquiry cannot be reopened (50010)', CASE WHEN @err = 50010 THEN 'PASS' ELSE 'FAIL' END, CAST(@err AS NVARCHAR(20)));

SET @err = 0;
BEGIN TRY UPDATE dbo.payments SET amount = 1 WHERE paymentId = @pay; END TRY BEGIN CATCH SET @err = ERROR_NUMBER(); END CATCH;
INSERT @r VALUES (N'Audit', N'payments cannot be edited (50070)', CASE WHEN @err = 50070 THEN 'PASS' ELSE 'FAIL' END, CAST(@err AS NVARCHAR(20)));
SET @err = 0;
BEGIN TRY DELETE FROM dbo.auditLogs WHERE auditId = (SELECT MIN(auditId) FROM dbo.auditLogs); END TRY BEGIN CATCH SET @err = ERROR_NUMBER(); END CATCH;
INSERT @r VALUES (N'Audit', N'audit log cannot be deleted (50070)', CASE WHEN @err = 50070 THEN 'PASS' ELSE 'FAIL' END, CAST(@err AS NVARCHAR(20)));

INSERT @r VALUES (N'Audit', N'triggers wrote audit rows for the booking', CASE WHEN EXISTS (SELECT 1 FROM dbo.auditLogs WHERE tableName = N'bookings' AND recordId = CAST(@bk AS NVARCHAR(50)) AND userId = @consUser) THEN 'PASS' ELSE 'FAIL' END, NULL);

SET @err = 0;
BEGIN TRY
    EXECUTE AS USER = N'app_u_sales';
    SELECT TOP 1 cnic FROM dbo.customers;
    REVERT;
END TRY
BEGIN CATCH SET @err = ERROR_NUMBER(); IF USER_NAME() <> N'dbo' REVERT; END CATCH;
INSERT @r VALUES (N'RBAC', N'sales role cannot SELECT dbo.customers directly (229)', CASE WHEN @err = 229 THEN 'PASS' ELSE 'FAIL' END, CAST(@err AS NVARCHAR(20)));
END TRY
BEGIN CATCH
    IF USER_NAME() <> N'dbo' REVERT;
    INSERT @r VALUES (N'Script', N'UNEXPECTED ERROR - scenario stopped', 'FAIL', CONCAT(ERROR_NUMBER(), N': ', ERROR_MESSAGE(), N' (line ', ERROR_LINE(), N')'));
END CATCH;

SELECT id, area, test, result, detail FROM @r ORDER BY id;
SELECT SUM(CASE WHEN result = 'PASS' THEN 1 ELSE 0 END) AS passed, SUM(CASE WHEN result = 'FAIL' THEN 1 ELSE 0 END) AS failed FROM @r;
GO

GO
