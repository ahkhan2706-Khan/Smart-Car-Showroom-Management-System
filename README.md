# Smart Car Showroom Management System

A showroom management database and web application built with Microsoft SQL Server and Node.js.

## Group members

| Name | Roll number |
|---|---|
| Sameer Ahmed | 24i-2047 |
| Affaf Shahid | 24i-2009 |
| Abdul Hannan | 24i-2014 |

## Technology

- DBMS: Microsoft SQL Server 2017 or later
- Front end and API: Node.js 18 or later

## Setup and run

1. Install SQL Server and SQL Server Management Studio. Enable SQL Server and Windows Authentication mode and TCP/IP on port 1433.
2. In SSMS, run these scripts in order. After `ddl.sql` creates the database, select `CarShowroomDB` before running the remaining scripts.
   1. `04_SQL/ddl.sql`
   2. `06_Triggers/triggers.sql`
   3. `07_Views/views.sql`
   4. `08_Indexing/indexes.sql`
   5. `05_Transactions/transactions.sql` for procedures and app helpers
   6. `04_SQL/dml.sql`
3. Before running `09_Frontend/sql/create_app_login.sql`, change its service-login password. Run the script in SSMS as a SQL Server administrator.
4. In `09_Frontend/.env`, set `DB_SERVER`, `DB_PORT`, `DB_NAME`, `DB_USER`, `DB_PASSWORD`, and `SESSION_SECRET`. Use `CarShowroomDB` for `DB_NAME`, `showroom_app` for `DB_USER`, and the same service-login password for `DB_PASSWORD`.
5. In a terminal, run:

   ```powershell
   cd .\09_Frontend
   npm install
   npm start
   ```

6. Open [http://localhost:3000](http://localhost:3000).

## Demo logins

These are sample application accounts. The demo password is shared by all five roles.

| Role | Username | Password |
|---|---|---|
| Administrator | `admin` | `Showroom#2026` |
| Sales Consultant | `sales1_isb` | `Showroom#2026` |
| Workshop Manager | `workshop_isb` | `Showroom#2026` |
| Inventory Manager | `inventory_isb` | `Showroom#2026` |
| Finance Officer | `finance_isb` | `Showroom#2026` |

Change demo passwords before using the system outside a local demonstration.

See the [frontend README](09_Frontend/README.md) for additional application details.
