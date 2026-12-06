-- DDL for the Smart Car Showroom database.
GO

IF DB_ID(N'CarShowroomDB') IS NULL CREATE DATABASE CarShowroomDB;
GO
USE CarShowroomDB;
GO

CREATE TABLE dbo.branches (
    branchId    INT IDENTITY(1,1) CONSTRAINT PK_branches PRIMARY KEY,
    branchName  NVARCHAR(100) NOT NULL CONSTRAINT UQ_branches_name UNIQUE,
    city        NVARCHAR(60)  NOT NULL,
    address     NVARCHAR(200) NOT NULL,
    phone       NVARCHAR(20)  NULL
);

CREATE TABLE dbo.roles (
    roleId      INT IDENTITY(1,1) CONSTRAINT PK_roles PRIMARY KEY,
    roleName    NVARCHAR(50)  NOT NULL CONSTRAINT UQ_roles_name UNIQUE,
    description NVARCHAR(200) NULL
);

CREATE TABLE dbo.permissions (
    permissionId INT IDENTITY(1,1) CONSTRAINT PK_permissions PRIMARY KEY,
    resourceName NVARCHAR(100) NOT NULL,
    actionType   NVARCHAR(10)  NOT NULL
        CONSTRAINT CK_permissions_action CHECK (actionType IN ('Create','Read','Update','Delete')),
    CONSTRAINT UQ_permissions_res_action UNIQUE (resourceName, actionType)
);

CREATE TABLE dbo.rolePermissions (
    roleId       INT NOT NULL CONSTRAINT FK_rolePerm_role  FOREIGN KEY REFERENCES dbo.roles(roleId),
    permissionId INT NOT NULL CONSTRAINT FK_rolePerm_perm  FOREIGN KEY REFERENCES dbo.permissions(permissionId),
    CONSTRAINT PK_rolePermissions PRIMARY KEY (roleId, permissionId)
);

CREATE TABLE dbo.users (
    userId       INT IDENTITY(1,1) CONSTRAINT PK_users PRIMARY KEY,
    roleId       INT NOT NULL CONSTRAINT FK_users_role   FOREIGN KEY REFERENCES dbo.roles(roleId),
    branchId     INT NOT NULL CONSTRAINT FK_users_branch FOREIGN KEY REFERENCES dbo.branches(branchId),
    fullName     NVARCHAR(100) NOT NULL,
    username     NVARCHAR(50)  NOT NULL CONSTRAINT UQ_users_username UNIQUE,
    passwordHash VARBINARY(64) NOT NULL,
    passwordSalt VARBINARY(32) NOT NULL,
    email        NVARCHAR(100) NOT NULL CONSTRAINT UQ_users_email UNIQUE,
    isActive     BIT NOT NULL CONSTRAINT DF_users_active DEFAULT 1,
    createdAt    DATETIME2 NOT NULL CONSTRAINT DF_users_created DEFAULT SYSDATETIME()
);

CREATE TABLE dbo.loginSessions (
    sessionId         BIGINT IDENTITY(1,1) CONSTRAINT PK_loginSessions PRIMARY KEY,
    userId            INT NULL CONSTRAINT FK_login_user FOREIGN KEY REFERENCES dbo.users(userId),
    attemptedUsername NVARCHAR(50)  NULL,
    loginTime         DATETIME2 NOT NULL CONSTRAINT DF_login_time DEFAULT SYSDATETIME(),
    logoutTime        DATETIME2 NULL,
    ipAddress         NVARCHAR(45)  NULL,
    deviceInfo        NVARCHAR(200) NULL,
    status            NVARCHAR(10)  NOT NULL
        CONSTRAINT CK_login_status CHECK (status IN ('Active','LoggedOut','Expired','Failed'))
);

CREATE TABLE dbo.carModels (
    modelId   INT IDENTITY(1,1) CONSTRAINT PK_carModels PRIMARY KEY,
    makeName  NVARCHAR(50) NOT NULL,
    modelName NVARCHAR(50) NOT NULL,
    bodyType  NVARCHAR(30) NOT NULL,
    CONSTRAINT UQ_carModels_make_model UNIQUE (makeName, modelName)
);

CREATE TABLE dbo.variants (
    variantId    INT IDENTITY(1,1) CONSTRAINT PK_variants PRIMARY KEY,
    modelId      INT NOT NULL CONSTRAINT FK_variants_model FOREIGN KEY REFERENCES dbo.carModels(modelId),
    variantName  NVARCHAR(60) NOT NULL,
    engineType   NVARCHAR(40) NULL,
    transmission NVARCHAR(10) NOT NULL
        CONSTRAINT CK_variants_trans CHECK (transmission IN ('Manual','Automatic','CVT','DCT')),
    basePrice    DECIMAL(12,2) NOT NULL CONSTRAINT CK_variants_price CHECK (basePrice > 0)
);

CREATE TABLE dbo.warehouses (
    warehouseId   INT IDENTITY(1,1) CONSTRAINT PK_warehouses PRIMARY KEY,
    branchId      INT NOT NULL CONSTRAINT FK_wh_branch FOREIGN KEY REFERENCES dbo.branches(branchId),
    warehouseName NVARCHAR(100) NOT NULL,
    city          NVARCHAR(60)  NOT NULL,
    address       NVARCHAR(200) NOT NULL
);

