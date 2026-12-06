-- Stored procedures and transaction sequences.
GO

USE CarShowroomDB;
GO
SET QUOTED_IDENTIFIER ON; SET ANSI_NULLS ON;
GO
IF SCHEMA_ID(N'app') IS NULL EXEC (N'CREATE SCHEMA app AUTHORIZATION dbo');
GO

CREATE OR ALTER FUNCTION dbo.fn_hasPermission(@userId INT, @resource NVARCHAR(100), @action NVARCHAR(10)) RETURNS BIT
AS BEGIN
    RETURN CASE WHEN EXISTS (
        SELECT 1 FROM dbo.users u
        JOIN dbo.rolePermissions rp ON rp.roleId = u.roleId
        JOIN dbo.permissions p ON p.permissionId = rp.permissionId
        WHERE u.userId = @userId AND u.isActive = 1 AND p.resourceName = @resource AND p.actionType = @action)
      THEN 1 ELSE 0 END;
END;
GO

CREATE OR ALTER FUNCTION dbo.fn_branchAllowed(@userId INT, @branchId INT) RETURNS BIT
AS BEGIN
    RETURN CASE WHEN EXISTS (
        SELECT 1 FROM dbo.users u JOIN dbo.roles r ON r.roleId = u.roleId
        WHERE u.userId = @userId AND (r.roleName = N'Administrator' OR u.branchId = @branchId))
      THEN 1 ELSE 0 END;
END;
GO

CREATE OR ALTER FUNCTION dbo.fn_hashPassword(@salt VARBINARY(32), @password NVARCHAR(200)) RETURNS VARBINARY(64)
AS BEGIN
    DECLARE @h VARBINARY(64) = HASHBYTES('SHA2_512', @salt + CAST(@password AS VARBINARY(400))), @i INT = 1;
    WHILE @i < 5000 BEGIN SET @h = HASHBYTES('SHA2_512', @h + @salt); SET @i += 1; END;
    RETURN @h;
END;
GO

CREATE OR ALTER PROCEDURE app.usp_i_Begin @userId INT, @resource NVARCHAR(100), @action NVARCHAR(10)
AS
BEGIN
    SET NOCOUNT ON;
    IF @userId IS NULL OR NOT EXISTS (SELECT 1 FROM dbo.users WHERE userId = @userId AND isActive = 1)
        THROW 50080, 'Unknown or inactive user.', 1;
    IF dbo.fn_hasPermission(@userId, @resource, @action) = 0
        THROW 50081, 'Permission denied for this role.', 1;
    DECLARE @b INT = (SELECT branchId FROM dbo.users WHERE userId = @userId);
    EXEC sys.sp_set_session_context @key = N'userId',   @value = @userId;
    EXEC sys.sp_set_session_context @key = N'branchId', @value = @b;
END;
GO

CREATE OR ALTER PROCEDURE app.usp_i_Log @userId INT, @op NVARCHAR(100), @status NVARCHAR(10), @err NVARCHAR(500)
AS
BEGIN
    SET NOCOUNT ON;
    BEGIN TRY
        INSERT dbo.transactionLogs (userId, operationName, status, errorMessage)
        VALUES (@userId, @op, @status, @err);
    END TRY
    BEGIN CATCH    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE app.usp_i_AssignBest @inquiryId INT, @consultantId INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET @consultantId = NULL;
    DECLARE @branch INT, @type NVARCHAR(20), @pref NVARCHAR(15);
    SELECT @branch = branchId, @type = inquiryType FROM dbo.inquiries WHERE inquiryId = @inquiryId;
    IF @branch IS NULL OR EXISTS (SELECT 1 FROM dbo.consultantAssignments
                                  WHERE inquiryId = @inquiryId AND status IN ('Assigned','InProgress')) RETURN;
    SET @pref = CASE @type WHEN 'TradeIn' THEN 'UsedCars' ELSE 'NewCars' END;

    SELECT TOP (1) @consultantId = c.consultantId
    FROM dbo.consultants c WITH (UPDLOCK, READPAST, ROWLOCK)
    WHERE c.branchId = @branch AND c.availabilityStatus IN ('Available','Completed')
    ORDER BY CASE WHEN c.specialization = @pref THEN 0 ELSE 1 END,
             (SELECT COUNT(*) FROM dbo.consultantAssignments a
               WHERE a.consultantId = c.consultantId AND a.status IN ('Assigned','InProgress')),
             c.consultantId;

    IF @consultantId IS NOT NULL
        INSERT dbo.consultantAssignments (inquiryId, consultantId, status) VALUES (@inquiryId, @consultantId, 'Assigned');
END;
GO

