-- Data inserts and sample data for the Smart Car Showroom database.
INSERT INTO dbo.roles (roleName, description) VALUES
 (N'Administrator',     N'Full system access, user and role management'),
 (N'Sales Consultant',  N'Handles inquiries, test drives and bookings'),
 (N'Workshop Manager',  N'Manages service bays, jobs and escalations'),
 (N'Inventory Manager', N'Manages vehicles, parts, transfers and procurement'),
 (N'Finance Officer',   N'Handles payments, expenses, refunds and budgets');
GO

INSERT dbo.permissions (resourceName, actionType)
SELECT r.n, a.a
FROM (VALUES ('customers'),('inquiries'),('testDrives'),('bookings'),('deliveries'),('consultants'),
             ('consultantAssignments'),('tradeIns'),('vehicles'),('stockItems'),('branchStock'),
             ('vehicleTransfers'),('stockTransfers'),('serviceBays'),('serviceJobs'),('jobParts'),
             ('jobEscalations'),('invoices'),('payments'),('refunds'),('financingDetails'),('expenses'),
             ('branchBudgets'),('staffCommissions'),('procurementOrders'),('suppliers'),
             ('approvalRequests'),('users'),('auditLogs'),('financialTransactions')) r(n)
CROSS JOIN (VALUES ('Create'),('Read'),('Update'),('Delete')) a(a)
WHERE NOT EXISTS (SELECT 1 FROM dbo.permissions p WHERE p.resourceName = r.n AND p.actionType = a.a);
GO

DECLARE @m TABLE (roleName NVARCHAR(50), resourceName NVARCHAR(100), acts VARCHAR(4));
INSERT @m VALUES

 (N'Administrator','customers','CRUD'),(N'Administrator','inquiries','CRUD'),(N'Administrator','testDrives','CRUD'),
 (N'Administrator','bookings','CRUD'),(N'Administrator','deliveries','CRUD'),(N'Administrator','consultants','CRUD'),
 (N'Administrator','consultantAssignments','CRUD'),(N'Administrator','tradeIns','CRUD'),(N'Administrator','vehicles','CRUD'),
 (N'Administrator','stockItems','CRUD'),(N'Administrator','branchStock','CRUD'),(N'Administrator','vehicleTransfers','CRUD'),
 (N'Administrator','stockTransfers','CRUD'),(N'Administrator','serviceBays','CRUD'),(N'Administrator','serviceJobs','CRUD'),
 (N'Administrator','jobParts','CRUD'),(N'Administrator','jobEscalations','CRUD'),(N'Administrator','invoices','CRUD'),
 (N'Administrator','payments','CR'),(N'Administrator','refunds','CRU'),(N'Administrator','financingDetails','CRUD'),
 (N'Administrator','expenses','CRUD'),(N'Administrator','branchBudgets','CRUD'),(N'Administrator','staffCommissions','CRUD'),
 (N'Administrator','procurementOrders','CRUD'),(N'Administrator','suppliers','CRUD'),(N'Administrator','approvalRequests','CRU'),
 (N'Administrator','users','CRUD'),(N'Administrator','auditLogs','R'),(N'Administrator','financialTransactions','R'),

 (N'Sales Consultant','customers','CRU'),(N'Sales Consultant','inquiries','CRU'),(N'Sales Consultant','testDrives','CRU'),
 (N'Sales Consultant','bookings','CRU'),(N'Sales Consultant','deliveries','CRU'),(N'Sales Consultant','consultants','R'),
 (N'Sales Consultant','consultantAssignments','RU'),(N'Sales Consultant','tradeIns','CR'),(N'Sales Consultant','vehicles','R'),
 (N'Sales Consultant','stockItems','R'),(N'Sales Consultant','branchStock','R'),(N'Sales Consultant','invoices','R'),
 (N'Sales Consultant','payments','R'),(N'Sales Consultant','financingDetails','CR'),(N'Sales Consultant','approvalRequests','CR'),
 (N'Sales Consultant','staffCommissions','R'),

 (N'Workshop Manager','customers','R'),(N'Workshop Manager','vehicles','R'),(N'Workshop Manager','stockItems','R'),
 (N'Workshop Manager','branchStock','R'),(N'Workshop Manager','serviceBays','CRU'),(N'Workshop Manager','serviceJobs','CRU'),
 (N'Workshop Manager','jobParts','CRU'),(N'Workshop Manager','jobEscalations','CRU'),(N'Workshop Manager','invoices','R'),
 (N'Workshop Manager','approvalRequests','R'),(N'Workshop Manager','expenses','CR'),

 (N'Inventory Manager','vehicles','CRU'),(N'Inventory Manager','stockItems','CRU'),(N'Inventory Manager','branchStock','CRU'),
 (N'Inventory Manager','vehicleTransfers','CRU'),(N'Inventory Manager','stockTransfers','CRU'),
 (N'Inventory Manager','procurementOrders','CRU'),(N'Inventory Manager','suppliers','CRUD'),
 (N'Inventory Manager','approvalRequests','CRU'),(N'Inventory Manager','tradeIns','R'),(N'Inventory Manager','bookings','R'),

 (N'Finance Officer','invoices','CRU'),(N'Finance Officer','payments','CR'),(N'Finance Officer','refunds','CRU'),
 (N'Finance Officer','financingDetails','CRU'),(N'Finance Officer','expenses','CRU'),(N'Finance Officer','branchBudgets','CRU'),
 (N'Finance Officer','staffCommissions','CRU'),(N'Finance Officer','procurementOrders','RU'),
 (N'Finance Officer','approvalRequests','RU'),(N'Finance Officer','bookings','R'),(N'Finance Officer','customers','R'),
 (N'Finance Officer','vehicles','R'),(N'Finance Officer','financialTransactions','R'),(N'Finance Officer','tradeIns','R'),
 (N'Finance Officer','suppliers','R');

INSERT dbo.rolePermissions (roleId, permissionId)
SELECT ro.roleId, pe.permissionId
FROM @m m
JOIN dbo.roles ro ON ro.roleName = m.roleName
CROSS APPLY (VALUES ('C','Create'),('R','Read'),('U','Update'),('D','Delete')) x(ch, act)
JOIN dbo.permissions pe ON pe.resourceName = m.resourceName AND pe.actionType = x.act
WHERE CHARINDEX(x.ch, m.acts) > 0
  AND NOT EXISTS (SELECT 1 FROM dbo.rolePermissions rp WHERE rp.roleId = ro.roleId AND rp.permissionId = pe.permissionId);
GO

INSERT dbo.rolePermissions (roleId, permissionId)
SELECT ro.roleId, pe.permissionId
FROM dbo.roles ro JOIN dbo.permissions pe ON pe.resourceName = N'consultantAssignments' AND pe.actionType = 'Update'
WHERE ro.roleName = N'Sales Consultant'
  AND NOT EXISTS (SELECT 1 FROM dbo.rolePermissions x WHERE x.roleId = ro.roleId AND x.permissionId = pe.permissionId);
GO

GO

USE CarShowroomDB;
GO
SET NOCOUNT ON; SET QUOTED_IDENTIFIER ON;

IF EXISTS (SELECT 1 FROM dbo.branches) THROW 50000, 'Reference data already loaded (branches is not empty).', 1;

INSERT dbo.branches (branchName, city, address, phone) VALUES
 (N'Islamabad Showroom',  N'Islamabad',  N'Jinnah Avenue, Blue Area',     N'051-1110001'),
 (N'Rawalpindi Showroom', N'Rawalpindi', N'Murree Road, Saddar',          N'051-1110002'),
 (N'Lahore Showroom',     N'Lahore',     N'Main Boulevard, Gulberg',      N'042-1110003'),
 (N'Karachi Showroom',    N'Karachi',    N'Shahrah-e-Faisal',             N'021-1110004'),
 (N'Peshawar Showroom',   N'Peshawar',   N'University Road',              N'091-1110005'),
 (N'Multan Showroom',     N'Multan',     N'Bosan Road',                   N'061-1110006');

DECLARE @pw NVARCHAR(50) = N'Showroom#2026';
DECLARE @codes TABLE (branchId INT, code VARCHAR(3));
INSERT @codes SELECT branchId, CHOOSE(ROW_NUMBER() OVER (ORDER BY branchId), 'isb','rwp','lhr','khi','pew','mux') FROM dbo.branches;

DECLARE @kinds TABLE (kind VARCHAR(12), roleName NVARCHAR(50));
INSERT @kinds VALUES ('sales1',N'Sales Consultant'),('sales2',N'Sales Consultant'),('sales3',N'Sales Consultant'),
                     ('sales4',N'Sales Consultant'),('workshop',N'Workshop Manager'),
                     ('inventory',N'Inventory Manager'),('finance',N'Finance Officer');