CREATE TABLE dbo.vehicles (
    vehicleId        INT IDENTITY(1,1) CONSTRAINT PK_vehicles PRIMARY KEY,
    variantId        INT NOT NULL CONSTRAINT FK_veh_variant FOREIGN KEY REFERENCES dbo.variants(variantId),
    branchId         INT NOT NULL CONSTRAINT FK_veh_branch  FOREIGN KEY REFERENCES dbo.branches(branchId),
    warehouseId      INT NULL     CONSTRAINT FK_veh_wh      FOREIGN KEY REFERENCES dbo.warehouses(warehouseId),
    vin              NVARCHAR(17) NOT NULL CONSTRAINT UQ_veh_vin UNIQUE,
    colour           NVARCHAR(30) NOT NULL,
    vehicleCondition NVARCHAR(10) NOT NULL
        CONSTRAINT CK_veh_cond CHECK (vehicleCondition IN ('New','Used','TradeIn')),
    status           NVARCHAR(10) NOT NULL CONSTRAINT DF_veh_status DEFAULT 'Available'
        CONSTRAINT CK_veh_status CHECK (status IN ('Available','Reserved','InTransit','Sold','Delivered')),
    purchaseCost     DECIMAL(12,2) NOT NULL CONSTRAINT CK_veh_cost  CHECK (purchaseCost >= 0),
    sellingPrice     DECIMAL(12,2) NOT NULL CONSTRAINT CK_veh_price CHECK (sellingPrice >= 0),
    mfgYear          SMALLINT NOT NULL CONSTRAINT CK_veh_year CHECK (mfgYear >= 1980),
    mileage          INT NOT NULL CONSTRAINT DF_veh_mileage DEFAULT 0 CONSTRAINT CK_veh_mileage CHECK (mileage >= 0),
    arrivalDate      DATE NOT NULL
);

CREATE TABLE dbo.stockItems (
    itemId    INT IDENTITY(1,1) CONSTRAINT PK_stockItems PRIMARY KEY,
    itemType  NVARCHAR(10)  NOT NULL CONSTRAINT CK_stock_type CHECK (itemType IN ('Part','Accessory')),
    itemName  NVARCHAR(100) NOT NULL,
    sku       NVARCHAR(30)  NOT NULL CONSTRAINT UQ_stock_sku UNIQUE,
    unitCost  DECIMAL(12,2) NOT NULL CONSTRAINT CK_stock_cost  CHECK (unitCost  >= 0),
    unitPrice DECIMAL(12,2) NOT NULL CONSTRAINT CK_stock_price CHECK (unitPrice >= 0)
);

CREATE TABLE dbo.branchStock (
    branchId       INT NOT NULL CONSTRAINT FK_bstock_branch FOREIGN KEY REFERENCES dbo.branches(branchId),
    itemId         INT NOT NULL CONSTRAINT FK_bstock_item   FOREIGN KEY REFERENCES dbo.stockItems(itemId),
    quantityOnHand INT NOT NULL CONSTRAINT DF_bstock_qty DEFAULT 0 CONSTRAINT CK_bstock_qty CHECK (quantityOnHand >= 0),
    reorderLevel   INT NOT NULL CONSTRAINT DF_bstock_ro  DEFAULT 5 CONSTRAINT CK_bstock_ro  CHECK (reorderLevel >= 0),
    CONSTRAINT PK_branchStock PRIMARY KEY (branchId, itemId)
);

CREATE TABLE dbo.warehouseStock (
    warehouseId    INT NOT NULL CONSTRAINT FK_wstock_wh   FOREIGN KEY REFERENCES dbo.warehouses(warehouseId),
    itemId         INT NOT NULL CONSTRAINT FK_wstock_item FOREIGN KEY REFERENCES dbo.stockItems(itemId),
    quantityOnHand INT NOT NULL CONSTRAINT DF_wstock_qty DEFAULT 0 CONSTRAINT CK_wstock_qty CHECK (quantityOnHand >= 0),
    reorderLevel   INT NOT NULL CONSTRAINT DF_wstock_ro  DEFAULT 5 CONSTRAINT CK_wstock_ro  CHECK (reorderLevel >= 0),
    CONSTRAINT PK_warehouseStock PRIMARY KEY (warehouseId, itemId)
);

CREATE TABLE dbo.variantThresholds (
    branchId  INT NOT NULL CONSTRAINT FK_vthr_branch  FOREIGN KEY REFERENCES dbo.branches(branchId),
    variantId INT NOT NULL CONSTRAINT FK_vthr_variant FOREIGN KEY REFERENCES dbo.variants(variantId),
    minQty    INT NOT NULL CONSTRAINT DF_vthr_min DEFAULT 2 CONSTRAINT CK_vthr_min CHECK (minQty >= 0),
    CONSTRAINT PK_variantThresholds PRIMARY KEY (branchId, variantId)
);

CREATE TABLE dbo.inventoryAlerts (
    alertId      INT IDENTITY(1,1) CONSTRAINT PK_alerts PRIMARY KEY,
    branchId     INT NOT NULL CONSTRAINT FK_alert_branch  FOREIGN KEY REFERENCES dbo.branches(branchId),
    itemId       INT NULL     CONSTRAINT FK_alert_item    FOREIGN KEY REFERENCES dbo.stockItems(itemId),
    variantId    INT NULL     CONSTRAINT FK_alert_variant FOREIGN KEY REFERENCES dbo.variants(variantId),
    currentQty   INT NOT NULL,
    thresholdQty INT NOT NULL,
    createdAt    DATETIME2 NOT NULL CONSTRAINT DF_alert_created DEFAULT SYSDATETIME(),
    isResolved   BIT NOT NULL CONSTRAINT DF_alert_resolved DEFAULT 0,
    CONSTRAINT CK_alert_one_target CHECK (
        (itemId IS NOT NULL AND variantId IS NULL) OR (itemId IS NULL AND variantId IS NOT NULL))
);