CREATE OR ALTER PROCEDURE app.usp_SubmitInquiry
    @fullName NVARCHAR(100), @cnic NVARCHAR(15), @phone NVARCHAR(20),
    @branchId INT, @inquiryType NVARCHAR(20),
    @variantId INT = NULL, @email NVARCHAR(100) = NULL, @address NVARCHAR(200) = NULL,
    @source NVARCHAR(12) = N'Website', @userId INT = NULL,
    @inquiryId INT OUTPUT, @customerId INT OUTPUT, @assignedConsultantId INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON; SET ARITHABORT ON;
    BEGIN TRY
        IF @userId IS NOT NULL
        BEGIN
            EXEC app.usp_i_Begin @userId, N'inquiries', N'Create';
        END
        ELSE
        BEGIN
            EXEC sys.sp_set_session_context @key = N'userId', @value = NULL;
        END;

        IF @cnic NOT LIKE '[0-9][0-9][0-9][0-9][0-9]-[0-9][0-9][0-9][0-9][0-9][0-9][0-9]-[0-9]'
            THROW 50090, 'CNIC must look like 12345-1234567-1.', 1;
        IF LEN(@phone) < 10 THROW 50091, 'Phone number is too short.', 1;
        IF NOT EXISTS (SELECT 1 FROM dbo.branches WHERE branchId = @branchId) THROW 50092, 'Unknown branch.', 1;
        IF @variantId IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.variants WHERE variantId = @variantId)
            THROW 50093, 'Unknown car variant.', 1;

        DECLARE @prio NVARCHAR(10) = CASE
              WHEN @inquiryType = 'Purchase' AND @source IN ('WalkIn','CallCentre') THEN 'Hot'
              WHEN @inquiryType = 'Purchase' THEN 'High' ELSE 'Normal' END;

        BEGIN TRAN;
            SELECT @customerId = customerId FROM dbo.customers WITH (UPDLOCK, HOLDLOCK) WHERE cnic = @cnic;
            IF @customerId IS NULL
            BEGIN
                INSERT dbo.customers (fullName, cnic, phone, email, address) VALUES (@fullName, @cnic, @phone, @email, @address);
                SET @customerId = SCOPE_IDENTITY();
            END
            ELSE UPDATE dbo.customers
                 SET phone = @phone, email = COALESCE(@email, email), address = COALESCE(@address, address)
                 WHERE customerId = @customerId;

            INSERT dbo.inquiries (customerId, branchId, variantId, inquiryType, source, priority)
            VALUES (@customerId, @branchId, @variantId, @inquiryType, @source, @prio);
            SET @inquiryId = SCOPE_IDENTITY();

            EXEC app.usp_i_AssignBest @inquiryId, @assignedConsultantId OUTPUT;
        COMMIT;
        IF @userId IS NOT NULL EXEC app.usp_i_Log @userId, N'SubmitInquiry', 'Committed', NULL;
    END TRY
    BEGIN CATCH
        DECLARE @st1 NVARCHAR(10) = CASE WHEN @@TRANCOUNT > 0 THEN 'RolledBack' ELSE 'Failed' END, @m1 NVARCHAR(500) = LEFT(ERROR_MESSAGE(), 500);
        IF @@TRANCOUNT > 0 ROLLBACK;
        IF @userId IS NOT NULL EXEC app.usp_i_Log @userId, N'SubmitInquiry', @st1, @m1;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE app.usp_AutoAssignLeads @userId INT, @branchId INT = NULL, @assigned INT = 0 OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON; SET ARITHABORT ON;
    SET @assigned = 0;
    DECLARE @id INT, @cid INT;
    BEGIN TRY
        EXEC app.usp_i_Begin @userId, N'consultantAssignments', N'Create';
        DECLARE c CURSOR LOCAL FAST_FORWARD FOR
            SELECT q.inquiryId FROM dbo.inquiries q
            WHERE q.status NOT IN ('Delivered','Lost') AND (@branchId IS NULL OR q.branchId = @branchId)
              AND NOT EXISTS (SELECT 1 FROM dbo.consultantAssignments a
                              WHERE a.inquiryId = q.inquiryId AND a.status IN ('Assigned','InProgress'))
            ORDER BY CASE q.priority WHEN 'Hot' THEN 1 WHEN 'High' THEN 2 WHEN 'Normal' THEN 3 ELSE 4 END, q.inquiryTime;
        OPEN c; FETCH NEXT FROM c INTO @id;
        WHILE @@FETCH_STATUS = 0
        BEGIN
            BEGIN TRAN;
                SET @cid = NULL;
                EXEC app.usp_i_AssignBest @id, @cid OUTPUT;
            COMMIT;
            IF @cid IS NOT NULL SET @assigned += 1;
            FETCH NEXT FROM c INTO @id;
        END;
        CLOSE c; DEALLOCATE c;
        EXEC app.usp_i_Log @userId, N'AutoAssignLeads', 'Committed', NULL;
    END TRY
    BEGIN CATCH
        DECLARE @m2 NVARCHAR(500) = LEFT(ERROR_MESSAGE(), 500);
        IF @@TRANCOUNT > 0 ROLLBACK;
        EXEC app.usp_i_Log @userId, N'AutoAssignLeads', 'RolledBack', @m2;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE app.usp_AssignConsultant @userId INT, @inquiryId INT, @consultantId INT, @assignmentId INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON; SET ARITHABORT ON;
    BEGIN TRY
        EXEC app.usp_i_Begin @userId, N'consultantAssignments', N'Create';
        BEGIN TRAN;

            IF NOT EXISTS (SELECT 1 FROM dbo.consultants WITH (UPDLOCK, HOLDLOCK) WHERE consultantId = @consultantId)
                THROW 50085, 'Consultant not found.', 1;
            INSERT dbo.consultantAssignments (inquiryId, consultantId, status) VALUES (@inquiryId, @consultantId, 'Assigned');
            SET @assignmentId = SCOPE_IDENTITY();
        COMMIT;
        EXEC app.usp_i_Log @userId, N'AssignConsultant', 'Committed', NULL;
    END TRY
    BEGIN CATCH
        DECLARE @st3 NVARCHAR(10) = CASE WHEN @@TRANCOUNT > 0 THEN 'RolledBack' ELSE 'Failed' END, @m3 NVARCHAR(500) = LEFT(ERROR_MESSAGE(), 500);
        IF @@TRANCOUNT > 0 ROLLBACK;
        EXEC app.usp_i_Log @userId, N'AssignConsultant', @st3, @m3;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE app.usp_SetAssignmentStatus @userId INT, @assignmentId INT, @newStatus NVARCHAR(12)
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON; SET ARITHABORT ON;
    BEGIN TRY
        EXEC app.usp_i_Begin @userId, N'consultantAssignments', N'Update';
        IF @newStatus NOT IN ('InProgress','Completed','Reassigned') THROW 50094, 'Status must be InProgress, Completed or Reassigned.', 1;
        BEGIN TRAN;
            DECLARE @owner INT, @cur NVARCHAR(12);
            SELECT @owner = con.userId, @cur = a.status
            FROM dbo.consultantAssignments a WITH (UPDLOCK)
            JOIN dbo.consultants con ON con.consultantId = a.consultantId
            WHERE a.assignmentId = @assignmentId;
            IF @cur IS NULL THROW 50085, 'Assignment not found.', 1;
            IF @owner <> @userId AND dbo.fn_branchAllowed(@userId, -1) = 0
                THROW 50082, 'This assignment belongs to another consultant.', 1;
            IF @cur IN ('Completed','Reassigned') THROW 50095, 'Assignment is already closed.', 1;
            UPDATE dbo.consultantAssignments SET status = @newStatus WHERE assignmentId = @assignmentId;
        COMMIT;
        EXEC app.usp_i_Log @userId, N'SetAssignmentStatus', 'Committed', NULL;
    END TRY
    BEGIN CATCH
        DECLARE @st4 NVARCHAR(10) = CASE WHEN @@TRANCOUNT > 0 THEN 'RolledBack' ELSE 'Failed' END, @m4 NVARCHAR(500) = LEFT(ERROR_MESSAGE(), 500);
        IF @@TRANCOUNT > 0 ROLLBACK;
        EXEC app.usp_i_Log @userId, N'SetAssignmentStatus', @st4, @m4;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE app.usp_UpdateInquiryStatus @userId INT, @inquiryId INT, @newStatus NVARCHAR(15)
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON; SET ARITHABORT ON;
    BEGIN TRY
        EXEC app.usp_i_Begin @userId, N'inquiries', N'Update';
        BEGIN TRAN;
            DECLARE @b INT = (SELECT branchId FROM dbo.inquiries WITH (UPDLOCK) WHERE inquiryId = @inquiryId);
            IF @b IS NULL THROW 50085, 'Inquiry not found.', 1;
            IF dbo.fn_branchAllowed(@userId, @b) = 0 THROW 50082, 'This inquiry belongs to another branch.', 1;
            UPDATE dbo.inquiries SET status = @newStatus WHERE inquiryId = @inquiryId;
        COMMIT;
        EXEC app.usp_i_Log @userId, N'UpdateInquiryStatus', 'Committed', NULL;
    END TRY
    BEGIN CATCH
        DECLARE @st5 NVARCHAR(10) = CASE WHEN @@TRANCOUNT > 0 THEN 'RolledBack' ELSE 'Failed' END, @m5 NVARCHAR(500) = LEFT(ERROR_MESSAGE(), 500);
        IF @@TRANCOUNT > 0 ROLLBACK;
        EXEC app.usp_i_Log @userId, N'UpdateInquiryStatus', @st5, @m5;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE app.usp_ScheduleTestDrive @userId INT, @inquiryId INT, @vehicleId INT, @scheduledAt DATETIME2, @testDriveId INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON; SET ARITHABORT ON;
    BEGIN TRY
        EXEC app.usp_i_Begin @userId, N'testDrives', N'Create';
        IF @scheduledAt <= SYSDATETIME() THROW 50096, 'Test drive must be in the future.', 1;
        BEGIN TRAN;
            DECLARE @b INT = (SELECT branchId FROM dbo.inquiries WHERE inquiryId = @inquiryId);
            IF @b IS NULL THROW 50085, 'Inquiry not found.', 1;
            IF dbo.fn_branchAllowed(@userId, @b) = 0 THROW 50082, 'This inquiry belongs to another branch.', 1;

            IF NOT EXISTS (SELECT 1 FROM dbo.vehicles WITH (UPDLOCK, HOLDLOCK) WHERE vehicleId = @vehicleId)
                THROW 50085, 'Vehicle not found.', 1;
            INSERT dbo.testDrives (inquiryId, vehicleId, scheduledAt) VALUES (@inquiryId, @vehicleId, @scheduledAt);
            SET @testDriveId = SCOPE_IDENTITY();
        COMMIT;
        EXEC app.usp_i_Log @userId, N'ScheduleTestDrive', 'Committed', NULL;
    END TRY
    BEGIN CATCH
        DECLARE @st6 NVARCHAR(10) = CASE WHEN @@TRANCOUNT > 0 THEN 'RolledBack' ELSE 'Failed' END, @m6 NVARCHAR(500) = LEFT(ERROR_MESSAGE(), 500);
        IF @@TRANCOUNT > 0 ROLLBACK;
        EXEC app.usp_i_Log @userId, N'ScheduleTestDrive', @st6, @m6;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE app.usp_BookVehicle
    @userId INT, @inquiryId INT, @vehicleId INT,
    @advanceAmount DECIMAL(12,2) = 0, @discountAmount DECIMAL(12,2) = 0, @approvalId INT = NULL,
    @consultantId INT = NULL,
    @bookingId INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON; SET ARITHABORT ON;
    DECLARE @attempt INT = 0, @done BIT = 0, @vStatus NVARCHAR(10), @custId INT, @iBranch INT, @iStatus NVARCHAR(15),
            @st7 NVARCHAR(10), @m7 NVARCHAR(500), @n7 INT;
    BEGIN TRY
        EXEC app.usp_i_Begin @userId, N'bookings', N'Create';
        IF @advanceAmount < 0 OR @discountAmount < 0 THROW 50097, 'Amounts cannot be negative.', 1;
    END TRY
    BEGIN CATCH
        SET @m7 = LEFT(ERROR_MESSAGE(), 500);
        EXEC app.usp_i_Log @userId, N'BookVehicle', 'Failed', @m7;
        THROW;
    END CATCH;

    WHILE @done = 0
    BEGIN
        SET @attempt += 1;
        BEGIN TRY
            BEGIN TRAN;

                SELECT @vStatus = status FROM dbo.vehicles WITH (UPDLOCK, HOLDLOCK) WHERE vehicleId = @vehicleId;
                IF @vStatus IS NULL THROW 50085, 'Vehicle not found.', 1;
                IF @vStatus <> 'Available' THROW 50021, 'Vehicle is no longer available (reserved, sold or in transit).', 1;

                SELECT @custId = customerId, @iBranch = branchId, @iStatus = status
                FROM dbo.inquiries WITH (UPDLOCK) WHERE inquiryId = @inquiryId;
                IF @custId IS NULL THROW 50085, 'Inquiry not found.', 1;
                IF @iStatus IN ('Delivered','Lost') THROW 50098, 'This inquiry is closed.', 1;
                IF dbo.fn_branchAllowed(@userId, @iBranch) = 0 THROW 50082, 'This inquiry belongs to another branch.', 1;

                IF @consultantId IS NULL SELECT @consultantId = consultantId FROM dbo.consultants WHERE userId = @userId;
                IF @consultantId IS NULL THROW 50099, 'Specify the consultant (caller is not a consultant).', 1;

                INSERT dbo.bookings (inquiryId, customerId, vehicleId, consultantId, approvalId, discountAmount)
                VALUES (@inquiryId, @custId, @vehicleId, @consultantId, @approvalId, @discountAmount);
                SET @bookingId = SCOPE_IDENTITY();

                IF @advanceAmount > 0
                    INSERT dbo.payments (bookingId, receivedBy, paymentType, amount)
                    VALUES (@bookingId, @userId, 'Advance', @advanceAmount);
            COMMIT;
            SET @done = 1;
            EXEC app.usp_i_Log @userId, N'BookVehicle', 'Committed', NULL;
        END TRY
        BEGIN CATCH
            SET @n7 = ERROR_NUMBER(); SET @m7 = LEFT(ERROR_MESSAGE(), 500);
            SET @st7 = CASE WHEN @@TRANCOUNT > 0 THEN 'RolledBack' ELSE 'Failed' END;
            IF @@TRANCOUNT > 0 ROLLBACK;
            IF @n7 = 1205 AND @attempt < 3 BEGIN WAITFOR DELAY '00:00:00.100'; CONTINUE; END;
            IF @n7 IN (2601, 2627) AND @m7 LIKE '%UX_booking_active_vehicle%'
            BEGIN
                EXEC app.usp_i_Log @userId, N'BookVehicle', @st7, N'Race lost: another customer booked this chassis first.';
                THROW 50021, 'Another customer just booked this vehicle.', 1;
            END;
            EXEC app.usp_i_Log @userId, N'BookVehicle', @st7, @m7;
            THROW;
        END CATCH;
    END;