DECLARE @u TABLE (id INT IDENTITY(1,1), username NVARCHAR(50), fullName NVARCHAR(100), roleName NVARCHAR(50), branchId INT, email NVARCHAR(100));
INSERT @u (username, fullName, roleName, branchId, email) VALUES (N'admin', N'System Administrator', N'Administrator', 1, N'admin@showroom.pk');
INSERT @u (username, fullName, roleName, branchId, email)
SELECT CONCAT(k.kind, '_', c.code),
       CONCAT(CHOOSE((r.rn % 12) + 1, N'Ali', N'Ahmed', N'Bilal', N'Hamza', N'Usman', N'Zain', N'Sara', N'Ayesha', N'Fatima', N'Hira', N'Omar', N'Noor'),
              N' ',
              CHOOSE(((r.rn * 7) % 10) + 1, N'Khan', N'Malik', N'Butt', N'Chaudhry', N'Qureshi', N'Sheikh', N'Raza', N'Siddiqui', N'Awan', N'Mirza')),
       k.roleName, c.branchId, CONCAT(k.kind, '_', c.code, '@showroom.pk')
FROM @codes c CROSS JOIN @kinds k
CROSS APPLY (SELECT ROW_NUMBER() OVER (ORDER BY c.branchId, k.kind) AS rn) r
ORDER BY c.branchId, k.kind;

UPDATE @u SET fullName = CONCAT(CHOOSE((id % 12) + 1, N'Ali', N'Ahmed', N'Bilal', N'Hamza', N'Usman', N'Zain', N'Sara', N'Ayesha', N'Fatima', N'Hira', N'Omar', N'Noor'),
                                N' ', CHOOSE(((id * 7) % 10) + 1, N'Khan', N'Malik', N'Butt', N'Chaudhry', N'Qureshi', N'Sheikh', N'Raza', N'Siddiqui', N'Awan', N'Mirza'))
WHERE username <> N'admin';

DECLARE @un NVARCHAR(50), @fn NVARCHAR(100), @rn NVARCHAR(50), @bid INT, @em NVARCHAR(100), @salt VARBINARY(32);
DECLARE uc CURSOR LOCAL FAST_FORWARD FOR SELECT username, fullName, roleName, branchId, email FROM @u ORDER BY id;
OPEN uc; FETCH NEXT FROM uc INTO @un, @fn, @rn, @bid, @em;
WHILE @@FETCH_STATUS = 0
BEGIN
    SET @salt = CRYPT_GEN_RANDOM(32);
    INSERT dbo.users (roleId, branchId, fullName, username, passwordHash, passwordSalt, email)
    SELECT r.roleId, @bid, @fn, @un, dbo.fn_hashPassword(@salt, @pw), @salt, @em FROM dbo.roles r WHERE r.roleName = @rn;
    FETCH NEXT FROM uc INTO @un, @fn, @rn, @bid, @em;
END;
CLOSE uc; DEALLOCATE uc;

INSERT dbo.consultants (userId, branchId, specialization, discountLimit)
SELECT x.userId, x.branchId,
       CHOOSE(x.rk, N'NewCars', N'NewCars', N'UsedCars', N'Financing'),
       2.00
FROM (SELECT u.userId, u.branchId, ROW_NUMBER() OVER (PARTITION BY u.branchId ORDER BY u.userId) AS rk
      FROM dbo.users u JOIN dbo.roles r ON r.roleId = u.roleId WHERE r.roleName = N'Sales Consultant') x;

INSERT dbo.carModels (makeName, modelName, bodyType) VALUES
 (N'Toyota', N'Corolla',     N'Sedan'),     (N'Toyota', N'Yaris',   N'Sedan'),
 (N'Toyota', N'Fortuner',    N'SUV'),       (N'Toyota', N'Hilux Revo', N'Pickup'),
 (N'Honda',  N'Civic',       N'Sedan'),     (N'Honda',  N'City',    N'Sedan'),
 (N'Honda',  N'BR-V',        N'SUV'),
 (N'Suzuki', N'Alto',        N'Hatchback'), (N'Suzuki', N'Swift',   N'Hatchback'),
 (N'Suzuki', N'Cultus',      N'Hatchback');

INSERT dbo.variants (modelId, variantName, engineType, transmission, basePrice)
SELECT m.modelId, v.variantName, v.engineType, v.transmission, v.basePrice
FROM (VALUES
 (N'Corolla',    N'GLi 1.3',        N'1.3L Petrol', 'Manual',    6900000.00),
 (N'Corolla',    N'Altis 1.6',      N'1.6L Petrol', 'Automatic', 8300000.00),
 (N'Corolla',    N'Altis X 1.8',    N'1.8L Petrol', 'CVT',       9400000.00),
 (N'Yaris',      N'GLI 1.3',        N'1.3L Petrol', 'Manual',    5200000.00),
 (N'Yaris',      N'ATIV X 1.5',     N'1.5L Petrol', 'CVT',       6200000.00),
 (N'Fortuner',   N'2.7 Petrol',     N'2.7L Petrol', 'Automatic', 15500000.00),
 (N'Fortuner',   N'2.8 Sigma 4',    N'2.8L Diesel', 'Automatic', 18900000.00),
 (N'Hilux Revo', N'G 2.4',          N'2.4L Diesel', 'Manual',    11000000.00),
 (N'Hilux Revo', N'Rocco 2.8',      N'2.8L Diesel', 'Automatic', 14200000.00),
 (N'Civic',      N'Oriel 1.5',      N'1.5L Turbo',  'CVT',       8900000.00),
 (N'Civic',      N'RS Turbo',       N'1.5L Turbo',  'CVT',       10300000.00),
 (N'City',       N'1.2L MT',        N'1.2L Petrol', 'Manual',    4900000.00),
 (N'City',       N'1.5L Aspire',    N'1.5L Petrol', 'CVT',       5900000.00),
 (N'BR-V',       N'i-VTEC S',       N'1.5L Petrol', 'CVT',       6300000.00),
 (N'Alto',       N'VX MT',          N'0.66L Petrol','Manual',    2800000.00),
 (N'Alto',       N'VXL AGS',        N'0.66L Petrol','Automatic', 3300000.00),
 (N'Swift',      N'GL CVT',         N'1.2L Petrol', 'CVT',       4100000.00),
 (N'Cultus',     N'VXL',            N'1.0L Petrol', 'Manual',    3500000.00)
) v(modelName, variantName, engineType, transmission, basePrice)
JOIN dbo.carModels m ON m.modelName = v.modelName;

INSERT dbo.warehouses (branchId, warehouseName, city, address)
SELECT branchId, CONCAT(city, N' Central Warehouse'), city, CONCAT(N'Industrial Area, ', city) FROM dbo.branches;

INSERT dbo.serviceBays (branchId, bayNumber, bayType)
SELECT b.branchId, n.n, CHOOSE(n.n, 'General', 'General', 'General', 'Express', 'Warranty', 'Bodywork')
FROM dbo.branches b CROSS JOIN (VALUES (1),(2),(3),(4),(5),(6)) n(n);

INSERT dbo.suppliers (supplierName, supplierType, phone, email, address) VALUES
 (N'Indus Motor Supply',        'Vehicle',   N'021-3300001', N'sales@indusmotor.example',  N'Karachi'),
 (N'Pak Auto Imports',          'Vehicle',   N'042-3300002', N'orders@pakauto.example',    N'Lahore'),
 (N'Karachi Spare Parts Co',    'Parts',     N'021-3300003', N'parts@ksp.example',         N'Karachi'),
 (N'Lahore Auto Parts',         'Parts',     N'042-3300004', N'info@lap.example',          N'Lahore'),
 (N'DriveStyle Accessories',    'Accessory', N'051-3300005', N'hello@drivestyle.example',  N'Islamabad'),
 (N'CarCare Trading',           'Accessory', N'051-3300006', N'trade@carcare.example',     N'Rawalpindi');