CREATE TABLE dbo.approvalRequests (
    approvalId     INT IDENTITY(1,1) CONSTRAINT PK_approvalReq PRIMARY KEY,
    requestedBy    INT NOT NULL CONSTRAINT FK_appr_user FOREIGN KEY REFERENCES dbo.users(userId),
    requiredRoleId INT NOT NULL CONSTRAINT FK_appr_role FOREIGN KEY REFERENCES dbo.roles(roleId),
    requestType    NVARCHAR(12) NOT NULL
        CONSTRAINT CK_appr_type CHECK (requestType IN ('Discount','Transfer','Refund','Procurement')),
    amount         DECIMAL(12,2) NULL,
    status         NVARCHAR(10) NOT NULL CONSTRAINT DF_appr_status DEFAULT 'Pending'
        CONSTRAINT CK_appr_status CHECK (status IN ('Pending','Approved','Rejected','Executed')),
    remarks        NVARCHAR(300) NULL,
    requestedAt    DATETIME2 NOT NULL CONSTRAINT DF_appr_at DEFAULT SYSDATETIME()
);

CREATE TABLE dbo.approvalHistory (
    historyId  INT IDENTITY(1,1) CONSTRAINT PK_apprHist PRIMARY KEY,
    approvalId INT NOT NULL CONSTRAINT FK_apprh_req  FOREIGN KEY REFERENCES dbo.approvalRequests(approvalId),
    decidedBy  INT NOT NULL CONSTRAINT FK_apprh_user FOREIGN KEY REFERENCES dbo.users(userId),
    decision   NVARCHAR(10) NOT NULL CONSTRAINT CK_apprh_dec CHECK (decision IN ('Approved','Rejected')),
    comments   NVARCHAR(300) NULL,
    decidedAt  DATETIME2 NOT NULL CONSTRAINT DF_apprh_at DEFAULT SYSDATETIME()
);

CREATE TABLE dbo.customers (
    customerId INT IDENTITY(1,1) CONSTRAINT PK_customers PRIMARY KEY,
    fullName   NVARCHAR(100) NOT NULL,

    cnic       NVARCHAR(15)  NOT NULL CONSTRAINT UQ_cust_cnic UNIQUE,
    phone      NVARCHAR(20)  MASKED WITH (FUNCTION = 'partial(0,"xxxx-xxx",4)') NOT NULL,
    email      NVARCHAR(100) NULL,
    address    NVARCHAR(200) NULL
);

CREATE TABLE dbo.consultants (
    consultantId       INT IDENTITY(1,1) CONSTRAINT PK_consultants PRIMARY KEY,
    userId             INT NOT NULL CONSTRAINT UQ_cons_user UNIQUE
                       CONSTRAINT FK_cons_user FOREIGN KEY REFERENCES dbo.users(userId),
    branchId           INT NOT NULL CONSTRAINT FK_cons_branch FOREIGN KEY REFERENCES dbo.branches(branchId),
    specialization     NVARCHAR(15) NOT NULL
        CONSTRAINT CK_cons_spec CHECK (specialization IN ('NewCars','UsedCars','Commercial','Financing')),
    availabilityStatus NVARCHAR(10) NOT NULL CONSTRAINT DF_cons_avail DEFAULT 'Available'
        CONSTRAINT CK_cons_avail CHECK (availabilityStatus IN ('Available','Assigned','Busy','Completed')),
    discountLimit      DECIMAL(5,2) NOT NULL CONSTRAINT DF_cons_disc DEFAULT 0
        CONSTRAINT CK_cons_disc CHECK (discountLimit BETWEEN 0 AND 100)
);

CREATE TABLE dbo.inquiries (
    inquiryId   INT IDENTITY(1,1) CONSTRAINT PK_inquiries PRIMARY KEY,
    customerId  INT NOT NULL CONSTRAINT FK_inq_cust    FOREIGN KEY REFERENCES dbo.customers(customerId),
    branchId    INT NOT NULL CONSTRAINT FK_inq_branch  FOREIGN KEY REFERENCES dbo.branches(branchId),
    variantId   INT NULL     CONSTRAINT FK_inq_variant FOREIGN KEY REFERENCES dbo.variants(variantId),
    inquiryType NVARCHAR(20) NOT NULL
        CONSTRAINT CK_inq_type CHECK (inquiryType IN ('TestDrive','Purchase','TradeIn','ServiceAppointment')),
    source      NVARCHAR(12) NOT NULL CONSTRAINT DF_inq_source DEFAULT 'Website'
        CONSTRAINT CK_inq_source CHECK (source IN ('Website','MobileApp','CallCentre','WalkIn')),
    status      NVARCHAR(15) NOT NULL CONSTRAINT DF_inq_status DEFAULT 'New'
        CONSTRAINT CK_inq_status CHECK (status IN ('New','Contacted','TestDrive','Negotiation','Booked','Delivered','Lost')),
    priority    NVARCHAR(10) NOT NULL CONSTRAINT DF_inq_prio DEFAULT 'Normal'
        CONSTRAINT CK_inq_prio CHECK (priority IN ('Hot','High','Normal','Low')),
    inquiryTime DATETIME2 NOT NULL CONSTRAINT DF_inq_time DEFAULT SYSDATETIME()
);

CREATE TABLE dbo.inquiryStatusHistory (
    historyId  BIGINT IDENTITY(1,1) CONSTRAINT PK_inqHist PRIMARY KEY,
    inquiryId  INT NOT NULL CONSTRAINT FK_inqh_inq  FOREIGN KEY REFERENCES dbo.inquiries(inquiryId),
    changedBy  INT NULL     CONSTRAINT FK_inqh_user FOREIGN KEY REFERENCES dbo.users(userId),
    oldStatus  NVARCHAR(15) NULL,
    newStatus  NVARCHAR(15) NOT NULL,
    changedAt  DATETIME2 NOT NULL CONSTRAINT DF_inqh_at DEFAULT SYSDATETIME()
);