END;
GO

CREATE OR ALTER PROCEDURE app.usp_CancelBooking @userId INT, @bookingId INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON; SET ARITHABORT ON;
    BEGIN TRY
        EXEC app.usp_i_Begin @userId, N'bookings', N'Update';
        BEGIN TRAN;
            DECLARE @vb INT = (SELECT v.branchId FROM dbo.bookings b WITH (UPDLOCK) JOIN dbo.vehicles v ON v.vehicleId = b.vehicleId WHERE b.bookingId = @bookingId);
            IF @vb IS NULL THROW 50085, 'Booking not found.', 1;
            IF dbo.fn_branchAllowed(@userId, @vb) = 0 THROW 50082, 'This booking belongs to another branch.', 1;
            UPDATE dbo.bookings SET status = 'Cancelled' WHERE bookingId = @bookingId AND status IN ('Pending','Confirmed');
            IF @@ROWCOUNT = 0 THROW 50098, 'Only Pending or Confirmed bookings can be cancelled.', 1;
        COMMIT;
        EXEC app.usp_i_Log @userId, N'CancelBooking', 'Committed', NULL;
    END TRY
    BEGIN CATCH
        DECLARE @st8 NVARCHAR(10) = CASE WHEN @@TRANCOUNT > 0 THEN 'RolledBack' ELSE 'Failed' END, @m8 NVARCHAR(500) = LEFT(ERROR_MESSAGE(), 500);
        IF @@TRANCOUNT > 0 ROLLBACK;
        EXEC app.usp_i_Log @userId, N'CancelBooking', @st8, @m8;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE app.usp_DeliverVehicle @userId INT, @bookingId INT, @handoverNotes NVARCHAR(300) = NULL, @deliveryId INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON; SET ARITHABORT ON;
    BEGIN TRY
        EXEC app.usp_i_Begin @userId, N'deliveries', N'Create';
        BEGIN TRAN;
            DECLARE @veh INT, @vb INT;
            SELECT @veh = b.vehicleId, @vb = v.branchId
            FROM dbo.bookings b WITH (UPDLOCK) JOIN dbo.vehicles v ON v.vehicleId = b.vehicleId
            WHERE b.bookingId = @bookingId;
            IF @veh IS NULL THROW 50085, 'Booking not found.', 1;
            IF dbo.fn_branchAllowed(@userId, @vb) = 0 THROW 50082, 'This booking belongs to another branch.', 1;

            SELECT @deliveryId = deliveryId FROM dbo.deliveries WHERE bookingId = @bookingId;
            IF @deliveryId IS NULL
            BEGIN
                INSERT dbo.deliveries (bookingId, vehicleId, handedOverBy, scheduledDate, status)
                VALUES (@bookingId, @veh, @userId, CAST(SYSDATETIME() AS DATE), 'Scheduled');
                SET @deliveryId = SCOPE_IDENTITY();
            END;
            UPDATE dbo.deliveries SET status = 'Delivered', handoverNotes = @handoverNotes, handedOverBy = @userId
            WHERE deliveryId = @deliveryId;
        COMMIT;
        EXEC app.usp_i_Log @userId, N'DeliverVehicle', 'Committed', NULL;
    END TRY
    BEGIN CATCH
        DECLARE @st9 NVARCHAR(10) = CASE WHEN @@TRANCOUNT > 0 THEN 'RolledBack' ELSE 'Failed' END, @m9 NVARCHAR(500) = LEFT(ERROR_MESSAGE(), 500);
        IF @@TRANCOUNT > 0 ROLLBACK;
        EXEC app.usp_i_Log @userId, N'DeliverVehicle', @st9, @m9;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE app.usp_i_CreateSaleInvoice @bookingId INT, @userId INT, @invoiceId INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET @invoiceId = NULL;
    SELECT @invoiceId = invoiceId FROM dbo.invoices WITH (UPDLOCK, HOLDLOCK)
    WHERE bookingId = @bookingId AND invoiceType = 'Sale' AND status <> 'Cancelled';
    IF @invoiceId IS NOT NULL RETURN;

    DECLARE @cust INT, @bst NVARCHAR(10), @veh INT, @vin NVARCHAR(17), @net DECIMAL(12,2);
    SELECT @cust = b.customerId, @bst = b.status, @veh = b.vehicleId, @vin = v.vin, @net = v.sellingPrice - b.discountAmount
    FROM dbo.bookings b JOIN dbo.vehicles v ON v.vehicleId = b.vehicleId WHERE b.bookingId = @bookingId;
    IF @cust IS NULL THROW 50085, 'Booking not found.', 1;
    IF @bst IN ('Cancelled') THROW 50098, 'Cannot invoice a cancelled booking.', 1;

    INSERT dbo.invoices (customerId, bookingId, createdBy, invoiceType, totalAmount) VALUES (@cust, @bookingId, @userId, 'Sale', 0);
    SET @invoiceId = SCOPE_IDENTITY();
    INSERT dbo.invoiceItems (invoiceId, vehicleId, description, quantity, unitPrice)
    VALUES (@invoiceId, @veh, N'Vehicle ' + @vin + N' (net of discount)', 1, @net);
END;
GO

