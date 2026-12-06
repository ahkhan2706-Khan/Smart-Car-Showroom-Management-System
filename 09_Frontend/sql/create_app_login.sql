/* One-time: create the SINGLE service login the web back end uses.
   It can only: run login/logout/inquiry procedures and IMPERSONATE the five role users (EXECUTE AS USER).
   It has no table permissions at all.  Run in SSMS as sysadmin.
   Also required once:  SQL Server must allow SQL logins (Server Properties > Security > "SQL Server and Windows
   Authentication mode", then restart the service) and TCP/IP must be enabled (SQL Server Configuration Manager). */
USE master;
GO
IF NOT EXISTS (SELECT 1 FROM sys.server_principals WHERE name = N'showroom_app')
    CREATE LOGIN showroom_app WITH PASSWORD = 'CHANGE_ME', CHECK_POLICY = OFF;   -- use the same password as DB_PASSWORD in .env
GO
USE CarShowroomDB;
GO
IF DATABASE_PRINCIPAL_ID(N'showroom_app') IS NULL CREATE USER showroom_app FOR LOGIN showroom_app;
ALTER ROLE role_AppService ADD MEMBER showroom_app;
GO
-- check:
SELECT dp.name AS member, rp.name AS role_name
FROM sys.database_role_members m
JOIN sys.database_principals dp ON dp.principal_id = m.member_principal_id
JOIN sys.database_principals rp ON rp.principal_id = m.role_principal_id
WHERE dp.name = N'showroom_app';
GO