CREATE TABLE dbo.testDrives (
    testDriveId INT IDENTITY(1,1) CONSTRAINT PK_testDrives PRIMARY KEY,
    inquiryId   INT NOT NULL CONSTRAINT FK_td_inq FOREIGN KEY REFERENCES dbo.inquiries(inquiryId),
    vehicleId   INT NOT NULL CONSTRAINT FK_td_veh FOREIGN KEY REFERENCES dbo.vehicles(vehicleId),
    scheduledAt DATETIME2 NOT NULL,
    outcome     NVARCHAR(12) NOT NULL CONSTRAINT DF_td_outcome DEFAULT 'Scheduled'
        CONSTRAINT CK_td_outcome CHECK (outcome IN ('Scheduled','Completed','NoShow','Cancelled'))
);

CREATE TABLE dbo.consultantAssignments (
    assignmentId INT IDENTITY(1,1) CONSTRAINT PK_assign PRIMARY KEY,
    inquiryId    INT NOT NULL CONSTRAINT FK_asg_inq  FOREIGN KEY REFERENCES dbo.inquiries(inquiryId),
    consultantId INT NOT NULL CONSTRAINT FK_asg_cons FOREIGN KEY REFERENCES dbo.consultants(consultantId),
    assignedAt   DATETIME2 NOT NULL CONSTRAINT DF_asg_at DEFAULT SYSDATETIME(),
    completedAt  DATETIME2 NULL,
    status       NVARCHAR(12) NOT NULL
        CONSTRAINT CK_asg_status CHECK (status IN ('Assigned','InProgress','Completed','Reassigned'))
);

CREATE TABLE dbo.consultantActivities (
    activityId   BIGINT IDENTITY(1,1) CONSTRAINT PK_activities PRIMARY KEY,
    consultantId INT NOT NULL CONSTRAINT FK_act_cons FOREIGN KEY REFERENCES dbo.consultants(consultantId),
    inquiryId    INT NULL     CONSTRAINT FK_act_inq  FOREIGN KEY REFERENCES dbo.inquiries(inquiryId),
    activityType NVARCHAR(15) NOT NULL
        CONSTRAINT CK_act_type CHECK (activityType IN ('Call','Meeting','TestDrive','FollowUp','Sale')),
    activityTime DATETIME2 NOT NULL CONSTRAINT DF_act_time DEFAULT SYSDATETIME(),
    outcome      NVARCHAR(100) NULL,
    notes        NVARCHAR(500) NULL
);

CREATE TABLE dbo.bookings (
    bookingId      INT IDENTITY(1,1) CONSTRAINT PK_bookings PRIMARY KEY,
    inquiryId      INT NOT NULL CONSTRAINT FK_book_inq  FOREIGN KEY REFERENCES dbo.inquiries(inquiryId),
    customerId     INT NOT NULL CONSTRAINT FK_book_cust FOREIGN KEY REFERENCES dbo.customers(customerId),
    vehicleId      INT NOT NULL CONSTRAINT FK_book_veh  FOREIGN KEY REFERENCES dbo.vehicles(vehicleId),
    consultantId   INT NOT NULL CONSTRAINT FK_book_cons FOREIGN KEY REFERENCES dbo.consultants(consultantId),
    approvalId     INT NULL     CONSTRAINT FK_book_appr FOREIGN KEY REFERENCES dbo.approvalRequests(approvalId),
    bookingDate    DATETIME2 NOT NULL CONSTRAINT DF_book_date DEFAULT SYSDATETIME(),
    advanceAmount  DECIMAL(12,2) NOT NULL CONSTRAINT DF_book_adv  DEFAULT 0 CONSTRAINT CK_book_adv  CHECK (advanceAmount  >= 0),
    discountAmount DECIMAL(12,2) NOT NULL CONSTRAINT DF_book_disc DEFAULT 0 CONSTRAINT CK_book_disc CHECK (discountAmount >= 0),
    status         NVARCHAR(10) NOT NULL CONSTRAINT DF_book_status DEFAULT 'Pending'
        CONSTRAINT CK_book_status CHECK (status IN ('Pending','Confirmed','Cancelled','Delivered'))
);

CREATE TABLE dbo.deliveries (
    deliveryId    INT IDENTITY(1,1) CONSTRAINT PK_deliveries PRIMARY KEY,
    bookingId     INT NOT NULL CONSTRAINT UQ_deliv_booking UNIQUE
                  CONSTRAINT FK_deliv_book FOREIGN KEY REFERENCES dbo.bookings(bookingId),
    vehicleId     INT NOT NULL CONSTRAINT FK_deliv_veh  FOREIGN KEY REFERENCES dbo.vehicles(vehicleId),
    handedOverBy  INT NOT NULL CONSTRAINT FK_deliv_user FOREIGN KEY REFERENCES dbo.users(userId),
    scheduledDate DATE NOT NULL,
    deliveredAt   DATETIME2 NULL,
    status        NVARCHAR(10) NOT NULL CONSTRAINT DF_deliv_status DEFAULT 'Scheduled'
        CONSTRAINT CK_deliv_status CHECK (status IN ('Scheduled','Delivered','Cancelled')),
    handoverNotes NVARCHAR(300) NULL
);

CREATE TABLE dbo.vehicleTransfers (
    transferId   INT IDENTITY(1,1) CONSTRAINT PK_vtransfers PRIMARY KEY,
    vehicleId    INT NOT NULL CONSTRAINT FK_vt_veh  FOREIGN KEY REFERENCES dbo.vehicles(vehicleId),
    fromBranchId INT NOT NULL CONSTRAINT FK_vt_from FOREIGN KEY REFERENCES dbo.branches(branchId),
    toBranchId   INT NOT NULL CONSTRAINT FK_vt_to   FOREIGN KEY REFERENCES dbo.branches(branchId),
    requestedBy  INT NOT NULL CONSTRAINT FK_vt_user FOREIGN KEY REFERENCES dbo.users(userId),
    approvalId   INT NOT NULL CONSTRAINT FK_vt_appr FOREIGN KEY REFERENCES dbo.approvalRequests(approvalId),
    status       NVARCHAR(10) NOT NULL CONSTRAINT DF_vt_status DEFAULT 'Pending'
        CONSTRAINT CK_vt_status CHECK (status IN ('Pending','Approved','InTransit','Completed','Rejected')),
    requestedAt  DATETIME2 NOT NULL CONSTRAINT DF_vt_req DEFAULT SYSDATETIME(),
    completedAt  DATETIME2 NULL,
    CONSTRAINT CK_vt_branches CHECK (toBranchId <> fromBranchId)
);