CREATE OR ALTER PROCEDURE app.usp_CreateSaleInvoice @userId INT, @bookingId INT, @invoiceId INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON; SET ARITHABORT ON;
    BEGIN TRY
        EXEC app.usp_i_Begin @userId, N'invoices', N'Create';
        BEGIN TRAN;
            EXEC app.usp_i_CreateSaleInvoice @bookingId, @userId, @invoiceId OUTPUT;
        COMMIT;
        EXEC app.usp_i_Log @userId, N'CreateSaleInvoice', 'Committed', NULL;
    END TRY
    BEGIN CATCH
        DECLARE @st10 NVARCHAR(10) = CASE WHEN @@TRANCOUNT > 0 THEN 'RolledBack' ELSE 'Failed' END, @m10 NVARCHAR(500) = LEFT(ERROR_MESSAGE(), 500);
        IF @@TRANCOUNT > 0 ROLLBACK;
        EXEC app.usp_i_Log @userId, N'CreateSaleInvoice', @st10, @m10;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE app.usp_AddInvoiceItem @userId INT, @invoiceId INT, @itemId INT, @quantity INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON; SET ARITHABORT ON;
    BEGIN TRY
        EXEC app.usp_i_Begin @userId, N'invoices', N'Update';
        IF @quantity <= 0 THROW 50097, 'Quantity must be positive.', 1;
        BEGIN TRAN;
            IF NOT EXISTS (SELECT 1 FROM dbo.invoices WITH (UPDLOCK) WHERE invoiceId = @invoiceId AND status <> 'Cancelled')
                THROW 50085, 'Open invoice not found.', 1;
            INSERT dbo.invoiceItems (invoiceId, itemId, description, quantity, unitPrice)
            SELECT @invoiceId, itemId, itemName, @quantity, unitPrice FROM dbo.stockItems WHERE itemId = @itemId;
            IF @@ROWCOUNT = 0 THROW 50085, 'Item not found.', 1;
        COMMIT;
        EXEC app.usp_i_Log @userId, N'AddInvoiceItem', 'Committed', NULL;
    END TRY
    BEGIN CATCH
        DECLARE @st11 NVARCHAR(10) = CASE WHEN @@TRANCOUNT > 0 THEN 'RolledBack' ELSE 'Failed' END, @m11 NVARCHAR(500) = LEFT(ERROR_MESSAGE(), 500);
        IF @@TRANCOUNT > 0 ROLLBACK;
        EXEC app.usp_i_Log @userId, N'AddInvoiceItem', @st11, @m11;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE app.usp_RecordPayment
    @userId INT, @paymentType NVARCHAR(12), @amount DECIMAL(12,2),
    @invoiceId INT = NULL, @bookingId INT = NULL,
    @paymentId INT OUTPUT, @invoiceStatus NVARCHAR(10) = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON; SET ARITHABORT ON;
    BEGIN TRY
        EXEC app.usp_i_Begin @userId, N'payments', N'Create';
        IF @amount <= 0 THROW 50097, 'Amount must be positive.', 1;
        BEGIN TRAN;
            IF @paymentType = 'Advance'
            BEGIN
                IF @bookingId IS NULL THROW 50083, 'An advance needs a bookingId.', 1;
                IF NOT EXISTS (SELECT 1 FROM dbo.bookings WITH (UPDLOCK) WHERE bookingId = @bookingId AND status IN ('Pending','Confirmed'))
                    THROW 50098, 'Booking is not open.', 1;
                INSERT dbo.payments (bookingId, receivedBy, paymentType, amount) VALUES (@bookingId, @userId, 'Advance', @amount);
            END
            ELSE
            BEGIN
                IF @invoiceId IS NULL AND @bookingId IS NOT NULL
                    EXEC app.usp_i_CreateSaleInvoice @bookingId, @userId, @invoiceId OUTPUT;
                IF @invoiceId IS NULL THROW 50083, 'Provide an invoiceId or a bookingId.', 1;
                IF NOT EXISTS (SELECT 1 FROM dbo.invoices WITH (UPDLOCK, HOLDLOCK) WHERE invoiceId = @invoiceId AND status <> 'Cancelled')
                    THROW 50085, 'Open invoice not found.', 1;
                INSERT dbo.payments (invoiceId, receivedBy, paymentType, amount) VALUES (@invoiceId, @userId, @paymentType, @amount);

            END;
            SET @paymentId = SCOPE_IDENTITY();
            SELECT @invoiceStatus = status FROM dbo.invoices WHERE invoiceId = @invoiceId;
        COMMIT;
        EXEC app.usp_i_Log @userId, N'RecordPayment', 'Committed', NULL;
    END TRY
    BEGIN CATCH
        DECLARE @st12 NVARCHAR(10) = CASE WHEN @@TRANCOUNT > 0 THEN 'RolledBack' ELSE 'Failed' END, @m12 NVARCHAR(500) = LEFT(ERROR_MESSAGE(), 500);
        IF @@TRANCOUNT > 0 ROLLBACK;
        EXEC app.usp_i_Log @userId, N'RecordPayment', @st12, @m12;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE app.usp_RequestApproval
    @userId INT, @requestType NVARCHAR(12), @amount DECIMAL(12,2) = NULL, @remarks NVARCHAR(300) = NULL,
    @requiredRoleId INT = NULL, @approvalId INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON; SET ARITHABORT ON;
    BEGIN TRY
        EXEC app.usp_i_Begin @userId, N'approvalRequests', N'Create';
        BEGIN TRAN;
            IF @requiredRoleId IS NULL
                SELECT @requiredRoleId = roleId FROM dbo.roles
                WHERE roleName = CASE @requestType WHEN 'Discount' THEN N'Administrator'
                                                   WHEN 'Transfer' THEN N'Inventory Manager'
                                                   ELSE N'Finance Officer' END;
            INSERT dbo.approvalRequests (requestedBy, requiredRoleId, requestType, amount, remarks)
            VALUES (@userId, @requiredRoleId, @requestType, @amount, @remarks);
            SET @approvalId = SCOPE_IDENTITY();
        COMMIT;
        EXEC app.usp_i_Log @userId, N'RequestApproval', 'Committed', NULL;
    END TRY
    BEGIN CATCH
        DECLARE @st13 NVARCHAR(10) = CASE WHEN @@TRANCOUNT > 0 THEN 'RolledBack' ELSE 'Failed' END, @m13 NVARCHAR(500) = LEFT(ERROR_MESSAGE(), 500);
        IF @@TRANCOUNT > 0 ROLLBACK;
        EXEC app.usp_i_Log @userId, N'RequestApproval', @st13, @m13;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE app.usp_DecideApproval @userId INT, @approvalId INT, @decision NVARCHAR(10), @comments NVARCHAR(300) = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON; SET ARITHABORT ON;
    BEGIN TRY
        EXEC app.usp_i_Begin @userId, N'approvalRequests', N'Update';
        BEGIN TRAN;
            IF NOT EXISTS (SELECT 1 FROM dbo.approvalRequests WITH (UPDLOCK, HOLDLOCK) WHERE approvalId = @approvalId)
                THROW 50085, 'Approval request not found.', 1;
            INSERT dbo.approvalHistory (approvalId, decidedBy, decision, comments) VALUES (@approvalId, @userId, @decision, @comments);

        COMMIT;
        EXEC app.usp_i_Log @userId, N'DecideApproval', 'Committed', NULL;
    END TRY
    BEGIN CATCH
        DECLARE @st14 NVARCHAR(10) = CASE WHEN @@TRANCOUNT > 0 THEN 'RolledBack' ELSE 'Failed' END, @m14 NVARCHAR(500) = LEFT(ERROR_MESSAGE(), 500);
        IF @@TRANCOUNT > 0 ROLLBACK;
        EXEC app.usp_i_Log @userId, N'DecideApproval', @st14, @m14;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE app.usp_RequestRefund @userId INT, @paymentId INT, @amount DECIMAL(12,2), @reason NVARCHAR(200), @refundId INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON; SET ARITHABORT ON;
    BEGIN TRY
        EXEC app.usp_i_Begin @userId, N'refunds', N'Create';
        BEGIN TRAN;
            IF NOT EXISTS (SELECT 1 FROM dbo.payments WITH (UPDLOCK) WHERE paymentId = @paymentId) THROW 50085, 'Payment not found.', 1;
            DECLARE @ap INT;
            INSERT dbo.approvalRequests (requestedBy, requiredRoleId, requestType, amount, remarks)
            SELECT @userId, roleId, 'Refund', @amount, @reason FROM dbo.roles WHERE roleName = N'Finance Officer';
            SET @ap = SCOPE_IDENTITY();
            INSERT dbo.refunds (paymentId, approvalId, amount, reason) VALUES (@paymentId, @ap, @amount, @reason);
            SET @refundId = SCOPE_IDENTITY();
        COMMIT;
        EXEC app.usp_i_Log @userId, N'RequestRefund', 'Committed', NULL;
    END TRY
    BEGIN CATCH
        DECLARE @st15 NVARCHAR(10) = CASE WHEN @@TRANCOUNT > 0 THEN 'RolledBack' ELSE 'Failed' END, @m15 NVARCHAR(500) = LEFT(ERROR_MESSAGE(), 500);
        IF @@TRANCOUNT > 0 ROLLBACK;
        EXEC app.usp_i_Log @userId, N'RequestRefund', @st15, @m15;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE app.usp_ProcessRefund @userId INT, @refundId INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON; SET ARITHABORT ON;
    BEGIN TRY
        EXEC app.usp_i_Begin @userId, N'refunds', N'Update';
        BEGIN TRAN;
            IF NOT EXISTS (SELECT 1 FROM dbo.refunds WITH (UPDLOCK) WHERE refundId = @refundId AND status = 'Pending')
                THROW 50098, 'Only a Pending refund can be processed.', 1;
            UPDATE dbo.refunds SET status = 'Approved'  WHERE refundId = @refundId;
            UPDATE dbo.refunds SET status = 'Processed' WHERE refundId = @refundId;
        COMMIT;
        EXEC app.usp_i_Log @userId, N'ProcessRefund', 'Committed', NULL;
    END TRY
    BEGIN CATCH
        DECLARE @st16 NVARCHAR(10) = CASE WHEN @@TRANCOUNT > 0 THEN 'RolledBack' ELSE 'Failed' END, @m16 NVARCHAR(500) = LEFT(ERROR_MESSAGE(), 500);
        IF @@TRANCOUNT > 0 ROLLBACK;
        EXEC app.usp_i_Log @userId, N'ProcessRefund', @st16, @m16;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE app.usp_RequestVehicleTransfer @userId INT, @vehicleId INT, @toBranchId INT, @remarks NVARCHAR(300) = NULL, @transferId INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON; SET ARITHABORT ON;
    BEGIN TRY
        EXEC app.usp_i_Begin @userId, N'vehicleTransfers', N'Create';
        BEGIN TRAN;
            DECLARE @from INT, @vs NVARCHAR(10), @ap INT;
            SELECT @from = branchId, @vs = status FROM dbo.vehicles WITH (UPDLOCK, HOLDLOCK) WHERE vehicleId = @vehicleId;
            IF @from IS NULL THROW 50085, 'Vehicle not found.', 1;
            IF @vs NOT IN ('Available','Reserved') THROW 50098, 'Only Available or Reserved vehicles can be transferred.', 1;
            IF dbo.fn_branchAllowed(@userId, @from) = 0 THROW 50082, 'The vehicle is not at your branch.', 1;
            IF @toBranchId = @from THROW 50097, 'Destination is the same branch.', 1;
            IF EXISTS (SELECT 1 FROM dbo.vehicleTransfers WHERE vehicleId = @vehicleId AND status IN ('Pending','Approved','InTransit'))
                THROW 50098, 'This vehicle already has an open transfer.', 1;
            INSERT dbo.approvalRequests (requestedBy, requiredRoleId, requestType, remarks)
            SELECT @userId, roleId, 'Transfer', @remarks FROM dbo.roles WHERE roleName = N'Inventory Manager';
            SET @ap = SCOPE_IDENTITY();
            INSERT dbo.vehicleTransfers (vehicleId, fromBranchId, toBranchId, requestedBy, approvalId)
            VALUES (@vehicleId, @from, @toBranchId, @userId, @ap);
            SET @transferId = SCOPE_IDENTITY();
        COMMIT;
        EXEC app.usp_i_Log @userId, N'RequestVehicleTransfer', 'Committed', NULL;
    END TRY
    BEGIN CATCH
        DECLARE @st17 NVARCHAR(10) = CASE WHEN @@TRANCOUNT > 0 THEN 'RolledBack' ELSE 'Failed' END, @m17 NVARCHAR(500) = LEFT(ERROR_MESSAGE(), 500);
        IF @@TRANCOUNT > 0 ROLLBACK;
        EXEC app.usp_i_Log @userId, N'RequestVehicleTransfer', @st17, @m17;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE app.usp_AdvanceVehicleTransfer @userId INT, @transferId INT, @newStatus NVARCHAR(10)
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON; SET ARITHABORT ON;
    BEGIN TRY
        EXEC app.usp_i_Begin @userId, N'vehicleTransfers', N'Update';
        BEGIN TRAN;
            IF NOT EXISTS (SELECT 1 FROM dbo.vehicleTransfers WITH (UPDLOCK) WHERE transferId = @transferId) THROW 50085, 'Transfer not found.', 1;
            UPDATE dbo.vehicleTransfers SET status = @newStatus WHERE transferId = @transferId;
        COMMIT;
        EXEC app.usp_i_Log @userId, N'AdvanceVehicleTransfer', 'Committed', NULL;
    END TRY
    BEGIN CATCH
        DECLARE @st18 NVARCHAR(10) = CASE WHEN @@TRANCOUNT > 0 THEN 'RolledBack' ELSE 'Failed' END, @m18 NVARCHAR(500) = LEFT(ERROR_MESSAGE(), 500);
        IF @@TRANCOUNT > 0 ROLLBACK;
        EXEC app.usp_i_Log @userId, N'AdvanceVehicleTransfer', @st18, @m18;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE app.usp_RequestStockTransfer
    @userId INT, @itemId INT, @fromBranchId INT, @toBranchId INT, @quantity INT, @remarks NVARCHAR(300) = NULL, @transferId INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON; SET ARITHABORT ON;
    BEGIN TRY
        EXEC app.usp_i_Begin @userId, N'stockTransfers', N'Create';
        IF @quantity <= 0 OR @fromBranchId = @toBranchId THROW 50097, 'Quantity must be positive and branches must differ.', 1;
        BEGIN TRAN;
            IF dbo.fn_branchAllowed(@userId, @fromBranchId) = 0 THROW 50082, 'Source branch is not yours.', 1;
            IF NOT EXISTS (SELECT 1 FROM dbo.branchStock WITH (UPDLOCK, HOLDLOCK)
                           WHERE branchId = @fromBranchId AND itemId = @itemId AND quantityOnHand >= @quantity)
                THROW 50045, 'Source branch does not have enough stock.', 1;
            DECLARE @ap INT;
            INSERT dbo.approvalRequests (requestedBy, requiredRoleId, requestType, remarks)
            SELECT @userId, roleId, 'Transfer', @remarks FROM dbo.roles WHERE roleName = N'Inventory Manager';
            SET @ap = SCOPE_IDENTITY();
            INSERT dbo.stockTransfers (itemId, fromBranchId, toBranchId, quantity, requestedBy, approvalId)
            VALUES (@itemId, @fromBranchId, @toBranchId, @quantity, @userId, @ap);
            SET @transferId = SCOPE_IDENTITY();
        COMMIT;
        EXEC app.usp_i_Log @userId, N'RequestStockTransfer', 'Committed', NULL;
    END TRY
    BEGIN CATCH
        DECLARE @st19 NVARCHAR(10) = CASE WHEN @@TRANCOUNT > 0 THEN 'RolledBack' ELSE 'Failed' END, @m19 NVARCHAR(500) = LEFT(ERROR_MESSAGE(), 500);
        IF @@TRANCOUNT > 0 ROLLBACK;
        EXEC app.usp_i_Log @userId, N'RequestStockTransfer', @st19, @m19;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE app.usp_AdvanceStockTransfer @userId INT, @transferId INT, @newStatus NVARCHAR(10)
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON; SET ARITHABORT ON;
    BEGIN TRY
        EXEC app.usp_i_Begin @userId, N'stockTransfers', N'Update';
        BEGIN TRAN;
            IF NOT EXISTS (SELECT 1 FROM dbo.stockTransfers WITH (UPDLOCK) WHERE transferId = @transferId) THROW 50085, 'Transfer not found.', 1;
            UPDATE dbo.stockTransfers SET status = @newStatus WHERE transferId = @transferId;
        COMMIT;
        EXEC app.usp_i_Log @userId, N'AdvanceStockTransfer', 'Committed', NULL;
    END TRY
    BEGIN CATCH
        DECLARE @st20 NVARCHAR(10) = CASE WHEN @@TRANCOUNT > 0 THEN 'RolledBack' ELSE 'Failed' END, @m20 NVARCHAR(500) = LEFT(ERROR_MESSAGE(), 500);
        IF @@TRANCOUNT > 0 ROLLBACK;
        EXEC app.usp_i_Log @userId, N'AdvanceStockTransfer', @st20, @m20;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE app.usp_OpenServiceJob
    @userId INT, @vehicleId INT, @jobType NVARCHAR(10), @dueAt DATETIME2,
    @priority NVARCHAR(10) = N'Normal', @inquiryId INT = NULL,
    @jobId INT OUTPUT, @branchId INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON; SET ARITHABORT ON;
    BEGIN TRY
        EXEC app.usp_i_Begin @userId, N'serviceJobs', N'Create';
        BEGIN TRAN;
            DECLARE @cust INT, @mine INT = (SELECT branchId FROM dbo.users WHERE userId = @userId);
            SELECT TOP (1) @cust = customerId FROM dbo.bookings
            WHERE vehicleId = @vehicleId AND status IN ('Confirmed','Delivered') ORDER BY bookingDate DESC;
            IF @cust IS NULL THROW 50060, 'Service jobs are only for vehicles sold by the showroom.', 1;

            SET @branchId = @mine;
            IF @priority <> 'Urgent'
               AND COALESCE((SELECT usableBays - openJobs FROM workshop.vw_BranchLoad WHERE branchId = @mine), 0) <= 0
            BEGIN
                SELECT TOP (1) @branchId = branchId FROM workshop.vw_BranchLoad
                WHERE usableBays - openJobs > 0
                ORDER BY (usableBays - openJobs) DESC, loadPct, branchId;
                IF @branchId IS NULL SET @branchId = @mine;
            END;

            INSERT dbo.serviceJobs (branchId, vehicleId, customerId, inquiryId, jobType, priority, dueAt)
            VALUES (@branchId, @vehicleId, @cust, @inquiryId, @jobType, @priority, @dueAt);
            SET @jobId = SCOPE_IDENTITY();
        COMMIT;
        EXEC app.usp_i_Log @userId, N'OpenServiceJob', 'Committed', NULL;
    END TRY
    BEGIN CATCH
        DECLARE @st21 NVARCHAR(10) = CASE WHEN @@TRANCOUNT > 0 THEN 'RolledBack' ELSE 'Failed' END, @m21 NVARCHAR(500) = LEFT(ERROR_MESSAGE(), 500);
        IF @@TRANCOUNT > 0 ROLLBACK;
        EXEC app.usp_i_Log @userId, N'OpenServiceJob', @st21, @m21;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE app.usp_StartServiceJob @userId INT, @jobId INT, @bayId INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON; SET ARITHABORT ON;
    BEGIN TRY
        EXEC app.usp_i_Begin @userId, N'serviceJobs', N'Update';
        BEGIN TRAN;
            DECLARE @branch INT, @type NVARCHAR(10), @prio NVARCHAR(10), @st NVARCHAR(12);
            SET @bayId = NULL;
            SELECT @branch = branchId, @type = jobType, @prio = priority, @st = status
            FROM dbo.serviceJobs WITH (UPDLOCK) WHERE jobId = @jobId;
            IF @st IS NULL THROW 50085, 'Job not found.', 1;
            IF dbo.fn_branchAllowed(@userId, @branch) = 0 THROW 50082, 'This job belongs to another workshop.', 1;
            IF @st <> 'Open' THROW 50098, 'Only an Open job can be started.', 1;

            SELECT TOP (1) @bayId = bayId FROM dbo.serviceBays WITH (UPDLOCK, READPAST, ROWLOCK)
            WHERE branchId = @branch AND status = 'Free'
            ORDER BY CASE WHEN @type = 'Warranty' AND bayType = 'Warranty' THEN 0
                          WHEN @prio = 'Urgent'  AND bayType = 'Express'  THEN 0 ELSE 1 END, bayNumber;
            IF @bayId IS NULL THROW 50066, 'No free service bay right now.', 1;

            UPDATE dbo.serviceJobs SET bayId = @bayId, status = 'InProgress' WHERE jobId = @jobId;
        COMMIT;
        EXEC app.usp_i_Log @userId, N'StartServiceJob', 'Committed', NULL;
    END TRY
    BEGIN CATCH
        DECLARE @st22 NVARCHAR(10) = CASE WHEN @@TRANCOUNT > 0 THEN 'RolledBack' ELSE 'Failed' END, @m22 NVARCHAR(500) = LEFT(ERROR_MESSAGE(), 500);
        IF @@TRANCOUNT > 0 ROLLBACK;
        EXEC app.usp_i_Log @userId, N'StartServiceJob', @st22, @m22;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE app.usp_CompleteServiceJob @userId INT, @jobId INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON; SET ARITHABORT ON;
    BEGIN TRY
        EXEC app.usp_i_Begin @userId, N'serviceJobs', N'Update';
        BEGIN TRAN;
            DECLARE @b INT = (SELECT branchId FROM dbo.serviceJobs WITH (UPDLOCK) WHERE jobId = @jobId AND status = 'InProgress');
            IF @b IS NULL THROW 50098, 'Only an in-progress job can be completed.', 1;
            IF dbo.fn_branchAllowed(@userId, @b) = 0 THROW 50082, 'This job belongs to another workshop.', 1;
            UPDATE dbo.serviceJobs SET status = 'Completed' WHERE jobId = @jobId;
        COMMIT;
        EXEC app.usp_i_Log @userId, N'CompleteServiceJob', 'Committed', NULL;
    END TRY
    BEGIN CATCH
        DECLARE @st23 NVARCHAR(10) = CASE WHEN @@TRANCOUNT > 0 THEN 'RolledBack' ELSE 'Failed' END, @m23 NVARCHAR(500) = LEFT(ERROR_MESSAGE(), 500);
        IF @@TRANCOUNT > 0 ROLLBACK;
        EXEC app.usp_i_Log @userId, N'CompleteServiceJob', @st23, @m23;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE app.usp_IssuePartToJob @userId INT, @jobId INT, @itemId INT, @quantity INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON; SET ARITHABORT ON;
    BEGIN TRY
        EXEC app.usp_i_Begin @userId, N'jobParts', N'Create';
        IF @quantity <= 0 THROW 50097, 'Quantity must be positive.', 1;
        BEGIN TRAN;
            DECLARE @b INT = (SELECT branchId FROM dbo.serviceJobs WITH (UPDLOCK) WHERE jobId = @jobId);
            IF @b IS NULL THROW 50085, 'Job not found.', 1;
            IF dbo.fn_branchAllowed(@userId, @b) = 0 THROW 50082, 'This job belongs to another workshop.', 1;
            UPDATE dbo.jobParts SET qtyIssued += @quantity WHERE jobId = @jobId AND itemId = @itemId;
            IF @@ROWCOUNT = 0 INSERT dbo.jobParts (jobId, itemId, qtyIssued) VALUES (@jobId, @itemId, @quantity);

        COMMIT;
        EXEC app.usp_i_Log @userId, N'IssuePartToJob', 'Committed', NULL;
    END TRY
    BEGIN CATCH
        DECLARE @st24 NVARCHAR(10) = CASE WHEN @@TRANCOUNT > 0 THEN 'RolledBack' ELSE 'Failed' END, @m24 NVARCHAR(500) = LEFT(ERROR_MESSAGE(), 500);
        IF @@TRANCOUNT > 0 ROLLBACK;
        EXEC app.usp_i_Log @userId, N'IssuePartToJob', @st24, @m24;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE app.usp_ConsumePart @userId INT, @jobId INT, @itemId INT, @quantity INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON; SET ARITHABORT ON;
    BEGIN TRY
        EXEC app.usp_i_Begin @userId, N'jobParts', N'Update';
        IF @quantity <= 0 THROW 50097, 'Quantity must be positive.', 1;
        BEGIN TRAN;
            UPDATE jp SET qtyConsumed += @quantity
            FROM dbo.jobParts jp WITH (UPDLOCK) JOIN dbo.serviceJobs j ON j.jobId = jp.jobId
            WHERE jp.jobId = @jobId AND jp.itemId = @itemId AND dbo.fn_branchAllowed(@userId, j.branchId) = 1;
            IF @@ROWCOUNT = 0 THROW 50085, 'Issued part not found on this job.', 1;
        COMMIT;
        EXEC app.usp_i_Log @userId, N'ConsumePart', 'Committed', NULL;
    END TRY
    BEGIN CATCH
        DECLARE @st25 NVARCHAR(10) = CASE WHEN @@TRANCOUNT > 0 THEN 'RolledBack' ELSE 'Failed' END, @m25 NVARCHAR(500) = LEFT(ERROR_MESSAGE(), 500);
        IF @@TRANCOUNT > 0 ROLLBACK;
        EXEC app.usp_i_Log @userId, N'ConsumePart', @st25, @m25;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE app.usp_CreateServiceInvoice @userId INT, @jobId INT, @labourCharge DECIMAL(12,2), @invoiceId INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON; SET ARITHABORT ON;
    BEGIN TRY
        EXEC app.usp_i_Begin @userId, N'invoices', N'Create';
        IF @labourCharge < 0 THROW 50097, 'Labour charge cannot be negative.', 1;
        BEGIN TRAN;
            DECLARE @cust INT, @st NVARCHAR(12);
            SELECT @cust = customerId, @st = status FROM dbo.serviceJobs WITH (UPDLOCK) WHERE jobId = @jobId;
            IF @cust IS NULL THROW 50085, 'Job not found.', 1;
            IF @st <> 'Completed' THROW 50098, 'Invoice a job only after it is completed.', 1;
            IF EXISTS (SELECT 1 FROM dbo.invoices WHERE jobId = @jobId AND status <> 'Cancelled') THROW 50098, 'This job is already invoiced.', 1;

            INSERT dbo.invoices (customerId, jobId, createdBy, invoiceType, totalAmount) VALUES (@cust, @jobId, @userId, 'Service', 0);
            SET @invoiceId = SCOPE_IDENTITY();
            INSERT dbo.invoiceItems (invoiceId, itemId, description, quantity, unitPrice)
            SELECT @invoiceId, jp.itemId, si.itemName, jp.qtyConsumed, si.unitPrice
            FROM dbo.jobParts jp JOIN dbo.stockItems si ON si.itemId = jp.itemId
            WHERE jp.jobId = @jobId AND jp.qtyConsumed > 0;
            INSERT dbo.invoiceItems (invoiceId, description, quantity, unitPrice)
            VALUES (@invoiceId, N'Labour / workshop charge', 1, @labourCharge);
        COMMIT;
        EXEC app.usp_i_Log @userId, N'CreateServiceInvoice', 'Committed', NULL;
    END TRY
    BEGIN CATCH
        DECLARE @st26 NVARCHAR(10) = CASE WHEN @@TRANCOUNT > 0 THEN 'RolledBack' ELSE 'Failed' END, @m26 NVARCHAR(500) = LEFT(ERROR_MESSAGE(), 500);
        IF @@TRANCOUNT > 0 ROLLBACK;
        EXEC app.usp_i_Log @userId, N'CreateServiceInvoice', @st26, @m26;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE app.usp_EscalateOverdueJobs @userId INT, @branchId INT = NULL, @escalated INT = 0 OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON; SET ARITHABORT ON;
    BEGIN TRY
        EXEC app.usp_i_Begin @userId, N'jobEscalations', N'Create';
        IF @branchId IS NOT NULL AND dbo.fn_branchAllowed(@userId, @branchId) = 0 THROW 50082, 'Not your branch.', 1;
        IF @branchId IS NULL AND dbo.fn_branchAllowed(@userId, -1) = 0
            SET @branchId = (SELECT branchId FROM dbo.users WHERE userId = @userId);
        BEGIN TRAN;
            INSERT dbo.jobEscalations (jobId, escalatedTo, reason)
            SELECT j.jobId, COALESCE(mgr.userId, adm.userId),
                   N'Overdue by ' + CAST(DATEDIFF(MINUTE, j.dueAt, SYSDATETIME()) AS NVARCHAR(10)) + N' minutes'
            FROM dbo.serviceJobs j
            OUTER APPLY (SELECT TOP (1) u.userId FROM dbo.users u JOIN dbo.roles r ON r.roleId = u.roleId
                         WHERE r.roleName = N'Workshop Manager' AND u.branchId = j.branchId AND u.isActive = 1 ORDER BY u.userId) mgr
            OUTER APPLY (SELECT TOP (1) u.userId FROM dbo.users u JOIN dbo.roles r ON r.roleId = u.roleId
                         WHERE r.roleName = N'Administrator' AND u.isActive = 1 ORDER BY u.userId) adm
            WHERE j.status IN ('Open','InProgress') AND j.dueAt < SYSDATETIME()
              AND (@branchId IS NULL OR j.branchId = @branchId)
              AND COALESCE(mgr.userId, adm.userId) IS NOT NULL
              AND NOT EXISTS (SELECT 1 FROM dbo.jobEscalations e WHERE e.jobId = j.jobId AND e.resolvedAt IS NULL);
            SET @escalated = @@ROWCOUNT;
        COMMIT;
        EXEC app.usp_i_Log @userId, N'EscalateOverdueJobs', 'Committed', NULL;
    END TRY
    BEGIN CATCH
        DECLARE @st27 NVARCHAR(10) = CASE WHEN @@TRANCOUNT > 0 THEN 'RolledBack' ELSE 'Failed' END, @m27 NVARCHAR(500) = LEFT(ERROR_MESSAGE(), 500);
        IF @@TRANCOUNT > 0 ROLLBACK;
        EXEC app.usp_i_Log @userId, N'EscalateOverdueJobs', @st27, @m27;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE app.usp_CreateProcurementOrder
    @userId INT, @branchId INT, @supplierId INT, @orderType NVARCHAR(10), @itemsJson NVARCHAR(MAX),
    @orderId INT OUTPUT, @approvalId INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON; SET ARITHABORT ON;
    BEGIN TRY
        EXEC app.usp_i_Begin @userId, N'procurementOrders', N'Create';
        IF ISJSON(@itemsJson) = 0 THROW 50097, 'Items must be valid JSON.', 1;
        BEGIN TRAN;
            IF dbo.fn_branchAllowed(@userId, @branchId) = 0 THROW 50082, 'Not your branch.', 1;
            DECLARE @items TABLE (itemId INT NULL, variantId INT NULL, quantity INT, unitCost DECIMAL(12,2));
            INSERT @items
            SELECT itemId, variantId, quantity, unitCost
            FROM OPENJSON(@itemsJson) WITH (itemId INT '$.itemId', variantId INT '$.variantId', quantity INT '$.quantity', unitCost DECIMAL(12,2) '$.unitCost');
            IF NOT EXISTS (SELECT 1 FROM @items) THROW 50097, 'An order needs at least one item.', 1;

            DECLARE @total DECIMAL(12,2) = (SELECT SUM(quantity * unitCost) FROM @items), @status NVARCHAR(10) = 'Draft';
            IF @total >= dbo.fn_largeProcurementLimit() AND @approvalId IS NULL
            BEGIN
                INSERT dbo.approvalRequests (requestedBy, requiredRoleId, requestType, amount, remarks)
                SELECT @userId, roleId, 'Procurement', @total, N'Large procurement order' FROM dbo.roles WHERE roleName = N'Finance Officer';
                SET @approvalId = SCOPE_IDENTITY();
                SET @status = 'Pending';
            END;
            INSERT dbo.procurementOrders (branchId, supplierId, createdBy, approvalId, orderType, totalCost, status)
            VALUES (@branchId, @supplierId, @userId, @approvalId, @orderType, @total, @status);
            SET @orderId = SCOPE_IDENTITY();
            INSERT dbo.procurementOrderItems (orderId, itemId, variantId, quantity, unitCost)
            SELECT @orderId, itemId, variantId, quantity, unitCost FROM @items;
        COMMIT;
        EXEC app.usp_i_Log @userId, N'CreateProcurementOrder', 'Committed', NULL;
    END TRY
    BEGIN CATCH
        DECLARE @st28 NVARCHAR(10) = CASE WHEN @@TRANCOUNT > 0 THEN 'RolledBack' ELSE 'Failed' END, @m28 NVARCHAR(500) = LEFT(ERROR_MESSAGE(), 500);
        IF @@TRANCOUNT > 0 ROLLBACK;
        EXEC app.usp_i_Log @userId, N'CreateProcurementOrder', @st28, @m28;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE app.usp_SetProcurementStatus @userId INT, @orderId INT, @newStatus NVARCHAR(10)
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON; SET ARITHABORT ON;
    BEGIN TRY
        EXEC app.usp_i_Begin @userId, N'procurementOrders', N'Update';
        BEGIN TRAN;
            IF NOT EXISTS (SELECT 1 FROM dbo.procurementOrders WITH (UPDLOCK) WHERE orderId = @orderId) THROW 50085, 'Order not found.', 1;
            UPDATE dbo.procurementOrders SET status = @newStatus WHERE orderId = @orderId;
        COMMIT;
        EXEC app.usp_i_Log @userId, N'SetProcurementStatus', 'Committed', NULL;
    END TRY
    BEGIN CATCH
        DECLARE @st29 NVARCHAR(10) = CASE WHEN @@TRANCOUNT > 0 THEN 'RolledBack' ELSE 'Failed' END, @m29 NVARCHAR(500) = LEFT(ERROR_MESSAGE(), 500);
        IF @@TRANCOUNT > 0 ROLLBACK;
        EXEC app.usp_i_Log @userId, N'SetProcurementStatus', @st29, @m29;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE app.usp_ReceiveProcurementItems @userId INT, @orderItemId INT, @quantity INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON; SET ARITHABORT ON;
    BEGIN TRY
        EXEC app.usp_i_Begin @userId, N'procurementOrders', N'Update';
        IF @quantity <= 0 THROW 50097, 'Quantity must be positive.', 1;
        BEGIN TRAN;
            UPDATE poi SET receivedQuantity += @quantity
            FROM dbo.procurementOrderItems poi WITH (UPDLOCK) JOIN dbo.procurementOrders o ON o.orderId = poi.orderId
            WHERE poi.orderItemId = @orderItemId AND o.status = 'Ordered' AND dbo.fn_branchAllowed(@userId, o.branchId) = 1;
            IF @@ROWCOUNT = 0 THROW 50098, 'Item not found on an Ordered order of your branch.', 1;

        COMMIT;
        EXEC app.usp_i_Log @userId, N'ReceiveProcurementItems', 'Committed', NULL;
    END TRY
    BEGIN CATCH
        DECLARE @st30 NVARCHAR(10) = CASE WHEN @@TRANCOUNT > 0 THEN 'RolledBack' ELSE 'Failed' END, @m30 NVARCHAR(500) = LEFT(ERROR_MESSAGE(), 500);
        IF @@TRANCOUNT > 0 ROLLBACK;
        EXEC app.usp_i_Log @userId, N'ReceiveProcurementItems', @st30, @m30;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE app.usp_RecordExpense
    @userId INT, @branchId INT, @category NVARCHAR(15), @amount DECIMAL(12,2), @expenseDate DATE,
    @description NVARCHAR(200) = NULL, @orderId INT = NULL, @jobId INT = NULL, @expenseId INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON; SET ARITHABORT ON;
    BEGIN TRY
        EXEC app.usp_i_Begin @userId, N'expenses', N'Create';
        IF @amount <= 0 THROW 50097, 'Amount must be positive.', 1;
        IF dbo.fn_branchAllowed(@userId, @branchId) = 0 THROW 50082, 'Not your branch.', 1;
        BEGIN TRAN;
            INSERT dbo.expenses (branchId, createdBy, orderId, jobId, expenseCategory, amount, expenseDate, description)
            VALUES (@branchId, @userId, @orderId, @jobId, @category, @amount, @expenseDate, @description);
            SET @expenseId = SCOPE_IDENTITY();
        COMMIT;
        EXEC app.usp_i_Log @userId, N'RecordExpense', 'Committed', NULL;
    END TRY
    BEGIN CATCH
        DECLARE @st31 NVARCHAR(10) = CASE WHEN @@TRANCOUNT > 0 THEN 'RolledBack' ELSE 'Failed' END, @m31 NVARCHAR(500) = LEFT(ERROR_MESSAGE(), 500);
        IF @@TRANCOUNT > 0 ROLLBACK;
        EXEC app.usp_i_Log @userId, N'RecordExpense', @st31, @m31;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE app.usp_RegisterUser
    @adminUserId INT, @username NVARCHAR(50), @password NVARCHAR(200), @fullName NVARCHAR(100),
    @email NVARCHAR(100), @roleId INT, @branchId INT, @newUserId INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    BEGIN TRY
        EXEC app.usp_i_Begin @adminUserId, N'users', N'Create';
        IF LEN(@password) < 8 OR @password NOT LIKE '%[0-9]%' OR @password NOT LIKE '%[A-Za-z]%'
            THROW 50097, 'Password needs 8+ characters with letters and digits.', 1;
        DECLARE @salt VARBINARY(32) = CRYPT_GEN_RANDOM(32);
        BEGIN TRAN;
            INSERT dbo.users (roleId, branchId, fullName, username, passwordHash, passwordSalt, email)
            VALUES (@roleId, @branchId, @fullName, @username, dbo.fn_hashPassword(@salt, @password), @salt, @email);
            SET @newUserId = SCOPE_IDENTITY();
        COMMIT;
        EXEC app.usp_i_Log @adminUserId, N'RegisterUser', 'Committed', NULL;
    END TRY
    BEGIN CATCH
        DECLARE @st32 NVARCHAR(10) = CASE WHEN @@TRANCOUNT > 0 THEN 'RolledBack' ELSE 'Failed' END, @m32 NVARCHAR(500) = LEFT(ERROR_MESSAGE(), 500);
        IF @@TRANCOUNT > 0 ROLLBACK;
        EXEC app.usp_i_Log @adminUserId, N'RegisterUser', @st32, @m32;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE app.usp_Login
    @username NVARCHAR(50), @password NVARCHAR(200), @ipAddress NVARCHAR(45) = NULL, @deviceInfo NVARCHAR(200) = NULL,
    @userId INT = NULL OUTPUT, @sessionId BIGINT = NULL OUTPUT, @roleName NVARCHAR(50) = NULL OUTPUT, @branchId INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @uid INT, @salt VARBINARY(32), @hash VARBINARY(64), @active BIT, @since DATETIME2 = DATEADD(MINUTE, -15, SYSDATETIME()), @fails INT;

    SELECT @fails = COUNT(*) FROM dbo.loginSessions
    WHERE attemptedUsername = @username AND status = 'Failed' AND loginTime >= @since
      AND loginTime > COALESCE((SELECT MAX(loginTime) FROM dbo.loginSessions
                                WHERE attemptedUsername = @username AND status <> 'Failed'), '0001-01-01');
    IF @fails >= 5
    BEGIN
        INSERT dbo.loginSessions (userId, attemptedUsername, ipAddress, deviceInfo, status) VALUES (NULL, @username, @ipAddress, @deviceInfo, 'Failed');
        THROW 50100, 'Too many failed attempts. Try again in 15 minutes.', 1;
    END;

    SELECT @uid = userId, @salt = passwordSalt, @hash = passwordHash, @active = isActive FROM dbo.users WHERE username = @username;
    IF @uid IS NULL OR @active = 0 OR dbo.fn_hashPassword(@salt, @password) <> @hash
    BEGIN
        INSERT dbo.loginSessions (userId, attemptedUsername, ipAddress, deviceInfo, status) VALUES (@uid, @username, @ipAddress, @deviceInfo, 'Failed');
        THROW 50101, 'Invalid username or password.', 1;
    END;

    INSERT dbo.loginSessions (userId, attemptedUsername, ipAddress, deviceInfo, status) VALUES (@uid, @username, @ipAddress, @deviceInfo, 'Active');
    SET @sessionId = SCOPE_IDENTITY();
    SELECT @userId = u.userId, @roleName = r.roleName, @branchId = u.branchId
    FROM dbo.users u JOIN dbo.roles r ON r.roleId = u.roleId WHERE u.userId = @uid;