INSERT dbo.stockItems (itemType, itemName, sku, unitCost, unitPrice)
SELECT 'Part', p.nm, CONCAT('PRT-', RIGHT(CONCAT('000', p.rk), 3)), p.cost, ROUND(p.cost * 1.35, 0)
FROM (SELECT ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS rk, nm, cost FROM (VALUES
 (N'Engine Oil 5W-30 (4L)',1900.00),(N'Oil Filter',650.00),(N'Air Filter',900.00),(N'Cabin AC Filter',1100.00),
 (N'Spark Plug (set of 4)',2400.00),(N'Front Brake Pads',3800.00),(N'Rear Brake Pads',3200.00),(N'Brake Disc (front)',6500.00),
 (N'Wiper Blade (pair)',1400.00),(N'Battery 12V 45Ah',14500.00),(N'Battery 12V 70Ah',21500.00),(N'Coolant (4L)',1700.00),
 (N'Timing Belt Kit',9800.00),(N'Shock Absorber (front)',8800.00),(N'Shock Absorber (rear)',7600.00),(N'Clutch Plate Set',12500.00),
 (N'Headlight Bulb (pair)',2100.00),(N'Fuel Filter',1300.00),(N'Radiator Hose',2300.00),(N'Alternator Belt',1800.00)) a(nm, cost)) p;

INSERT dbo.stockItems (itemType, itemName, sku, unitCost, unitPrice)
SELECT 'Accessory', p.nm, CONCAT('ACC-', RIGHT(CONCAT('000', p.rk), 3)), p.cost, ROUND(p.cost * 1.5, 0)
FROM (SELECT ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS rk, nm, cost FROM (VALUES
 (N'Floor Mats (set)',3500.00),(N'Alloy Rims 16-inch (set of 4)',68000.00),(N'Dash Cam Full HD',9500.00),(N'Seat Covers (leather)',24000.00),
 (N'Roof Rack',16000.00),(N'Parking Sensors',6500.00),(N'Reverse Camera',7800.00),(N'Car Perfume',700.00),
 (N'Steering Wheel Cover',1500.00),(N'Mud Flaps (set)',2800.00),(N'Window Visors',3900.00),(N'Sun Shades',1200.00),
 (N'Car Vacuum Cleaner',3300.00),(N'Jump Starter',11000.00),(N'Tyre Inflator',4200.00),(N'GPS Tracker',8500.00),
 (N'Door Edge Guards',1100.00),(N'Boot Tray',4600.00),(N'LED Fog Lights',9000.00),(N'Wireless Charger',3600.00)) a(nm, cost)) p;

INSERT dbo.branchStock (branchId, itemId, quantityOnHand, reorderLevel)
SELECT b.branchId, i.itemId, 100 + ((i.itemId * 13 + b.branchId * 7) % 200), 20
FROM dbo.branches b CROSS JOIN dbo.stockItems i;

INSERT dbo.warehouseStock (warehouseId, itemId, quantityOnHand, reorderLevel)
SELECT w.warehouseId, i.itemId, 300 + ((i.itemId * 17 + w.warehouseId * 5) % 400), 50
FROM dbo.warehouses w CROSS JOIN dbo.stockItems i;

INSERT dbo.variantThresholds (branchId, variantId, minQty)
SELECT b.branchId, v.variantId, 2 FROM dbo.branches b CROSS JOIN dbo.variants v;

INSERT dbo.branchBudgets (branchId, fiscalYear, budgetCategory, allocatedAmount)
SELECT b.branchId, y.yr, c.cat,
       CASE c.cat WHEN 'Procurement' THEN 6000000 WHEN 'Transport' THEN 1500000 WHEN 'Commission' THEN 2500000
                  WHEN 'Workshop' THEN 3000000 ELSE 800000 END + b.branchId * 100000
FROM dbo.branches b
CROSS JOIN (VALUES (YEAR(SYSDATETIME())), (YEAR(SYSDATETIME()) - 1)) y(yr)
CROSS JOIN (VALUES ('Procurement'),('Transport'),('Commission'),('Workshop'),('Other')) c(cat);

SELECT 'branches' AS item, COUNT(*) AS total FROM dbo.branches
UNION ALL SELECT 'users', COUNT(*) FROM dbo.users
UNION ALL SELECT 'consultants', COUNT(*) FROM dbo.consultants
UNION ALL SELECT 'variants', COUNT(*) FROM dbo.variants
UNION ALL SELECT 'stockItems', COUNT(*) FROM dbo.stockItems
UNION ALL SELECT 'branchStock rows', COUNT(*) FROM dbo.branchStock
UNION ALL SELECT 'serviceBays', COUNT(*) FROM dbo.serviceBays
UNION ALL SELECT 'branchBudgets', COUNT(*) FROM dbo.branchBudgets;
PRINT 'Reference data loaded. Log in as  admin / Showroom#2026  (change it!).';
GO

GO

GO

USE CarShowroomDB;
GO

ALTER DATABASE CarShowroomDB SET RECOVERY SIMPLE;
GO
SET NOCOUNT ON; SET QUOTED_IDENTIFIER ON; SET ANSI_NULLS ON; SET ANSI_WARNINGS ON; SET ARITHABORT ON;
GO

IF NOT EXISTS (SELECT 1 FROM dbo.branches) THROW 50000, 'Run 06a_seed_reference.sql first.', 1;
IF EXISTS (SELECT 1 FROM dbo.customers)    THROW 50000, 'Bulk data already present. Run 06z_reset_bulk.sql first.', 1;
IF (SELECT COUNT(*) FROM dbo.branches) <> 6 THROW 50000, 'This generator expects the 6 branches created by 06a.', 1;

DECLARE @now DATETIME2 = SYSDATETIME(), @t0 DATETIME2 = SYSDATETIME(), @lim DECIMAL(12,2) = dbo.fn_largeProcurementLimit();
DECLARE @trgOff NVARCHAR(MAX) = N'', @trgOn NVARCHAR(MAX) = N'';

SELECT @trgOff += N'DISABLE TRIGGER ALL ON ' + x.q + N';', @trgOn += N'ENABLE TRIGGER ALL ON ' + x.q + N';'
FROM (SELECT QUOTENAME(SCHEMA_NAME(o.schema_id)) + N'.' + QUOTENAME(o.name) AS q
      FROM sys.objects o
      WHERE o.type = 'U' AND EXISTS (SELECT 1 FROM sys.triggers t WHERE t.parent_id = o.object_id)) x;