CREATE TABLE dbo.stockTransfers (
    transferId   INT IDENTITY(1,1) CONSTRAINT PK_stransfers PRIMARY KEY,
    itemId       INT NOT NULL CONSTRAINT FK_st_item FOREIGN KEY REFERENCES dbo.stockItems(itemId),
    fromBranchId INT NOT NULL CONSTRAINT FK_st_from FOREIGN KEY REFERENCES dbo.branches(branchId),
    toBranchId   INT NOT NULL CONSTRAINT FK_st_to   FOREIGN KEY REFERENCES dbo.branches(branchId),
    quantity     INT NOT NULL CONSTRAINT CK_st_qty CHECK (quantity > 0),
    requestedBy  INT NOT NULL CONSTRAINT FK_st_user FOREIGN KEY REFERENCES dbo.users(userId),
    approvalId   INT NOT NULL CONSTRAINT FK_st_appr FOREIGN KEY REFERENCES dbo.approvalRequests(approvalId),
    status       NVARCHAR(10) NOT NULL CONSTRAINT DF_st_status DEFAULT 'Pending'
        CONSTRAINT CK_st_status CHECK (status IN ('Pending','Approved','InTransit','Completed','Rejected')),
    requestedAt  DATETIME2 NOT NULL CONSTRAINT DF_st_req DEFAULT SYSDATETIME(),
    completedAt  DATETIME2 NULL,
    CONSTRAINT CK_st_branches CHECK (toBranchId <> fromBranchId)
);

CREATE TABLE dbo.serviceBays (
    bayId     INT IDENTITY(1,1) CONSTRAINT PK_bays PRIMARY KEY,
    branchId  INT NOT NULL CONSTRAINT FK_bay_branch FOREIGN KEY REFERENCES dbo.branches(branchId),
    bayNumber INT NOT NULL,
    bayType   NVARCHAR(10) NOT NULL
        CONSTRAINT CK_bay_type CHECK (bayType IN ('General','Warranty','Express','Bodywork')),
    status    NVARCHAR(12) NOT NULL CONSTRAINT DF_bay_status DEFAULT 'Free'
        CONSTRAINT CK_bay_status CHECK (status IN ('Free','Occupied','Maintenance')),
    CONSTRAINT UQ_bay_branch_no UNIQUE (branchId, bayNumber)
);

CREATE TABLE dbo.serviceJobs (
    jobId       INT IDENTITY(1,1) CONSTRAINT PK_jobs PRIMARY KEY,
    branchId    INT NOT NULL CONSTRAINT FK_job_branch FOREIGN KEY REFERENCES dbo.branches(branchId),
    bayId       INT NULL     CONSTRAINT FK_job_bay    FOREIGN KEY REFERENCES dbo.serviceBays(bayId),
    vehicleId   INT NOT NULL CONSTRAINT FK_job_veh    FOREIGN KEY REFERENCES dbo.vehicles(vehicleId),
    customerId  INT NOT NULL CONSTRAINT FK_job_cust   FOREIGN KEY REFERENCES dbo.customers(customerId),
    inquiryId   INT NULL     CONSTRAINT FK_job_inq    FOREIGN KEY REFERENCES dbo.inquiries(inquiryId),
    jobType     NVARCHAR(10) NOT NULL CONSTRAINT CK_job_type CHECK (jobType IN ('Regular','Warranty','Repair')),
    priority    NVARCHAR(10) NOT NULL CONSTRAINT DF_job_prio DEFAULT 'Normal'
        CONSTRAINT CK_job_prio CHECK (priority IN ('Urgent','High','Normal')),
    status      NVARCHAR(12) NOT NULL CONSTRAINT DF_job_status DEFAULT 'Open'
        CONSTRAINT CK_job_status CHECK (status IN ('Open','InProgress','Completed','Cancelled')),
    openedAt    DATETIME2 NOT NULL CONSTRAINT DF_job_opened DEFAULT SYSDATETIME(),
    dueAt       DATETIME2 NOT NULL,
    completedAt DATETIME2 NULL
);

CREATE TABLE dbo.jobEscalations (
    escalationId INT IDENTITY(1,1) CONSTRAINT PK_escal PRIMARY KEY,
    jobId        INT NOT NULL CONSTRAINT FK_esc_job  FOREIGN KEY REFERENCES dbo.serviceJobs(jobId),
    escalatedTo  INT NOT NULL CONSTRAINT FK_esc_user FOREIGN KEY REFERENCES dbo.users(userId),
    reason       NVARCHAR(200) NOT NULL,
    escalatedAt  DATETIME2 NOT NULL CONSTRAINT DF_esc_at DEFAULT SYSDATETIME(),
    resolvedAt   DATETIME2 NULL
);