END;
GO

CREATE OR ALTER PROCEDURE app.usp_Logout @sessionId BIGINT
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE dbo.loginSessions SET status = 'LoggedOut', logoutTime = SYSDATETIME() WHERE sessionId = @sessionId AND status = 'Active';
END;
GO

CREATE OR ALTER PROCEDURE app.usp_ChangePassword @userId INT, @oldPassword NVARCHAR(200), @newPassword NVARCHAR(200)
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @salt VARBINARY(32), @hash VARBINARY(64), @newSalt VARBINARY(32) = CRYPT_GEN_RANDOM(32);
    SELECT @salt = passwordSalt, @hash = passwordHash FROM dbo.users WHERE userId = @userId AND isActive = 1;
    IF @salt IS NULL OR dbo.fn_hashPassword(@salt, @oldPassword) <> @hash THROW 50101, 'Current password is wrong.', 1;
    IF LEN(@newPassword) < 8 OR @newPassword NOT LIKE '%[0-9]%' OR @newPassword NOT LIKE '%[A-Za-z]%'
        THROW 50097, 'Password needs 8+ characters with letters and digits.', 1;
    EXEC sys.sp_set_session_context @key = N'userId', @value = @userId;
    UPDATE dbo.users SET passwordSalt = @newSalt, passwordHash = dbo.fn_hashPassword(@newSalt, @newPassword) WHERE userId = @userId;
