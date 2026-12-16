# Simple Ledger — Billing & Staff (Offline Trial)

A single-file web app for shop billing and staff management. No build step, no server, no internet needed.

## How to run / trial

1. Download this repo (GitHub → **Code → Download ZIP**) and unzip it.
2. Open **`index.html`** in Chrome / any modern browser (double-click it).
3. First time: create the Owner account (shop name, your name, email, password),
   **or** click **Load DEMO data** to try it instantly.
   - Demo owner: `demo@simpleledger.local` / `demo123`
   - Demo staff (Sales & Marketing): `staff@simpleledger.local` / `staff123`
   - These are clearly-labelled demo logins only — change/remove demo data before real use.

To share with friends: send them the ZIP or this repo link; each person's data stays in their own browser.

## Features

- **Owner / Staff login** — owner sets each staff member's email + password and role
  (Staff, Sales & Marketing, Billing, Accountant) with Billing / Purchase / Expense permissions.
- **Billing / POS** — cart, GST per item, discount, Cash/UPI/Card/Bank/Credit, stock auto-reduces,
  printable bill (browser Print / Save PDF) with CGST+SGST split and UPI ID.
- **Items & Stock** — SKU/barcode value, HSN, GST %, unit, purchase/sale price, reorder level, low-stock badge, stock adjust.
- **Parties & Dues** — customers/suppliers, opening balance, due/payable calculation, collect/pay entries.
- **Purchases** — supplier + item, GST, paid/due, stock auto-increases.
- **Expenses** — category, amount, payment mode.
- **Reports & GST** — monthly sales/purchase/expense, output GST − input GST = net GST payable
  (preparation for CA/GSTR checking; it does **not** file GST automatically), bills CSV download.
- **Attendance** — staff punch in/out with optional selfie (camera or photo upload) and GPS;
  owner pins shop location + radius and punch-in outside the area is rejected when GPS is available.
  Owner-only marking: Present / Absent / Half Day / Leave / Holiday / Week Off.
  Sunday is a paid Week Off by default.
- **Salary & overtime** — 8 hours = 1 day; each extra hour beyond 8 is paid pro-rata
  (hourly = daily salary ÷ 8, daily = monthly ÷ 30). Advances deducted. Staff see their own payslip.
- **Sales & Marketing field visits** — selfie, Google Maps location link, purpose
  (casual visit / payment collection / quotation given / material delivery), optional description,
  contact number, person type (Owner/Builder/Engineer/Contractor/Painter), person mobile,
  optional next-visit date → task → accept → return visit with fresh details closes the task.
  Owner monitors all visits and tasks.
- **Backup** — download/import full JSON backup from Settings.

## Honest limits of this trial version

- Data is stored **only in that browser** (`localStorage`). Clearing browser data erases it —
  use **Settings → Download Backup** regularly. There is no cloud sync, no multi-device login,
  and no email sending (no OTP / forgot-password mail) in this offline file.
- Passwords are stored with a simple local hash suitable for a trial/demo only — not production security.
- Camera and GPS usually need browser permission and may only work on `https://` or `localhost`
  on some phones; the app still works without a photo/location.
- GST report is a summary for checking/CA use; no e-invoice, e-way bill, or GSTR filing.
- No payment gateway, live bank connection, hardware printer/scanner control, or subscription billing.

For real multi-user online use, this needs proper hosting with a database, real authentication,
email service, and backups.

## License

MIT License — free for anyone to download, use for their own shop, modify and share. See LICENSE.

## Online sync (Supabase)

Hosted version: https://simple-ledger.pages.dev/

- **Owner:** Create Online Account / Login Online with email + password. Shop data syncs to Supabase (`shop_data`, row-level security: owner only) and comes back on any device with the same login. Forgot password sends a reset email.
- **Staff:** Owner logs in Online, then in Staff screen clicks **Set online password** for each staff member (new staff added while owner is Online are enabled automatically). Staff then use **Staff Online Login** with shop owner email + staff email + that password on their own phone. Staff see only their own attendance/salary/visits plus sections the owner allowed; their punches/visits/bills/expenses/purchases sync back to the owner.
- **Offline / Demo mode** still works with no account; data stays in that browser only.
- One-time backend setup: run `supabase-setup.sql` in the Supabase SQL Editor.
- Note: owner edits are last-write-wins if the same shop is edited on two devices at the same time; use one device at a time or press Sync now. Photos are stored inside the shop data, so very many selfie photos will grow the database.