CREATE TABLE dbo.jobParts (
    jobId       INT NOT NULL CONSTRAINT FK_jp_job  FOREIGN KEY REFERENCES dbo.serviceJobs(jobId),
    itemId      INT NOT NULL CONSTRAINT FK_jp_item FOREIGN KEY REFERENCES dbo.stockItems(itemId),
    qtyIssued   INT NOT NULL CONSTRAINT CK_jp_issued CHECK (qtyIssued >= 0),
    qtyConsumed INT NOT NULL CONSTRAINT DF_jp_cons DEFAULT 0 CONSTRAINT CK_jp_cons CHECK (qtyConsumed >= 0),
    CONSTRAINT PK_jobParts PRIMARY KEY (jobId, itemId),
    CONSTRAINT CK_jp_cons_le_issued CHECK (qtyConsumed <= qtyIssued)
);

CREATE TABLE dbo.invoices (
    invoiceId   INT IDENTITY(1,1) CONSTRAINT PK_invoices PRIMARY KEY,
    customerId  INT NOT NULL CONSTRAINT FK_inv_cust FOREIGN KEY REFERENCES dbo.customers(customerId),
    bookingId   INT NULL     CONSTRAINT FK_inv_book FOREIGN KEY REFERENCES dbo.bookings(bookingId),
    jobId       INT NULL     CONSTRAINT FK_inv_job  FOREIGN KEY REFERENCES dbo.serviceJobs(jobId),
    createdBy   INT NOT NULL CONSTRAINT FK_inv_user FOREIGN KEY REFERENCES dbo.users(userId),
    invoiceType NVARCHAR(10) NOT NULL CONSTRAINT CK_inv_type CHECK (invoiceType IN ('Sale','Service')),
    totalAmount DECIMAL(12,2) NOT NULL CONSTRAINT CK_inv_total CHECK (totalAmount >= 0),
    status      NVARCHAR(10) NOT NULL CONSTRAINT DF_inv_status DEFAULT 'Unpaid'
        CONSTRAINT CK_inv_status CHECK (status IN ('Unpaid','Partial','Paid','Cancelled')),
    issuedAt    DATETIME2 NOT NULL CONSTRAINT DF_inv_issued DEFAULT SYSDATETIME(),
    CONSTRAINT CK_inv_one_source CHECK (
        (bookingId IS NOT NULL AND jobId IS NULL) OR (bookingId IS NULL AND jobId IS NOT NULL))
);

CREATE TABLE dbo.invoiceItems (
    invoiceItemId INT IDENTITY(1,1) CONSTRAINT PK_invItems PRIMARY KEY,
    invoiceId     INT NOT NULL CONSTRAINT FK_ii_inv  FOREIGN KEY REFERENCES dbo.invoices(invoiceId),
    vehicleId     INT NULL     CONSTRAINT FK_ii_veh  FOREIGN KEY REFERENCES dbo.vehicles(vehicleId),
    itemId        INT NULL     CONSTRAINT FK_ii_item FOREIGN KEY REFERENCES dbo.stockItems(itemId),
    description   NVARCHAR(200) NOT NULL,
    quantity      INT NOT NULL CONSTRAINT CK_ii_qty   CHECK (quantity > 0),
    unitPrice     DECIMAL(12,2) NOT NULL CONSTRAINT CK_ii_price CHECK (unitPrice >= 0),
    lineTotal     AS (CONVERT(DECIMAL(14,2), quantity) * unitPrice) PERSISTED
);

CREATE TABLE dbo.payments (
    paymentId   INT IDENTITY(1,1) CONSTRAINT PK_payments PRIMARY KEY,
    invoiceId   INT NULL CONSTRAINT FK_pay_inv  FOREIGN KEY REFERENCES dbo.invoices(invoiceId),
    bookingId   INT NULL CONSTRAINT FK_pay_book FOREIGN KEY REFERENCES dbo.bookings(bookingId),
    receivedBy  INT NOT NULL CONSTRAINT FK_pay_user FOREIGN KEY REFERENCES dbo.users(userId),
    paymentType NVARCHAR(12) NOT NULL
        CONSTRAINT CK_pay_type CHECK (paymentType IN ('Cash','BankLease','Installment','Advance')),
    amount      DECIMAL(12,2) NOT NULL CONSTRAINT CK_pay_amount CHECK (amount > 0),
    paidAt      DATETIME2 NOT NULL CONSTRAINT DF_pay_at DEFAULT SYSDATETIME(),
    CONSTRAINT CK_pay_has_target CHECK (invoiceId IS NOT NULL OR bookingId IS NOT NULL)
);

CREATE TABLE dbo.refunds (
    refundId    INT IDENTITY(1,1) CONSTRAINT PK_refunds PRIMARY KEY,
    paymentId   INT NOT NULL CONSTRAINT FK_ref_pay  FOREIGN KEY REFERENCES dbo.payments(paymentId),
    approvalId  INT NOT NULL CONSTRAINT FK_ref_appr FOREIGN KEY REFERENCES dbo.approvalRequests(approvalId),
    amount      DECIMAL(12,2) NOT NULL CONSTRAINT CK_ref_amount CHECK (amount > 0),
    reason      NVARCHAR(200) NULL,
    status      NVARCHAR(10) NOT NULL CONSTRAINT DF_ref_status DEFAULT 'Pending'
        CONSTRAINT CK_ref_status CHECK (status IN ('Pending','Approved','Rejected','Processed')),
    processedAt DATETIME2 NULL
);

CREATE TABLE dbo.financingDetails (
    financeId           INT IDENTITY(1,1) CONSTRAINT PK_financing PRIMARY KEY,
    bookingId           INT NOT NULL CONSTRAINT UQ_fin_booking UNIQUE
                        CONSTRAINT FK_fin_book FOREIGN KEY REFERENCES dbo.bookings(bookingId),
    financeType         NVARCHAR(10) NOT NULL CONSTRAINT CK_fin_type CHECK (financeType IN ('BankLease','Installment')),
    bankName            NVARCHAR(100) NULL,
    accountRefEncrypted VARBINARY(256) NULL,
    totalFinanced       DECIMAL(12,2) NOT NULL CONSTRAINT CK_fin_total   CHECK (totalFinanced > 0),
    installmentCount    INT NOT NULL CONSTRAINT CK_fin_count   CHECK (installmentCount > 0),
    monthlyAmount       DECIMAL(12,2) NOT NULL CONSTRAINT CK_fin_monthly CHECK (monthlyAmount > 0)
);