END;
GO

IF DATABASE_PRINCIPAL_ID(N'role_AppService') IS NULL CREATE ROLE role_AppService;
IF DATABASE_PRINCIPAL_ID(N'app_u_administrator')  IS NULL CREATE USER app_u_administrator  WITHOUT LOGIN;
IF DATABASE_PRINCIPAL_ID(N'app_u_sales')          IS NULL CREATE USER app_u_sales          WITHOUT LOGIN;
IF DATABASE_PRINCIPAL_ID(N'app_u_workshop')       IS NULL CREATE USER app_u_workshop       WITHOUT LOGIN;
IF DATABASE_PRINCIPAL_ID(N'app_u_inventory')      IS NULL CREATE USER app_u_inventory      WITHOUT LOGIN;
IF DATABASE_PRINCIPAL_ID(N'app_u_finance')        IS NULL CREATE USER app_u_finance        WITHOUT LOGIN;
ALTER ROLE role_Administrator   ADD MEMBER app_u_administrator;
ALTER ROLE role_SalesConsultant ADD MEMBER app_u_sales;
ALTER ROLE role_WorkshopManager ADD MEMBER app_u_workshop;
ALTER ROLE role_InventoryManager ADD MEMBER app_u_inventory;
ALTER ROLE role_FinanceOfficer  ADD MEMBER app_u_finance;
GRANT IMPERSONATE ON USER::app_u_administrator TO role_AppService;
GRANT IMPERSONATE ON USER::app_u_sales         TO role_AppService;
GRANT IMPERSONATE ON USER::app_u_workshop      TO role_AppService;
GRANT IMPERSONATE ON USER::app_u_inventory     TO role_AppService;
GRANT IMPERSONATE ON USER::app_u_finance       TO role_AppService;
GO

