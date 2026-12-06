# Smart Car Showroom – web front end (Node.js)

## One-time setup
1. Set up the database first by running the scripts listed in the root README (steps 1-2).
2. Run `sql/create_app_login.sql` in SSMS (change the password inside first). It creates ONE login, `showroom_app`, which has no table rights – it can only impersonate the five role users.
3. SQL Server must allow SQL logins and TCP/IP:
   - SSMS > server Properties > Security > "SQL Server and Windows Authentication mode", restart the service.
   - SQL Server Configuration Manager > Network Configuration > TCP/IP = Enabled, port 1433, restart.
4. Install Node.js LTS (nodejs.org), then in this folder:
   ```
   copy .env.example .env       (then edit .env: DB_SERVER, DB_PASSWORD, SESSION_SECRET)
   npm install
   npm start
   ```
5. Open http://localhost:3000

## Demo accounts (password `Showroom#2026`)
admin, sales1_isb, workshop_isb, inventory_isb, finance_isb

## How security works
- Browser never sends a user id; the server takes it from the session.
- Every request runs `EXECUTE AS USER 'app_u_<role>'`, so SQL Server's own GRANT/DENY and views decide what is allowed.
- Only whitelisted stored procedures can be called; all values are parameters (no string-built SQL).
- Helmet headers, rate limits, HttpOnly + SameSite=Strict cookies, CSRF header check, idle timeout.
- Always Encrypted is not supported by this Node driver; run step 08 on the database last and use SSMS for encrypted-column tests.