CREATE TABLE dbo.installmentSchedule (
    installmentId INT IDENTITY(1,1) CONSTRAINT PK_instSched PRIMARY KEY,
    financeId     INT NOT NULL CONSTRAINT FK_is_fin FOREIGN KEY REFERENCES dbo.financingDetails(financeId),
    paymentId     INT NULL     CONSTRAINT FK_is_pay FOREIGN KEY REFERENCES dbo.payments(paymentId),
    installmentNo INT NOT NULL CONSTRAINT CK_is_no  CHECK (installmentNo > 0),
    dueDate       DATE NOT NULL,
    amountDue     DECIMAL(12,2) NOT NULL CONSTRAINT CK_is_amt CHECK (amountDue > 0),
    status        NVARCHAR(8) NOT NULL CONSTRAINT DF_is_status DEFAULT 'Due'
        CONSTRAINT CK_is_status CHECK (status IN ('Due','Paid','Overdue')),
    CONSTRAINT UQ_is_fin_no UNIQUE (financeId, installmentNo)
);

CREATE TABLE dbo.tradeIns (
    tradeInId       INT IDENTITY(1,1) CONSTRAINT PK_tradeIns PRIMARY KEY,
    customerId      INT NOT NULL CONSTRAINT FK_ti_cust FOREIGN KEY REFERENCES dbo.customers(customerId),
    vehicleId       INT NOT NULL CONSTRAINT FK_ti_veh  FOREIGN KEY REFERENCES dbo.vehicles(vehicleId),
    bookingId       INT NULL     CONSTRAINT FK_ti_book FOREIGN KEY REFERENCES dbo.bookings(bookingId),
    valuedBy        INT NOT NULL CONSTRAINT FK_ti_user FOREIGN KEY REFERENCES dbo.users(userId),
    valuationAmount DECIMAL(12,2) NOT NULL CONSTRAINT CK_ti_amt CHECK (valuationAmount > 0),
    valuedAt        DATETIME2 NOT NULL CONSTRAINT DF_ti_at DEFAULT SYSDATETIME()
);

CREATE TABLE dbo.suppliers (
    supplierId   INT IDENTITY(1,1) CONSTRAINT PK_suppliers PRIMARY KEY,
    supplierName NVARCHAR(100) NOT NULL CONSTRAINT UQ_sup_name UNIQUE,
    supplierType NVARCHAR(12)  NOT NULL
        CONSTRAINT CK_sup_type CHECK (supplierType IN ('Vehicle','Parts','Accessory')),
    phone        NVARCHAR(20)  NULL,
    email        NVARCHAR(100) NULL,
    address      NVARCHAR(200) NULL
);

CREATE TABLE dbo.procurementOrders (
    orderId    INT IDENTITY(1,1) CONSTRAINT PK_procOrders PRIMARY KEY,
    branchId   INT NOT NULL CONSTRAINT FK_po_branch FOREIGN KEY REFERENCES dbo.branches(branchId),
    supplierId INT NOT NULL CONSTRAINT FK_po_sup    FOREIGN KEY REFERENCES dbo.suppliers(supplierId),
    createdBy  INT NOT NULL CONSTRAINT FK_po_user   FOREIGN KEY REFERENCES dbo.users(userId),
    approvalId INT NULL     CONSTRAINT FK_po_appr   FOREIGN KEY REFERENCES dbo.approvalRequests(approvalId),
    orderType  NVARCHAR(10) NOT NULL
        CONSTRAINT CK_po_type CHECK (orderType IN ('Vehicle','Parts','Accessory')),
    totalCost  DECIMAL(12,2) NOT NULL CONSTRAINT CK_po_total CHECK (totalCost >= 0),
    status     NVARCHAR(10) NOT NULL CONSTRAINT DF_po_status DEFAULT 'Draft'
        CONSTRAINT CK_po_status CHECK (status IN ('Draft','Pending','Ordered','Received','Cancelled')),
    orderedAt  DATETIME2 NOT NULL CONSTRAINT DF_po_at DEFAULT SYSDATETIME()
);

CREATE TABLE dbo.procurementOrderItems (
    orderItemId      INT IDENTITY(1,1) CONSTRAINT PK_poItems PRIMARY KEY,
    orderId          INT NOT NULL CONSTRAINT FK_poi_order   FOREIGN KEY REFERENCES dbo.procurementOrders(orderId),
    itemId           INT NULL     CONSTRAINT FK_poi_item    FOREIGN KEY REFERENCES dbo.stockItems(itemId),
    variantId        INT NULL     CONSTRAINT FK_poi_variant FOREIGN KEY REFERENCES dbo.variants(variantId),
    quantity         INT NOT NULL CONSTRAINT CK_poi_qty  CHECK (quantity > 0),
    unitCost         DECIMAL(12,2) NOT NULL CONSTRAINT CK_poi_cost CHECK (unitCost >= 0),
    receivedQuantity INT NOT NULL CONSTRAINT DF_poi_recv DEFAULT 0 CONSTRAINT CK_poi_recv CHECK (receivedQuantity >= 0),
    CONSTRAINT CK_poi_recv_le_qty CHECK (receivedQuantity <= quantity),
    CONSTRAINT CK_poi_one_target CHECK (
        (itemId IS NOT NULL AND variantId IS NULL) OR (itemId IS NULL AND variantId IS NOT NULL))
);