CREATE OR ALTER PROCEDURE app.usp_SessionInfo
    @userId INT, @fullName NVARCHAR(100) OUTPUT, @branchName NVARCHAR(100) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT @fullName = u.fullName, @branchName = b.branchName
    FROM dbo.users u
    JOIN dbo.branches b ON b.branchId = u.branchId
    WHERE u.userId = @userId;
END;
GO

CREATE OR ALTER PROCEDURE app.usp_AdminUsers
AS
BEGIN
    SET NOCOUNT ON;
    IF dbo.fn_isAdmin() <> 1 THROW 50080, 'Administrators only.', 1;
    SELECT u.userId, u.username, u.fullName, r.roleName, b.branchName, u.isActive, u.createdAt
    FROM dbo.users u
    JOIN dbo.roles r ON r.roleId = u.roleId
    JOIN dbo.branches b ON b.branchId = u.branchId
    ORDER BY u.userId;
END;
GO

CREATE OR ALTER PROCEDURE app.usp_AdminSessions
AS
BEGIN
    SET NOCOUNT ON;
    IF dbo.fn_isAdmin() <> 1 THROW 50080, 'Administrators only.', 1;
    SELECT TOP (300) s.sessionId, s.loginTime, s.logoutTime,
           COALESCE(u.username, s.attemptedUsername) AS username,
           s.status, s.ipAddress, s.deviceInfo
    FROM dbo.loginSessions s
    LEFT JOIN dbo.users u ON u.userId = s.userId
    ORDER BY s.sessionId DESC;