BEGIN TRY
    EXEC perf.usp_DropCustomIndexes @dropIndexedView = 1;
    EXEC (@trgOff);
    PRINT '[00] indexes dropped, triggers disabled';

    CREATE TABLE #n (n INT NOT NULL PRIMARY KEY);
    INSERT #n (n)
    SELECT TOP (200000) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) FROM sys.all_objects a CROSS JOIN sys.all_objects b;

    CREATE TABLE #br  (rk INT PRIMARY KEY, branchId INT NOT NULL);
    INSERT #br SELECT ROW_NUMBER() OVER (ORDER BY branchId), branchId FROM dbo.branches;
    CREATE TABLE #var (rk INT PRIMARY KEY, variantId INT NOT NULL, basePrice DECIMAL(12,2) NOT NULL);
    INSERT #var SELECT ROW_NUMBER() OVER (ORDER BY variantId), variantId, basePrice FROM dbo.variants;
    CREATE TABLE #cons (consultantId INT, userId INT, branchId INT, slot INT, PRIMARY KEY (branchId, slot));
    INSERT #cons SELECT consultantId, userId, branchId, ROW_NUMBER() OVER (PARTITION BY branchId ORDER BY consultantId) - 1 FROM dbo.consultants;
    CREATE TABLE #role (branchId INT, kind VARCHAR(5), userId INT, PRIMARY KEY (branchId, kind));
    INSERT #role
    SELECT u.branchId, CASE r.roleName WHEN N'Finance Officer' THEN 'fin' WHEN N'Inventory Manager' THEN 'inv' ELSE 'wks' END, u.userId
    FROM dbo.users u JOIN dbo.roles r ON r.roleId = u.roleId
    WHERE r.roleName IN (N'Finance Officer', N'Inventory Manager', N'Workshop Manager');
    CREATE TABLE #sup (typ NVARCHAR(12), slot INT, supplierId INT, PRIMARY KEY (typ, slot));
    INSERT #sup SELECT supplierType, ROW_NUMBER() OVER (PARTITION BY supplierType ORDER BY supplierId) - 1, supplierId FROM dbo.suppliers;

    DECLARE @nb INT = (SELECT COUNT(*) FROM #br), @nv INT = (SELECT COUNT(*) FROM #var), @nu INT = (SELECT COUNT(*) FROM dbo.users);
    DECLARE @adm INT = (SELECT userId FROM dbo.users WHERE username = N'admin');
    DECLARE @admRole INT = (SELECT roleId FROM dbo.roles WHERE roleName = N'Administrator');

    SET IDENTITY_INSERT dbo.customers ON;
    INSERT dbo.customers (customerId, fullName, cnic, phone, email, address)
    SELECT n.n,
           CONCAT(CHOOSE(n.n % 20 + 1, N'Ali',N'Ahmed',N'Bilal',N'Hamza',N'Usman',N'Zain',N'Sara',N'Ayesha',N'Fatima',N'Hira',
                                       N'Omar',N'Noor',N'Imran',N'Kamran',N'Saad',N'Maryam',N'Hassan',N'Faisal',N'Sana',N'Taha'),
                  N' ',
                  CHOOSE((n.n / 20) % 20 + 1, N'Khan',N'Malik',N'Butt',N'Chaudhry',N'Qureshi',N'Sheikh',N'Raza',N'Siddiqui',N'Awan',N'Mirza',
                                              N'Abbasi',N'Gill',N'Niazi',N'Rana',N'Baig',N'Shah',N'Iqbal',N'Javed',N'Hashmi',N'Cheema')),
           CONCAT(CHOOSE(n.n % 3 + 1, '35202', '61101', '42101'), '-', RIGHT(CONCAT('0000000', (CAST(n.n AS BIGINT) * 7919) % 10000000), 7), '-', n.n % 10),
           CONCAT('03', n.n % 5, '-', RIGHT(CONCAT('0000000', (CAST(n.n AS BIGINT) * 104729) % 10000000), 7)),
           CONCAT('customer', n.n, '@mail.example'),
           CONCAT(N'House ', n.n % 300 + 1, N', Street ', n.n % 40 + 1, N', ',
                  CHOOSE(n.n % 6 + 1, N'Islamabad', N'Rawalpindi', N'Lahore', N'Karachi', N'Peshawar', N'Multan'))
    FROM #n n WHERE n.n <= 50000;
    SET IDENTITY_INSERT dbo.customers OFF;
    PRINT '[02] customers';

    SET IDENTITY_INSERT dbo.vehicles ON;
    INSERT dbo.vehicles (vehicleId, variantId, branchId, warehouseId, vin, colour, vehicleCondition, status,
                         purchaseCost, sellingPrice, mfgYear, mileage, arrivalDate)
    SELECT n.n, v.variantId, br.branchId, w.warehouseId,
           CONCAT('MH', RIGHT(CONCAT('000000000000000', n.n), 15)),
           CHOOSE(n.n % 8 + 1, N'White', N'Black', N'Silver', N'Grey', N'Blue', N'Red', N'Pearl White', N'Maroon'),
           c.cond, s.st,
           ROUND(v.basePrice * c.factor * 0.88, 0),
           ROUND(v.basePrice * c.factor, 0),
           CASE WHEN c.cond = 'New' THEN YEAR(@now) - (n.n % 2) ELSE YEAR(@now) - 3 - (n.n % 8) END,
           CASE WHEN c.cond = 'New' THEN 0 ELSE 15000 + (n.n * 37) % 90000 END,
           CAST(DATEADD(DAY, -(10 + (n.n * 13) % 350), @now) AS DATE)
    FROM #n n
    JOIN #var v  ON v.rk  = 1 + n.n % @nv
    JOIN #br  br ON br.rk = 1 + (n.n / 3) % @nb
    JOIN dbo.warehouses w ON w.branchId = br.branchId
    CROSS APPLY (VALUES (CASE WHEN n.n % 20 < 16 THEN 'New' WHEN n.n % 20 < 19 THEN 'Used' ELSE 'TradeIn' END,
                         CASE WHEN n.n % 20 < 16 THEN 1.00  WHEN n.n % 20 < 19 THEN 0.72   ELSE 0.65     END)) c(cond, factor)
    CROSS APPLY (VALUES (CASE WHEN n.n % 50 < 25 THEN 'Available' WHEN n.n % 50 < 27 THEN 'Reserved'
                              WHEN n.n % 50 < 29 THEN 'Sold' ELSE 'Delivered' END)) s(st)
    WHERE n.n <= 20000;
    SET IDENTITY_INSERT dbo.vehicles OFF;
    PRINT '[03] vehicles';

    CREATE TABLE #bk (
        bk INT PRIMARY KEY, vehicleId INT, branchId INT, variantId INT, price DECIMAL(12,2), vin NVARCHAR(17),
        vstatus NVARCHAR(10), kind CHAR(1),
        bstatus NVARCHAR(10) NULL, bookingDate DATETIME2 NULL, deliveredAt DATETIME2 NULL,
        consultantId INT NULL, consUser INT NULL,
        discount DECIMAL(12,2) NULL, apprId INT NULL, adv DECIMAL(12,2) NULL,
        accItem INT NULL, acc DECIMAL(12,2) NULL, total DECIMAL(12,2) NULL);

    INSERT #bk (bk, vehicleId, branchId, variantId, price, vin, vstatus, kind)
    SELECT ROW_NUMBER() OVER (ORDER BY vehicleId), vehicleId, branchId, variantId, sellingPrice, vin, status, 'A'
    FROM dbo.vehicles WHERE status IN ('Reserved', 'Sold', 'Delivered');
    DECLARE @nAct INT = (SELECT COUNT(*) FROM #bk);
    INSERT #bk (bk, vehicleId, branchId, variantId, price, vin, vstatus, kind)
    SELECT TOP (1500) @nAct + ROW_NUMBER() OVER (ORDER BY vehicleId), vehicleId, branchId, variantId, sellingPrice, vin, status, 'C'
    FROM dbo.vehicles WHERE status = 'Available' ORDER BY vehicleId;
    DECLARE @nBk INT = (SELECT COUNT(*) FROM #bk);

    UPDATE #bk SET
        bstatus = CASE WHEN kind = 'C' THEN 'Cancelled' WHEN vstatus = 'Delivered' THEN 'Delivered'
                       WHEN vstatus = 'Sold' THEN 'Confirmed' WHEN bk % 3 = 0 THEN 'Pending' ELSE 'Confirmed' END,
        bookingDate = DATEADD(SECOND, -((bk * 7919) % 86400),
                      DATEADD(DAY, -(CASE WHEN kind = 'C' THEN 5 + (bk * 37) % 695
                                          WHEN vstatus = 'Delivered' THEN 40 + (bk * 37) % 650
                                          WHEN vstatus = 'Sold' THEN 6 + (bk * 37) % 40
                                          ELSE 1 + (bk * 37) % 29 END), @now)),
        discount = CASE WHEN kind = 'A' AND bk % 16 = 0 THEN ROUND(price * 0.03, 0)
                        ELSE ROUND(price * ((bk % 5) * 0.005), 0) END;

    UPDATE b SET consultantId = c.consultantId, consUser = c.userId
    FROM #bk b JOIN #cons c ON c.branchId = b.branchId AND c.slot = b.bk % 4;

    UPDATE b SET apprId = x.rn
    FROM #bk b JOIN (SELECT bk, ROW_NUMBER() OVER (ORDER BY bk) AS rn FROM #bk WHERE kind = 'A' AND bk % 16 = 0) x ON x.bk = b.bk;
    DECLARE @nDisc INT = (SELECT COUNT(*) FROM #bk WHERE apprId IS NOT NULL);

    UPDATE b SET deliveredAt = DATEADD(DAY, 7 + b.bk % 20, b.bookingDate) FROM #bk b WHERE b.kind = 'A' AND b.vstatus = 'Delivered';

    UPDATE b SET accItem = si.itemId, acc = si.unitPrice
    FROM #bk b JOIN dbo.stockItems si ON si.itemId = 21 + b.bk % 20
    WHERE b.kind = 'A' AND b.vstatus IN ('Sold', 'Delivered') AND b.bk % 3 = 0;
    UPDATE #bk SET acc = 0 WHERE acc IS NULL;
    UPDATE #bk SET adv   = CASE WHEN kind = 'A' AND bstatus <> 'Pending' THEN ROUND((price - discount) * 0.10, 0) ELSE 0 END,
                   total = price - discount + acc;

    UPDATE v SET arrivalDate = CAST(DATEADD(DAY, -(10 + v.vehicleId % 90), b.bookingDate) AS DATE)
    FROM dbo.vehicles v JOIN #bk b ON b.vehicleId = v.vehicleId;
    PRINT '[04] booking plan';

    SET IDENTITY_INSERT dbo.approvalRequests ON;
    INSERT dbo.approvalRequests (approvalId, requestedBy, requiredRoleId, requestType, amount, status, remarks, requestedAt)
    SELECT apprId, consUser, @admRole, 'Discount', discount, 'Executed', N'Discount above consultant limit (3%)', DATEADD(DAY, -1, bookingDate)
    FROM #bk WHERE apprId IS NOT NULL;
    SET IDENTITY_INSERT dbo.approvalRequests OFF;

    CREATE TABLE #inq (
        inquiryId INT PRIMARY KEY, customerId INT, branchId INT, variantId INT, inquiryType NVARCHAR(20), source NVARCHAR(12),
        status NVARCHAR(15), priority NVARCHAR(10), inquiryTime DATETIME2, consultantId INT, userId INT, isBk BIT);

    INSERT #inq
    SELECT n.n,
           CASE WHEN b.bk IS NOT NULL THEN b.bk ELSE 1 + (n.n * 37) % 50000 END,
           COALESCE(b.branchId,  br.branchId),
           COALESCE(b.variantId, v.variantId),
           CASE WHEN b.bk IS NOT NULL OR n.n % 10 < 6 THEN 'Purchase' WHEN n.n % 10 < 8 THEN 'TestDrive'
                WHEN n.n % 10 = 8 THEN 'TradeIn' ELSE 'ServiceAppointment' END,
           CHOOSE(n.n % 4 + 1, 'Website', 'MobileApp', 'CallCentre', 'WalkIn'),
           CASE WHEN b.bk IS NOT NULL THEN CASE WHEN b.kind = 'C' THEN 'Lost' WHEN b.vstatus = 'Delivered' THEN 'Delivered' ELSE 'Booked' END
                WHEN 1 + (n.n * 7919) % 730 > 45 THEN 'Lost'
                WHEN n.n % 10 < 2 THEN 'New' WHEN n.n % 10 < 5 THEN 'Contacted'
                WHEN n.n % 10 < 7 THEN 'TestDrive' ELSE 'Negotiation' END,
           CASE WHEN n.n % 10 = 0 THEN 'Hot' WHEN n.n % 10 < 3 THEN 'High' WHEN n.n % 10 < 8 THEN 'Normal' ELSE 'Low' END,
           CASE WHEN b.bk IS NOT NULL THEN DATEADD(DAY, -(3 + b.bk % 25), b.bookingDate)
                ELSE DATEADD(SECOND, -((n.n * 31) % 86400), DATEADD(DAY, -(1 + (n.n * 7919) % 730), @now)) END,
           c.consultantId, c.userId,
           CASE WHEN b.bk IS NULL THEN 0 ELSE 1 END
    FROM #n n
    LEFT JOIN #bk b  ON b.bk  = n.n
    LEFT JOIN #br br ON br.rk = 1 + n.n % @nb
    LEFT JOIN #var v ON v.rk  = 1 + n.n % @nv
    JOIN #cons c ON c.branchId = COALESCE(b.branchId, br.branchId) AND c.slot = n.n % 4
    WHERE n.n <= 100000;

    SET IDENTITY_INSERT dbo.inquiries ON;
    INSERT dbo.inquiries (inquiryId, customerId, branchId, variantId, inquiryType, source, status, priority, inquiryTime)
    SELECT inquiryId, customerId, branchId, variantId, inquiryType, source, status, priority, inquiryTime FROM #inq;
    SET IDENTITY_INSERT dbo.inquiries OFF;
    PRINT '[06] inquiries';

    INSERT dbo.inquiryStatusHistory (inquiryId, changedBy, oldStatus, newStatus, changedAt)
    SELECT inquiryId, NULL, NULL, 'New', inquiryTime FROM #inq
    UNION ALL
    SELECT q.inquiryId, q.userId, s.prev, s.nm, DATEADD(MINUTE, (s.r - 1) * 30, q.inquiryTime)
    FROM #inq q
    CROSS APPLY (VALUES (CASE q.status WHEN 'New' THEN 1 WHEN 'Contacted' THEN 2 WHEN 'TestDrive' THEN 3
                                       WHEN 'Negotiation' THEN 4 WHEN 'Booked' THEN 5 WHEN 'Delivered' THEN 6 ELSE 2 END)) f(finalRank)
    JOIN (VALUES (2, 'New', 'Contacted'), (3, 'Contacted', 'TestDrive'), (4, 'TestDrive', 'Negotiation'),
                 (5, 'Negotiation', 'Booked'), (6, 'Booked', 'Delivered')) s(r, prev, nm) ON s.r <= f.finalRank
    UNION ALL
    SELECT inquiryId, userId, 'Contacted', 'Lost', DATEADD(HOUR, 6 + inquiryId % 100, inquiryTime) FROM #inq WHERE status = 'Lost';

    INSERT dbo.consultantAssignments (inquiryId, consultantId, assignedAt, completedAt, status)
    SELECT inquiryId, consultantId, DATEADD(MINUTE, 30, inquiryTime),
           CASE WHEN status IN ('Booked', 'Delivered', 'Lost') THEN DATEADD(HOUR, 6 + inquiryId % 100, inquiryTime) END,
           CASE WHEN status IN ('Booked', 'Delivered', 'Lost') THEN 'Completed' WHEN status = 'Contacted' THEN 'Assigned' ELSE 'InProgress' END
    FROM #inq WHERE status <> 'New';

    INSERT dbo.consultantActivities (consultantId, inquiryId, activityType, activityTime, outcome, notes)
    SELECT consultantId, inquiryId, 'Call',    DATEADD(HOUR, 1, inquiryTime), N'Customer reached', NULL FROM #inq WHERE status <> 'New' AND (isBk = 1 OR inquiryId % 2 = 0)
    UNION ALL
    SELECT consultantId, inquiryId, 'Meeting', DATEADD(DAY, 1, inquiryTime),  N'Showroom visit',    NULL FROM #inq WHERE isBk = 1
    UNION ALL
    SELECT consultantId, inquiryId, 'Sale',    DATEADD(DAY, 2, inquiryTime),  N'Booking confirmed', NULL FROM #inq WHERE status IN ('Booked', 'Delivered');

    INSERT dbo.testDrives (inquiryId, vehicleId, scheduledAt, outcome)
    SELECT q.inquiryId, b.vehicleId, DATEADD(DAY, 1, q.inquiryTime), 'Completed'
    FROM #inq q JOIN #bk b ON b.bk = q.inquiryId WHERE q.inquiryId % 5 < 3
    UNION ALL
    SELECT q.inquiryId, 18 * ((q.inquiryId * 7) % 1110) + 3 * (br.rk - 1) + q.inquiryId % 3 + 18,
           DATEADD(DAY, 1 + q.inquiryId % 5, @now), 'Scheduled'
    FROM #inq q JOIN #br br ON br.branchId = q.branchId WHERE q.isBk = 0 AND q.status = 'TestDrive'
    UNION ALL
    SELECT q.inquiryId, 18 * ((q.inquiryId * 7) % 1110) + 3 * (br.rk - 1) + q.inquiryId % 3 + 18,
           DATEADD(DAY, 2, q.inquiryTime), CHOOSE(q.inquiryId % 3 + 1, 'Completed', 'NoShow', 'Cancelled')
    FROM #inq q JOIN #br br ON br.branchId = q.branchId WHERE q.isBk = 0 AND q.status = 'Lost' AND q.inquiryId % 20 = 3;
    PRINT '[06] history, assignments, activities, test drives';

    SET IDENTITY_INSERT dbo.bookings ON;
    INSERT dbo.bookings (bookingId, inquiryId, customerId, vehicleId, consultantId, approvalId, bookingDate, advanceAmount, discountAmount, status)
    SELECT bk, bk, bk, vehicleId, consultantId, apprId, bookingDate, adv, discount, bstatus FROM #bk;
    SET IDENTITY_INSERT dbo.bookings OFF;
    PRINT '[07] bookings';

    SET IDENTITY_INSERT dbo.invoices ON;
    INSERT dbo.invoices (invoiceId, customerId, bookingId, jobId, createdBy, invoiceType, totalAmount, status, issuedAt)
    SELECT bk, bk, bk, NULL, consUser, 'Sale', total,
           CASE WHEN vstatus = 'Reserved' THEN 'Partial' ELSE 'Paid' END, DATEADD(HOUR, 2, bookingDate)
    FROM #bk WHERE kind = 'A' AND bstatus <> 'Pending';
    SET IDENTITY_INSERT dbo.invoices OFF;

    INSERT dbo.invoiceItems (invoiceId, vehicleId, itemId, description, quantity, unitPrice)
    SELECT bk, vehicleId, NULL, CONCAT(N'Vehicle ', vin, N' (net of discount)'), 1, price - discount
    FROM #bk WHERE kind = 'A' AND bstatus <> 'Pending'
    UNION ALL
    SELECT b.bk, NULL, b.accItem, si.itemName, 1, b.acc
    FROM #bk b JOIN dbo.stockItems si ON si.itemId = b.accItem WHERE b.acc > 0;

    INSERT dbo.payments (invoiceId, bookingId, receivedBy, paymentType, amount, paidAt)
    SELECT NULL, b.bk, r.userId, 'Advance', b.adv, DATEADD(HOUR, 1, b.bookingDate)
    FROM #bk b JOIN #role r ON r.branchId = b.branchId AND r.kind = 'fin'
    WHERE b.kind = 'A' AND b.bstatus <> 'Pending'
    UNION ALL
    SELECT b.bk, NULL, r.userId, CASE WHEN b.bk % 4 = 0 THEN 'BankLease' ELSE 'Cash' END, b.total - b.adv, DATEADD(DAY, 1 + b.bk % 4, b.bookingDate)
    FROM #bk b JOIN #role r ON r.branchId = b.branchId AND r.kind = 'fin'
    WHERE b.kind = 'A' AND b.vstatus IN ('Sold', 'Delivered');

    INSERT dbo.financingDetails (bookingId, financeType, bankName, accountRefEncrypted, totalFinanced, installmentCount, monthlyAmount)
    SELECT bk, 'BankLease', CHOOSE(bk % 5 + 1, N'HBL', N'Meezan Bank', N'UBL', N'Bank Alfalah', N'MCB'), NULL,
           total - adv, 36, CEILING((total - adv) / 36)
    FROM #bk WHERE kind = 'A' AND vstatus IN ('Sold', 'Delivered') AND bk % 4 = 0;

    INSERT dbo.deliveries (bookingId, vehicleId, handedOverBy, scheduledDate, deliveredAt, status, handoverNotes)
    SELECT bk, vehicleId, consUser, CAST(deliveredAt AS DATE), deliveredAt, 'Delivered', N'Handed over with documents and keys'
    FROM #bk WHERE kind = 'A' AND vstatus = 'Delivered';

    INSERT dbo.staffCommissions (consultantId, bookingId, expenseId, commissionRate, commissionAmount, status, earnedAt)
    SELECT consultantId, bk, NULL, 1.00, ROUND((price - discount) * 0.01, 0),
           CASE WHEN deliveredAt < DATEADD(DAY, -60, @now) THEN 'Paid' ELSE 'Approved' END, deliveredAt
    FROM #bk WHERE kind = 'A' AND vstatus = 'Delivered';
    PRINT '[08] invoices, payments, financing, deliveries, commissions';

    INSERT dbo.serviceJobs (branchId, bayId, vehicleId, customerId, inquiryId, jobType, priority, status, openedAt, dueAt, completedAt)
    SELECT b.branchId, bay.bayId, b.vehicleId, b.bk, NULL, jt.t,
           CASE WHEN b.bk % 20 = 0 THEN 'Urgent' WHEN b.bk % 5 = 1 THEN 'High' ELSE 'Normal' END,
           'Completed', o.opened, DATEADD(DAY, 1 + b.bk % 4, o.opened), DATEADD(HOUR, 4 + b.bk % 40, o.opened)
    FROM #bk b
    CROSS APPLY (VALUES (DATEADD(DAY, 20 + (b.bk * 13) % 180, b.deliveredAt))) c(cand)
    CROSS APPLY (VALUES (CASE WHEN c.cand > DATEADD(DAY, -2, @now) THEN DATEADD(DAY, 1, b.deliveredAt) ELSE c.cand END)) o(opened)
    CROSS APPLY (VALUES (CASE WHEN b.bk % 10 < 6 THEN 'Regular' WHEN b.bk % 10 < 8 THEN 'Warranty' ELSE 'Repair' END)) jt(t)
    JOIN dbo.serviceBays bay ON bay.branchId = b.branchId
         AND bay.bayNumber = CASE jt.t WHEN 'Warranty' THEN 5
                                       WHEN 'Repair' THEN CASE WHEN b.bk % 2 = 0 THEN 6 ELSE 1 END
                                       ELSE CASE WHEN b.bk % 11 = 0 THEN 4 ELSE 1 + b.bk % 3 END END
    WHERE b.kind = 'A' AND b.vstatus = 'Delivered' AND b.bk % 7 < 5;

    UPDATE j SET
        status      = CASE WHEN r.rn <= 5 THEN 'InProgress' ELSE 'Open' END,
        bayId       = CASE WHEN r.rn <= 5 THEN bay.bayId END,
        openedAt    = DATEADD(HOUR, -(r.rn * 5), @now),
        dueAt       = CASE WHEN r.rn <= 5 THEN DATEADD(HOUR, 48 - r.rn * 5, @now)
                           WHEN r.rn % 2 = 0 THEN DATEADD(HOUR, -6, @now) ELSE DATEADD(DAY, 2, @now) END,
        completedAt = NULL
    FROM dbo.serviceJobs j
    JOIN (SELECT jobId, CAST(ROW_NUMBER() OVER (PARTITION BY branchId ORDER BY jobId DESC) AS INT) AS rn FROM dbo.serviceJobs) r ON r.jobId = j.jobId
    LEFT JOIN dbo.serviceBays bay ON bay.branchId = j.branchId AND bay.bayNumber = r.rn
    WHERE r.rn <= 14;
    UPDATE dbo.serviceBays SET status = 'Occupied' WHERE bayId IN (SELECT bayId FROM dbo.serviceJobs WHERE status = 'InProgress');

    INSERT dbo.jobParts (jobId, itemId, qtyIssued, qtyConsumed)
    SELECT j.jobId, 1 + (j.jobId * 3 + k.k * 7) % 20, 1 + (j.jobId + k.k) % 4, 1 + (j.jobId + k.k) % 4
    FROM dbo.serviceJobs j CROSS JOIN (VALUES (1), (2), (3)) k(k)
    WHERE j.status = 'Completed' AND k.k <= 1 + j.jobId % 3;

    CREATE TABLE #svc (jobId INT PRIMARY KEY, customerId INT, branchId INT, labour DECIMAL(12,2), parts DECIMAL(12,2), total DECIMAL(12,2), completedAt DATETIME2);
    INSERT #svc (jobId, customerId, branchId, labour, parts, total, completedAt)
    SELECT j.jobId, j.customerId, j.branchId, 2500 + (j.jobId % 10) * 500, COALESCE(p.t, 0), 0, j.completedAt
    FROM dbo.serviceJobs j
    LEFT JOIN (SELECT jp.jobId, SUM(jp.qtyConsumed * si.unitPrice) AS t
               FROM dbo.jobParts jp JOIN dbo.stockItems si ON si.itemId = jp.itemId GROUP BY jp.jobId) p ON p.jobId = j.jobId
    WHERE j.status = 'Completed';
    UPDATE #svc SET total = labour + parts;

    SET IDENTITY_INSERT dbo.invoices ON;
    INSERT dbo.invoices (invoiceId, customerId, bookingId, jobId, createdBy, invoiceType, totalAmount, status, issuedAt)
    SELECT 20000 + s.jobId, s.customerId, NULL, s.jobId, r.userId, 'Service', s.total, 'Paid', s.completedAt
    FROM #svc s JOIN #role r ON r.branchId = s.branchId AND r.kind = 'wks';
    SET IDENTITY_INSERT dbo.invoices OFF;

    INSERT dbo.invoiceItems (invoiceId, vehicleId, itemId, description, quantity, unitPrice)
    SELECT 20000 + jobId, NULL, NULL, N'Labour', 1, labour FROM #svc
    UNION ALL
    SELECT 20000 + jp.jobId, NULL, jp.itemId, si.itemName, jp.qtyConsumed, si.unitPrice
    FROM dbo.jobParts jp JOIN dbo.stockItems si ON si.itemId = jp.itemId JOIN #svc s ON s.jobId = jp.jobId;

    INSERT dbo.payments (invoiceId, bookingId, receivedBy, paymentType, amount, paidAt)
    SELECT 20000 + s.jobId, NULL, r.userId, 'Cash', s.total, DATEADD(HOUR, 1, s.completedAt)
    FROM #svc s JOIN #role r ON r.branchId = s.branchId AND r.kind = 'fin';
    PRINT '[09] service jobs, parts, service invoices';

    CREATE TABLE #po (orderId INT PRIMARY KEY, branchId INT, supplierId INT, createdBy INT, orderType NVARCHAR(10),
                      totalCost DECIMAL(12,2) NULL, status NVARCHAR(10) NULL, orderedAt DATETIME2, apprId INT NULL, apprStatus NVARCHAR(10) NULL);
    INSERT #po (orderId, branchId, supplierId, createdBy, orderType, orderedAt)
    SELECT n.n, br.branchId, s.supplierId, r.userId, t.t,
           DATEADD(SECOND, -((n.n * 53) % 86400), DATEADD(DAY, -(5 + (n.n * 7919) % 700), @now))
    FROM #n n
    JOIN #br br ON br.rk = 1 + n.n % @nb
    JOIN #role r ON r.branchId = br.branchId AND r.kind = 'inv'
    CROSS APPLY (VALUES (CHOOSE(n.n % 3 + 1, N'Vehicle', N'Parts', N'Accessory'))) t(t)
    JOIN #sup s ON s.typ = t.t AND s.slot = (n.n / 3) % 2
    WHERE n.n <= 1500;

    CREATE TABLE #poi (orderId INT, itemId INT NULL, variantId INT NULL, qty INT, unitCost DECIMAL(12,2));
    INSERT #poi (orderId, itemId, variantId, qty, unitCost)
    SELECT p.orderId,
           CASE p.orderType WHEN 'Parts' THEN 1 + (p.orderId * 3 + k.k * 5) % 20 WHEN 'Accessory' THEN 21 + (p.orderId * 3 + k.k * 5) % 20 END,
           CASE WHEN p.orderType = 'Vehicle' THEN v.variantId END,
           CASE WHEN p.orderType = 'Vehicle' THEN 1 + (p.orderId + k.k) % 4 ELSE 5 + (p.orderId + k.k) % 16 END,
           CASE WHEN p.orderType = 'Vehicle' THEN ROUND(v.basePrice * 0.88, 0) ELSE si.unitCost END
    FROM #po p CROSS JOIN (VALUES (1), (2)) k(k)
    LEFT JOIN #var v ON p.orderType = 'Vehicle' AND v.rk = 1 + (p.orderId + k.k) % @nv
    LEFT JOIN dbo.stockItems si ON p.orderType <> 'Vehicle'
          AND si.itemId = CASE p.orderType WHEN 'Parts' THEN 1 + (p.orderId * 3 + k.k * 5) % 20 ELSE 21 + (p.orderId * 3 + k.k * 5) % 20 END;

    UPDATE p SET totalCost = x.t
    FROM #po p JOIN (SELECT orderId, SUM(qty * unitCost) AS t FROM #poi GROUP BY orderId) x ON x.orderId = p.orderId;
    UPDATE #po SET status = CASE WHEN DATEDIFF(DAY, orderedAt, @now) <= 25 THEN CASE WHEN orderId % 5 = 0 THEN 'Pending' ELSE 'Ordered' END
                                 ELSE CASE WHEN orderId % 25 = 0 THEN 'Cancelled' ELSE 'Received' END END;

    UPDATE p SET apprId = @nDisc + x.rn,
                 apprStatus = CASE p.status WHEN 'Received' THEN 'Executed' WHEN 'Ordered' THEN 'Approved' ELSE 'Pending' END
    FROM #po p JOIN (SELECT orderId, ROW_NUMBER() OVER (ORDER BY orderId) AS rn FROM #po WHERE totalCost >= @lim AND status <> 'Cancelled') x ON x.orderId = p.orderId;

    SET IDENTITY_INSERT dbo.approvalRequests ON;
    INSERT dbo.approvalRequests (approvalId, requestedBy, requiredRoleId, requestType, amount, status, remarks, requestedAt)
    SELECT apprId, createdBy, @admRole, 'Procurement', totalCost, apprStatus, N'Large procurement order', DATEADD(DAY, -1, orderedAt)
    FROM #po WHERE apprId IS NOT NULL;
    SET IDENTITY_INSERT dbo.approvalRequests OFF;
    DECLARE @nApp INT = @nDisc + (SELECT COUNT(*) FROM #po WHERE apprId IS NOT NULL);

    SET IDENTITY_INSERT dbo.approvalRequests ON;
    INSERT dbo.approvalRequests (approvalId, requestedBy, requiredRoleId, requestType, amount, status, remarks, requestedAt)
    SELECT @nApp + n.n, c.userId, @admRole, CASE WHEN n.n % 3 = 0 THEN 'Transfer' ELSE 'Discount' END,
           CASE WHEN n.n % 3 = 0 THEN NULL ELSE (n.n % 10 + 1) * 50000 END,
           CASE WHEN n.n % 2 = 0 THEN 'Pending' ELSE 'Rejected' END,
           N'Sample request', DATEADD(DAY, -(n.n * 3), @now)
    FROM #n n JOIN #br br ON br.rk = 1 + n.n % @nb JOIN #cons c ON c.branchId = br.branchId AND c.slot = n.n % 4
    WHERE n.n <= 150;
    SET IDENTITY_INSERT dbo.approvalRequests OFF;

    INSERT dbo.approvalHistory (approvalId, decidedBy, decision, comments, decidedAt)
    SELECT approvalId, @adm, CASE WHEN status = 'Rejected' THEN 'Rejected' ELSE 'Approved' END,
           CASE WHEN status = 'Rejected' THEN N'Not justified' ELSE N'Approved' END, DATEADD(HOUR, 4, requestedAt)
    FROM dbo.approvalRequests WHERE status IN ('Approved', 'Executed', 'Rejected');

    SET IDENTITY_INSERT dbo.procurementOrders ON;
    INSERT dbo.procurementOrders (orderId, branchId, supplierId, createdBy, approvalId, orderType, totalCost, status, orderedAt)
    SELECT orderId, branchId, supplierId, createdBy, apprId, orderType, totalCost, status, orderedAt FROM #po;
    SET IDENTITY_INSERT dbo.procurementOrders OFF;

    INSERT dbo.procurementOrderItems (orderId, itemId, variantId, quantity, unitCost, receivedQuantity)
    SELECT i.orderId, i.itemId, i.variantId, i.qty, i.unitCost, CASE WHEN p.status = 'Received' THEN i.qty ELSE 0 END
    FROM #poi i JOIN #po p ON p.orderId = i.orderId;
    PRINT '[10] procurement and approvals';

    DECLARE @start DATE = DATEFROMPARTS(YEAR(@now) - 1, 1, 1);
    DECLARE @span INT = DATEDIFF(DAY, @start, CAST(@now AS DATE));
    INSERT dbo.expenses (branchId, createdBy, orderId, jobId, expenseCategory, amount, expenseDate, description)
    SELECT br.branchId, r.userId, NULL, NULL, cat.c, 2000 + (n.n * 137) % 18000,
           DATEADD(DAY, (n.n * 7919) % (@span + 1), @start), CONCAT(cat.c, N' expense #', n.n)
    FROM #n n
    JOIN #br br ON br.rk = 1 + n.n % @nb
    JOIN #role r ON r.branchId = br.branchId AND r.kind = 'fin'
    CROSS APPLY (VALUES (CHOOSE(n.n % 4 + 1, N'Transport', N'Commission', N'Workshop', N'Other'))) cat(c)
    WHERE n.n <= 3000;

    INSERT dbo.tradeIns (customerId, vehicleId, bookingId, valuedBy, valuationAmount, valuedAt)
    SELECT 1 + (v.vehicleId * 29) % 50000, v.vehicleId, NULL, c.userId, v.purchaseCost, CAST(v.arrivalDate AS DATETIME2)
    FROM dbo.vehicles v JOIN #cons c ON c.branchId = v.branchId AND c.slot = v.vehicleId % 4
    WHERE v.vehicleCondition = 'TradeIn' AND v.purchaseCost > 0;
    PRINT '[11] expenses, trade-ins';

    INSERT dbo.loginSessions (userId, attemptedUsername, loginTime, logoutTime, ipAddress, deviceInfo, status)
    SELECT CASE WHEN n.n % 25 = 0 THEN NULL ELSE 1 + n.n % @nu END,
           CASE WHEN n.n % 25 = 0 THEN CONCAT(N'guest', n.n) END,
           t.t,
           CASE WHEN n.n % 25 <> 0 AND n.n % 12 <> 0 THEN DATEADD(MINUTE, 20 + n.n % 100, t.t) END,
           CONCAT('10.0.', n.n % 250, '.', n.n % 200 + 1),
           CHOOSE(n.n % 4 + 1, N'Chrome / Windows', N'Edge / Windows', N'Safari / iPhone', N'Chrome / Android'),
           CASE WHEN n.n % 25 = 0 THEN 'Failed' WHEN n.n % 12 = 0 THEN 'Expired' ELSE 'LoggedOut' END
    FROM #n n
    CROSS APPLY (VALUES (DATEADD(SECOND, -((n.n * 97) % 86400), DATEADD(DAY, -((n.n * 7919) % 700), @now)))) t(t)
    WHERE n.n <= 5000;

    INSERT dbo.transactionLogs (userId, operationName, status, errorMessage, loggedAt)
    SELECT 1 + n.n % @nu,
           CHOOSE(n.n % 8 + 1, N'SubmitInquiry', N'BookVehicle', N'RecordPayment', N'DeliverVehicle', N'OpenServiceJob',
                               N'CompleteServiceJob', N'CreateProcurementOrder', N'RecordExpense'),
           CASE WHEN n.n % 40 = 0 THEN 'RolledBack' WHEN n.n % 97 = 0 THEN 'Failed' ELSE 'Committed' END,
           CASE WHEN n.n % 40 = 0 THEN N'Insufficient stock for this sale.' WHEN n.n % 97 = 0 THEN N'Vehicle is already booked.' END,
           DATEADD(SECOND, -((n.n * 89) % 86400), DATEADD(DAY, -((n.n * 7919) % 700), @now))
    FROM #n n WHERE n.n <= 20000;

    INSERT dbo.auditLogs (userId, actionType, tableName, recordId, oldValue, newValue, actionTime, ipAddress)
    SELECT 1 + n.n % @nu, a.act,
           CHOOSE(n.n % 8 + 1, N'bookings', N'payments', N'vehicles', N'invoices', N'customers', N'inquiries', N'serviceJobs', N'expenses'),
           CAST(1 + (n.n * 17) % 10000 AS NVARCHAR(50)),
           CASE WHEN a.act <> 'INSERT' THEN CONCAT(N'{"status":"', CHOOSE(n.n % 3 + 1, N'Pending', N'Confirmed', N'Open'), N'"}') END,
           CASE WHEN a.act <> 'DELETE' THEN CONCAT(N'{"status":"', CHOOSE(n.n % 3 + 1, N'Confirmed', N'Delivered', N'Completed'), N'"}') END,
           DATEADD(SECOND, -((n.n * 61) % 86400), DATEADD(DAY, -((n.n * 7919) % 700), @now)),
           CONCAT('10.0.', n.n % 250, '.', n.n % 200 + 1)
    FROM #n n CROSS APPLY (VALUES (CHOOSE(n.n % 3 + 1, 'INSERT', 'UPDATE', 'UPDATE'))) a(act)
    WHERE n.n <= 200000;
    PRINT '[12] sessions and logs';

    INSERT dbo.financialTransactions (branchId, createdBy, category, direction, amount, sourceTable, sourceId, transactionTime)
    SELECT u.branchId, p.receivedBy, 'Sale', 'In', p.amount, 'payments', p.paymentId, p.paidAt
    FROM dbo.payments p JOIN dbo.users u ON u.userId = p.receivedBy
    UNION ALL
    SELECT branchId, createdBy, 'Procurement', 'Out', totalCost, 'procurementOrders', orderId, DATEADD(DAY, 7, orderedAt)
    FROM dbo.procurementOrders WHERE status = 'Received' AND totalCost > 0
    UNION ALL
    SELECT branchId, createdBy, 'Expense', 'Out', amount, 'expenses', expenseId, CAST(expenseDate AS DATETIME2)
    FROM dbo.expenses WHERE orderId IS NULL;
    PRINT '[13] ledger';

    EXEC (@trgOn);
    EXEC perf.usp_CreateCustomIndexes @withIndexedView = 1;
    EXEC sys.sp_updatestats;
    PRINT CONCAT('[14] triggers on, indexes rebuilt, statistics updated. Total time: ', DATEDIFF(SECOND, @t0, SYSDATETIME()), ' seconds');

    CREATE TABLE #chk (check_name NVARCHAR(90), violations INT);
    INSERT #chk
    SELECT N'invoice total = sum of its lines', COUNT(*) FROM dbo.invoices i
      WHERE i.totalAmount <> COALESCE((SELECT SUM(x.lineTotal) FROM dbo.invoiceItems x WHERE x.invoiceId = i.invoiceId), 0)
    UNION ALL
    SELECT N'invoice status matches money received', COUNT(*) FROM dbo.invoices i CROSS APPLY dbo.fn_invoicePaid(i.invoiceId) p
      WHERE (i.status = 'Paid' AND p.paid < i.totalAmount) OR (i.status = 'Partial' AND (p.paid >= i.totalAmount OR p.paid <= 0))
         OR (i.status = 'Unpaid' AND p.paid > 0)
    UNION ALL
    SELECT N'booking advance = sum of advance payments', COUNT(*) FROM dbo.bookings b
      WHERE b.advanceAmount <> COALESCE((SELECT SUM(p.amount) FROM dbo.payments p WHERE p.bookingId = b.bookingId AND p.paymentType = 'Advance'), 0)
    UNION ALL
    SELECT N'Delivered car has a Delivered delivery', COUNT(*) FROM dbo.vehicles v
      WHERE v.status = 'Delivered' AND NOT EXISTS (SELECT 1 FROM dbo.deliveries d WHERE d.vehicleId = v.vehicleId AND d.status = 'Delivered')
    UNION ALL
    SELECT N'Reserved / Sold car has exactly one live booking', COUNT(*) FROM dbo.vehicles v
      WHERE v.status IN ('Reserved', 'Sold')
        AND (SELECT COUNT(*) FROM dbo.bookings b WHERE b.vehicleId = v.vehicleId AND b.status IN ('Pending', 'Confirmed')) <> 1
    UNION ALL
    SELECT N'Sold car is fully paid', COUNT(*) FROM dbo.vehicles v
      JOIN dbo.bookings b ON b.vehicleId = v.vehicleId AND b.status = 'Confirmed'
      JOIN dbo.invoices i ON i.bookingId = b.bookingId AND i.invoiceType = 'Sale' AND i.status <> 'Paid'
      WHERE v.status = 'Sold'
    UNION ALL
    SELECT N'every payment / received order / plain expense is in the ledger',
           (SELECT COUNT(*) FROM dbo.payments) + (SELECT COUNT(*) FROM dbo.procurementOrders WHERE status = 'Received' AND totalCost > 0)
         + (SELECT COUNT(*) FROM dbo.expenses WHERE orderId IS NULL) - (SELECT COUNT(*) FROM dbo.financialTransactions)
    UNION ALL
    SELECT N'booked / delivered inquiry has a booking', COUNT(*) FROM dbo.inquiries q
      WHERE q.status IN ('Booked', 'Delivered') AND NOT EXISTS (SELECT 1 FROM dbo.bookings b WHERE b.inquiryId = q.inquiryId)
    UNION ALL
    SELECT N'large procurement order is approved', COUNT(*) FROM dbo.procurementOrders o
      WHERE o.totalCost >= @lim AND o.status IN ('Ordered', 'Received')
        AND NOT EXISTS (SELECT 1 FROM dbo.approvalRequests a WHERE a.approvalId = o.approvalId AND a.status IN ('Approved', 'Executed'))
    UNION ALL
    SELECT N'discount above 2% has an approval', COUNT(*) FROM dbo.bookings b JOIN dbo.vehicles v ON v.vehicleId = b.vehicleId
      WHERE b.discountAmount > v.sellingPrice * 0.0201 AND b.approvalId IS NULL
    UNION ALL
    SELECT N'one in-progress job per bay', COUNT(*) FROM (SELECT bayId FROM dbo.serviceJobs WHERE status = 'InProgress' GROUP BY bayId HAVING COUNT(*) > 1) z;

    SELECT check_name, violations, CASE WHEN violations = 0 THEN 'PASS' ELSE 'FAIL' END AS result FROM #chk;

    SELECT t.name AS tableName, SUM(p.rows) AS totalRows
    FROM sys.tables t JOIN sys.partitions p ON p.object_id = t.object_id AND p.index_id IN (0, 1)
    GROUP BY t.name HAVING SUM(p.rows) > 0 ORDER BY SUM(p.rows) DESC;
END TRY
BEGIN CATCH
    DECLARE @msg NVARCHAR(2000) = CONCAT(N'Bulk load failed: ', ERROR_MESSAGE(), N' (line ', ERROR_LINE(), N')');
    BEGIN TRY EXEC (@trgOn); END TRY BEGIN CATCH PRINT N'(could not re-enable triggers automatically: run ENABLE TRIGGER ALL manually)'; END CATCH;
    PRINT @msg;
    PRINT 'Triggers re-enabled. Run 06z_reset_bulk.sql, fix the problem, run this script again.';
    THROW;
END CATCH;
GO

GO