CREATE TABLE dbo.expenses (
    expenseId       INT IDENTITY(1,1) CONSTRAINT PK_expenses PRIMARY KEY,
    branchId        INT NOT NULL CONSTRAINT FK_exp_branch FOREIGN KEY REFERENCES dbo.branches(branchId),
    createdBy       INT NOT NULL CONSTRAINT FK_exp_user   FOREIGN KEY REFERENCES dbo.users(userId),
    orderId         INT NULL     CONSTRAINT FK_exp_order  FOREIGN KEY REFERENCES dbo.procurementOrders(orderId),
    jobId           INT NULL     CONSTRAINT FK_exp_job    FOREIGN KEY REFERENCES dbo.serviceJobs(jobId),
    expenseCategory NVARCHAR(15) NOT NULL
        CONSTRAINT CK_exp_cat CHECK (expenseCategory IN ('Procurement','Transport','Commission','Workshop','Other')),
    amount          DECIMAL(12,2) NOT NULL CONSTRAINT CK_exp_amount CHECK (amount > 0),
    expenseDate     DATE NOT NULL,
    description     NVARCHAR(200) NULL
);

CREATE TABLE dbo.staffCommissions (
    commissionId     INT IDENTITY(1,1) CONSTRAINT PK_commissions PRIMARY KEY,
    consultantId     INT NOT NULL CONSTRAINT FK_com_cons FOREIGN KEY REFERENCES dbo.consultants(consultantId),
    bookingId        INT NOT NULL CONSTRAINT FK_com_book FOREIGN KEY REFERENCES dbo.bookings(bookingId),
    expenseId        INT NULL     CONSTRAINT FK_com_exp  FOREIGN KEY REFERENCES dbo.expenses(expenseId),
    commissionRate   DECIMAL(5,2)  NOT NULL CONSTRAINT CK_com_rate CHECK (commissionRate BETWEEN 0 AND 100),
    commissionAmount DECIMAL(12,2) NOT NULL CONSTRAINT CK_com_amt  CHECK (commissionAmount >= 0),
    status           NVARCHAR(10) NOT NULL CONSTRAINT DF_com_status DEFAULT 'Pending'
        CONSTRAINT CK_com_status CHECK (status IN ('Pending','Approved','Paid')),
    earnedAt         DATETIME2 NOT NULL CONSTRAINT DF_com_at DEFAULT SYSDATETIME()
);

CREATE TABLE dbo.branchBudgets (
    budgetId        INT IDENTITY(1,1) CONSTRAINT PK_budgets PRIMARY KEY,
    branchId        INT NOT NULL CONSTRAINT FK_bud_branch FOREIGN KEY REFERENCES dbo.branches(branchId),
    fiscalYear      SMALLINT NOT NULL,
    budgetCategory  NVARCHAR(15) NOT NULL
        CONSTRAINT CK_bud_cat CHECK (budgetCategory IN ('Procurement','Transport','Commission','Workshop','Other')),
    allocatedAmount DECIMAL(12,2) NOT NULL CONSTRAINT CK_bud_amt CHECK (allocatedAmount >= 0),
    CONSTRAINT UQ_bud_branch_year_cat UNIQUE (branchId, fiscalYear, budgetCategory)
);

CREATE TABLE dbo.financialTransactions (
    transactionId   BIGINT IDENTITY(1,1) CONSTRAINT PK_fintrans PRIMARY KEY,
    branchId        INT NOT NULL CONSTRAINT FK_ft_branch FOREIGN KEY REFERENCES dbo.branches(branchId),
    createdBy       INT NULL     CONSTRAINT FK_ft_user   FOREIGN KEY REFERENCES dbo.users(userId),
    category        NVARCHAR(12) NOT NULL
        CONSTRAINT CK_ft_cat CHECK (category IN ('Sale','Expense','Procurement','Refund')),
    direction       NVARCHAR(3)  NOT NULL CONSTRAINT CK_ft_dir CHECK (direction IN ('In','Out')),
    amount          DECIMAL(12,2) NOT NULL CONSTRAINT CK_ft_amt CHECK (amount > 0),
    sourceTable     NVARCHAR(30) NOT NULL,
    sourceId        INT NOT NULL,
    transactionTime DATETIME2 NOT NULL CONSTRAINT DF_ft_time DEFAULT SYSDATETIME(),
    CONSTRAINT UQ_ft_source UNIQUE (sourceTable, sourceId)
);

CREATE TABLE dbo.auditLogs (
    auditId    BIGINT IDENTITY(1,1) CONSTRAINT PK_audit PRIMARY KEY,
    userId     INT NULL CONSTRAINT FK_audit_user FOREIGN KEY REFERENCES dbo.users(userId),
    actionType NVARCHAR(20)  NOT NULL,
    tableName  NVARCHAR(100) NOT NULL,
    recordId   NVARCHAR(50)  NULL,
    oldValue   NVARCHAR(MAX) NULL,
    newValue   NVARCHAR(MAX) NULL,
    actionTime DATETIME2 NOT NULL CONSTRAINT DF_audit_time DEFAULT SYSDATETIME(),
    ipAddress  NVARCHAR(45) NULL
);

CREATE TABLE dbo.transactionLogs (
    logId         BIGINT IDENTITY(1,1) CONSTRAINT PK_txlogs PRIMARY KEY,
    userId        INT NOT NULL CONSTRAINT FK_txlog_user FOREIGN KEY REFERENCES dbo.users(userId),
    operationName NVARCHAR(100) NOT NULL,
    status        NVARCHAR(10)  NOT NULL CONSTRAINT CK_txlog_status CHECK (status IN ('Committed','RolledBack','Failed')),
    errorMessage  NVARCHAR(500) NULL,
    loggedAt      DATETIME2 NOT NULL CONSTRAINT DF_txlog_at DEFAULT SYSDATETIME()
);
GO