END;
GO

CREATE OR ALTER PROCEDURE app.usp_AdminLookups
AS
BEGIN
    SET NOCOUNT ON;
    IF dbo.fn_isAdmin() <> 1 THROW 50080, 'Administrators only.', 1;
    SELECT roleId, roleName FROM dbo.roles ORDER BY roleId;
    SELECT branchId, branchName FROM dbo.branches ORDER BY branchId;
END;
GO

GRANT EXECUTE ON app.usp_SessionInfo  TO role_AppService;
GRANT EXECUTE ON app.usp_AdminUsers    TO role_Administrator;
GRANT EXECUTE ON app.usp_AdminSessions TO role_Administrator;
GRANT EXECUTE ON app.usp_AdminLookups  TO role_Administrator;
GO

GRANT EXECUTE ON app.usp_SubmitInquiry TO role_AppService;
GRANT EXECUTE ON app.usp_Login         TO role_AppService;
GRANT EXECUTE ON app.usp_Logout        TO role_AppService;
GRANT EXECUTE ON app.usp_ChangePassword TO role_AppService;

GRANT EXECUTE ON app.usp_DecideApproval TO role_Administrator, role_InventoryManager, role_FinanceOfficer;
GRANT EXECUTE ON app.usp_SubmitInquiry  TO role_Administrator, role_SalesConsultant;
GRANT EXECUTE ON app.usp_ChangePassword TO role_Administrator, role_SalesConsultant, role_WorkshopManager, role_InventoryManager, role_FinanceOfficer;

GRANT EXECUTE ON app.usp_UpdateInquiryStatus  TO role_SalesConsultant;
GRANT EXECUTE ON app.usp_SetAssignmentStatus  TO role_SalesConsultant;
GRANT EXECUTE ON app.usp_ScheduleTestDrive    TO role_SalesConsultant;
GRANT EXECUTE ON app.usp_BookVehicle          TO role_SalesConsultant;
GRANT EXECUTE ON app.usp_CancelBooking        TO role_SalesConsultant;
GRANT EXECUTE ON app.usp_DeliverVehicle       TO role_SalesConsultant;
GRANT EXECUTE ON app.usp_RequestApproval      TO role_SalesConsultant, role_InventoryManager;

GRANT EXECUTE ON app.usp_OpenServiceJob       TO role_WorkshopManager;
GRANT EXECUTE ON app.usp_StartServiceJob      TO role_WorkshopManager;
GRANT EXECUTE ON app.usp_CompleteServiceJob   TO role_WorkshopManager;
GRANT EXECUTE ON app.usp_IssuePartToJob       TO role_WorkshopManager;
GRANT EXECUTE ON app.usp_ConsumePart          TO role_WorkshopManager;
GRANT EXECUTE ON app.usp_EscalateOverdueJobs  TO role_WorkshopManager;
GRANT EXECUTE ON app.usp_RecordExpense        TO role_WorkshopManager;

GRANT EXECUTE ON app.usp_RequestVehicleTransfer   TO role_InventoryManager;
GRANT EXECUTE ON app.usp_AdvanceVehicleTransfer   TO role_InventoryManager;
GRANT EXECUTE ON app.usp_RequestStockTransfer     TO role_InventoryManager;
GRANT EXECUTE ON app.usp_AdvanceStockTransfer     TO role_InventoryManager;
GRANT EXECUTE ON app.usp_CreateProcurementOrder   TO role_InventoryManager;
GRANT EXECUTE ON app.usp_SetProcurementStatus     TO role_InventoryManager, role_FinanceOfficer;
GRANT EXECUTE ON app.usp_ReceiveProcurementItems  TO role_InventoryManager;

GRANT EXECUTE ON app.usp_CreateSaleInvoice     TO role_FinanceOfficer;
GRANT EXECUTE ON app.usp_CreateServiceInvoice  TO role_FinanceOfficer;
GRANT EXECUTE ON app.usp_AddInvoiceItem        TO role_FinanceOfficer;
GRANT EXECUTE ON app.usp_RecordPayment         TO role_FinanceOfficer;
GRANT EXECUTE ON app.usp_RequestRefund         TO role_FinanceOfficer;
GRANT EXECUTE ON app.usp_ProcessRefund         TO role_FinanceOfficer;
GRANT EXECUTE ON app.usp_RecordExpense         TO role_FinanceOfficer;

GRANT EXECUTE ON SCHEMA::app TO role_Administrator;
GO

SELECT 'procedures in app schema' AS item, COUNT(*) AS total FROM sys.procedures WHERE schema_id = SCHEMA_ID('app');
GO

GO

