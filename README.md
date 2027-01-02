# Redmine QuickBooks Online Plugin

A plugin for **Redmine** that integrates with **QuickBooks Online (QBO)** to automatically create **Time Activity entries** from billable hours logged on Issues.

When an Issue associated with a Customer is closed, the plugin generates corresponding Time Activities in QuickBooks based on the Redmine Time Entries recorded for that Issue.

---

# Disclaimer

The core functionality is implemented, but the project is **under active development**.

The `master` branch may contain unstable changes.  
For production deployments, **use a tagged release**.

---

# Compatibility

| Plugin Version | Redmine Version |
| :--- | :--- |
| Version 2026.1.0+ | Redmine 6.1 |
| Version 2.0.0+ | Redmine 5 |
| Version 1.0.0+ | Redmine 4 |
| Version 0.8.1 | Redmine 3 |

---

# Features

## Issue Billing Integration

*   Assign a **QuickBooks Customer** to a Redmine Issue.
    
*   Optionally associate a **QuickBooks Estimate** with the Issue.

*   Automatically associates a **QuickBooks Invoice** with the Issue.

*   **Macros** in an issue's subject, description or notes are filled in when it's saved, e.g. an issue template's `Estimate {{estimate}} for {{customer}}`: `{{customer}}` is the customer's name, `{{estimate}}` the estimate number and `{{invoice}}` the numbers of the issue's invoices. In a description or note they're saved as `{{estimate(1068)}}` and `{{invoice(1234)}}`, wiki macros that link the document: the editor for those who may write it, else the PDF when they may open it (a billing permission, the document is on an issue they can see, or a share-link customer's own issue), else the plain number. A macro without a value yet (no estimate linked) stays as typed and fills on a later save; in a note, which isn't saved again, it stays as typed unless the note is edited. Companion plugins add more through the `:qbo_issue_macros` hook (redmine_qbo_vehicles: `{{vehicle}}`).
    

---

## Automatic Time Activity Creation

When an Issue with an assigned Customer is closed:

*   A **Time Activity** is created in QuickBooks for each relevant Redmine Time Entry.
    
*   Time Entries are **grouped by Activity name**.
    
*   Activity names are used to **dynamically match Items in QuickBooks**.
    
*   If no matching Item exists, the activity is **skipped** and its time stays unbilled, so it's billed the next time once the Item exists.
    
*   **Labor rates** are determined by the associated QuickBooks Item.
    

---

## Employee Mapping

Redmine Users can be mapped to **QuickBooks Employees** through the **User Administration** page.

This ensures Time Activities are recorded under the correct employee in QuickBooks.

---

## Customer Management

The plugin provides basic Customer management:

*   Create Customers directly from Redmine

*   Browse every Customer on the **Customers** page: a Redmine list with phone numbers, issue counts and last update, sortable by column and paged with Redmine's own pagination (and its per-page choices)
    
*   Search Customers by **name, phone number or email** (anything with an @ is an email search): the best matches come first (click a column to sort them instead), and a single match opens that Customer
    
*   View and edit Customer information

*   On the customer page, ticking an estimate (or a redmine_qbo_vehicles vehicle) adds it to the **New issue** link and to redmine_qbo_calendar's **Add appointment** link, one of each at a time

*   The customer page's everyday actions (New issue, other plugins' links, Create Estimate, Create invoice, Receive payment) stay in its action row; less-used ones (**Payments**, **Refund**, **Edit**, **Open in QuickBooks**) are in the "..." menu at the end of the row, each shown to users with its permission
*   Estimate and invoice pages work the same way, with their actions on a line under the title: the estimate keeps **Create issues**, **Create invoice**, **PDF** and **Email** in view, and the invoice **Receive payment** or **Refund**, **PDF** and **Email**. The rest are in the "..." menu: other plugins' actions (the `:view_qbo_estimate_contextual` and `:view_qbo_invoice_contextual` hooks, e.g. Add appointment and Print label), **Parts sheet**, **Duplicate**, **Open in QuickBooks** and **Void**
    

Customers are synchronized with QuickBooks.

### Sharing an issue with the customer

**Share** on an issue (permission **Share issues with customers**) opens a link the customer can open without logging in: the issue with its history, attachments, estimate and invoices. A link lasts a month; sharing the issue again while it's valid gives the same link.

Expired links, and links whose issue was deleted, are deleted whenever a new link is made. To delete them now (or on a schedule):

```
bundle exec rake redmine_qbo:purge_customer_tokens RAILS_ENV=production
```

---

## Settings from environment variables

The Intuit app keys can come from the server instead of the plugin settings page. This is for hosting many Redmines that share one Intuit app. A variable that is set (not blank) wins over the setting, and the settings page shows that field as "Set on the server".

| Variable | Replaces |
| :--- | :--- |
| `QBO_CLIENT_ID` | Intuit QBO OAuth2 Client ID |
| `QBO_CLIENT_SECRET` | Intuit QBO OAuth2 Client Secret |
| `QBO_WEBHOOK_TOKEN` | Intuit QBO Webhook Token |
| `QBO_OAUTH_CALLBACK_URL` | The OAuth return address, normally `https://<host name>/qbo/oauth_callback` |
| `QBO_ROUTER_URL` | Where to confirm the connected company to the router. Defaults to the origin of `QBO_OAUTH_CALLBACK_URL` |
| `QBO_ROUTER_SECRET` | Signs that confirmation. Required with `QBO_OAUTH_CALLBACK_URL`; only the servers have it |

An Intuit app accepts only the return addresses registered with it. With `QBO_OAUTH_CALLBACK_URL` set, every Redmine sends Intuit the same address: a router that passes the callback on to the right Redmine's `/qbo/oauth_callback`, keeping its query (`code`, `realmId`, `state`). To tell the router where to go, the `state` then ends with `~` and this Redmine's host name setting (`<random>~acme.example.com`). The router should only forward to hosts it knows. The token exchange sends the same return address, as Intuit requires. Without the variable nothing changes.

Connecting then saves the connection only after two checks. First, the plugin reads the company's CompanyInfo with the new tokens, which proves they are for the `realmId` in the callback (that check runs without a router too). Second, it posts the company to the router's `/link`, signed with `QBO_ROUTER_SECRET`. The router links each company to one Redmine only: if another Redmine already has it, connecting stops with "already connected to another shop" and the old connection stays as it was.

Webhooks work the same way: Intuit posts to the one address registered with the app, and the router splits the events by `realmId` and forwards each Redmine its own, signed with the same webhook token. Every Redmine also ignores events for any company but the one it's connected to, with or without a router.

## Webhook Support

The plugin listens for **QuickBooks webhook events**.

Supported automation:

### Invoice Linking

Invoices containing an Issue reference (e.g. `#123`) automatically attach to the corresponding Issue.

### Customer Synchronization

Customer records are automatically updated in the local database when changes occur in QuickBooks.

### Customer Balances

A payment or invoice that syncs (its webhook, or one saved in Redmine) reads its customer again, so the customer page shows the new account balance right away. The balance is kept with the customer (it fills in on the next customer sync).

Each customer also keeps its **email, billing and shipping address, notes and sales tax status** (taxable, or **Tax exempt** as set in QuickBooks), so the customer page, the estimate and invoice editor, reminders and search don't ask QuickBooks. Changes made on the customer's Edit page are kept at once; changes made in QuickBooks arrive with its webhook or the next sync. Customers synced before these were added read them from QuickBooks until a full customer sync fills them in. The customer list has a **Sales tax** column and filter, and tax-exempt customers are marked on their page and on the estimate and invoice editor.

### Estimates, Invoices and Payments

Estimates and invoices keep their number, date, customer, total, sales tax and **man-hours** (the quantities of the labor products/services, including lines inside bundles). Payments keep their customer, date, amount and unapplied amount. These cached figures feed the business report.

### Deleted in QuickBooks

An estimate, invoice or payment deleted in QuickBooks is removed from Redmine when its webhook arrives. If that webhook was missed, the next **Full sync** of that type removes it: a full sync that finishes deletes the cached estimates, invoices and payments QuickBooks no longer has. A sync that fails part way, or reads nothing, deletes nothing, and records saved while it ran are kept. Removing an invoice also unlinks it from its issues and drops its lines' estimate badges; removing an estimate clears it from its issues. Refunds stay. Nothing is sent to QuickBooks. Before removing any, it asks QuickBooks for those records by id, so one missed between two pages of the sync isn't deleted.

**Sync changes** asks QuickBooks for what changed since that type's last sync that finished without failures (`qbo_sync_marks`), so a record that couldn't be saved is read again.

Time, line item estimates, payments and bonus credits are created with a QuickBooks `requestid` (`RedmineQbo::RequestId`), so a retry after a lost answer or a form sent twice doesn't make a second one. A refund form carries its own token for the same reason. While an issue is being billed, a named database lock (`RedmineQbo::BillingLock`) keeps a second billing of it out without locking the issue itself.

---

## Billing: Estimates, Invoices and Payments

* **Create Estimate** on an issue (its **⋯** menu at the top, with **Bill Now**, and the right-click menu of issue lists) opens a new estimate in a new tab, with the issue's customer and its values for the QuickBooks custom fields: from plugins (redmine_qbo_vehicles: VIN and mileage, and the vehicle as the first line), else from an issue custom field with the same name. It shows on issues with a customer, for users with **Write estimates**.
* **New estimate** from the customer page: Create Estimate opens the Redmine editor. The customer page no longer links to QuickBooks' estimate or payment screens; **Open in QuickBooks** (in the customer page's menu) opens their QuickBooks account page as a fallback.
* **Edit** any estimate or invoice by clicking its number on the issue, customer or vehicle page, with a **PDF** link beside it. Users who can't write estimates or invoices (and share-link customers) open the PDF from the number instead; **Update estimate sourcing notes** also opens estimates in the editor, read-only.
* **Keyboard entry**: in a line's product box, Tab picks the product the text points to (an exact name, the only match, or the only name starting with it, e.g. "lab" → Labor) and fills the line. Tabbing into the description, quantity or rate selects it, so typing replaces it. The quantity, rate and amount boxes take simple math (e.g. `33*1.3`, `(120+15)/2`; `+ - * /`, `x` for times, parentheses), worked out when you leave the box; math in the rate or amount is rounded to the nearest penny, and an amount sets the rate from the quantity. Typing `sub`, `subtotal` or `=` in a product box, then Tab or Enter, adds a subtotal there (an empty line becomes the subtotal; a line with a description keeps it and gets the subtotal after it) and moves on to the next line.
* **Duplicate** an estimate to start a similar one: same customer, lines, subtotals, custom fields and messages, dated today, with the current user as sales person.
* **Estimate templates** for common jobs: **Save as template** on the estimate editor saves its lines and messages under a name (the same name replaces that template, after a confirmation), without leaving the editor. **Insert template** adds a template's lines after the lines already filled in, so a diagnostic and a brake job can go on one estimate. Lines saved at a product's list price use its current price whenever the template is used; prices typed in by hand stay as saved; a product that's no longer active is flagged to be picked again. **Estimate templates** (customers list, and next to Insert template) lists them with their subtotal at today's prices, starts a new estimate from one, and edits or deletes them. **Edit** opens a template on the estimate editor with its name in place of the customer and dates: change its lines, messages or name, then **Save template**. Anyone with **Write estimates** can use, save and delete them.
* **Read-only once linked to an issue**: an estimate that an issue is linked to can be viewed, emailed and duplicated, but not changed by accident, so the work doesn't drift from what was quoted. The list shows a View link for these instead of Edit. Users with **Edit estimates linked to issues** get **Unlock to edit** on the estimate's page (e.g. a customer asks for changes to the estimate on a diagnostic work order): after a confirmation it opens for editing, and the issues stay linked when it's saved.
* **Editable on diagnostic work orders**: an estimate linked only to issues in the trackers chosen under **Trackers that leave linked estimates editable** (Billing settings, e.g. Diagnostic) stays editable without unlocking, so it can go on the work order as soon as it's written and be updated after talking to the tech. Its page lists the issues it stays linked to. Linking it to an issue in any other tracker makes it read-only as above.
* **Read-only once billed**: an estimate that's Converted or Closed in QuickBooks, or linked to an invoice, can't be changed here either (including redmine_qbo_lineitems' estimates once they're invoiced). Its page lists the invoices it's on; it can still be viewed, emailed and duplicated.
* **Sourcing notes** on estimate lines: a free-text note under a line's description for where the part comes from (vendor, part number, cost, ETA). They're kept in Redmine only (`qbo_estimate_line_notes`) and never sent to QuickBooks, so they're never printed or emailed. Only users with **Write estimates** or **Update estimate sourcing notes** see them, in the editor. They aren't shown on work orders, since an estimate's parts aren't always for every job on it. Duplicates and drafts keep them; invoices and templates don't. On a locked estimate (linked, billed, with bundles, or opened with only **Update estimate sourcing notes**) the lines' notes stay editable in place and **Save sourcing notes** saves just them, so notes can be changed without unlocking it.
* **Ordered / Received** on a saved estimate's part lines (not labor, nor the **services that aren't parts** in the settings): checkboxes next to the sourcing note (also on a locked estimate), saved as they're ticked without saving the estimate. They're kept with the notes in `qbo_estimate_line_notes` (who and when, shown on the badge's tooltip). Ordered lines are highlighted amber and received lines green. Ticking Received ticks Ordered; unticking Ordered unticks Received. **Write estimates** or **Update estimate sourcing notes** only.
* **Parts on order** (`/qbo_estimates/on_order`, linked from the Customers page and an estimate's Actions menu): every estimate, whatever its status, with parts marked Ordered but not Received, the longest wait first, with those parts' sourcing notes and order dates. **Write estimates** or **Update estimate sourcing notes** only.
* **Sourcing history** under a saved estimate (`qbo_estimate_journals`), like an issue's: entries people write, and every change to a line's sourcing note (old and new text), Ordered and Received, with who and when. Each change names the line by its number and product at the time. Changes made in a row are shown as one entry. **Add** saves an entry alone; Save and **Save sourcing notes** save what's typed too. Also on a locked estimate. Kept in Redmine only and never sent to QuickBooks, printed or emailed. Entries can't be edited or deleted; they go when the estimate is deleted in QuickBooks. They also show on the overall activity page and in the user's activity, as **Estimate sourcing**. **Write estimates** or **Update estimate sourcing notes** only.
* **Parts sheet** (`RedmineQboBilling::PartsSheetPdf`): a printable PDF to order an estimate's parts from. It lists the parts in estimate order (labor, services and note lines left out, no prices), each with its quantity, description, SKU and sourcing note, or a blank line to write a source in, plus Ordered and Received checkboxes, printed ticked with the date for parts marked on the estimate. The header names the customer and work orders, counts the parts received and ordered, shows other plugins' stamps (`:qbo_parts_sheet_stamps`, e.g. redmine_qbo_calendar's SCHEDULED and the next appointment), and has a QR code that opens the estimate. **Write estimates** or **Update estimate sourcing notes** only.
* **Create issues** from an estimate's labor lines (moved here from redmine_qbo_calendar): each line with one of the **labor products/services** (e.g. Labor) becomes an issue with the line's description as subject and its quantity as estimated hours. Pick the project, trackers, templates and shared custom fields first. Lines already turned into issues can't be created twice, and issues from the same estimate are related to each other. Creating issues marks a pending estimate **Accepted** in QuickBooks (dated today), since the work is going ahead; estimates that are already accepted, closed, converted or rejected keep their status. Users with **Write estimates** can also mark an unbilled estimate **Pending**, **Accepted** or **Rejected** from its actions menu or the follow-up lists. Opened from an appointment, the issues get the appointment's dates, technician and vehicle.
* **Email** the estimate with QuickBooks' own estimate email, with **Save and send** or the Email link.
* The page follows QuickBooks' estimate screen: customer, customer email, billing address, estimate date, expiration date, estimate number, then the product/service lines (#, product/service, description, qty, rate, amount, tax), the message displayed on the estimate, the memo, and the totals.
* Lines work like QuickBooks: the product list opens when the box is clicked, picking a product fills in its description, rate and tax, typing an amount works out the rate, a spare empty line is always at the bottom, and lines are reordered by dragging them by the handle. Holding a dragged line near the top of the window, or just above the Save bar, scrolls the page, so a line can be moved past what's on screen.
* A line with a description but no product or rate is saved as a description-only line, e.g. the estimate notes on the first line.
* **Add subtotal** puts a subtotal line after the last filled line. A subtotal totals the lines above it, back to the previous subtotal, and can be dragged like any line. It's saved the way QuickBooks saves subtotals from its own screen, as a line reading "Subtotal: $342.60" that prints where it was placed, so the PDF keeps its layout.
* Sales tax is worked out by QuickBooks when the estimate is saved. Until then it's estimated, shown with ≈ and taken after the discount like QuickBooks does. A saved document uses its own rate (the tax QuickBooks charged over what it taxed). Anything else uses the **Sales tax rate** setting, or, left blank, the rate QuickBooks charged on the latest taxed invoice or estimate (cached for 12 hours). Customers QuickBooks marks not taxable get no tax.

### Invoices

* **Create invoice** on an estimate's page makes an invoice from it (customer, lines, subtotals, custom fields), like QuickBooks' "Create invoice". **Create invoice** on the customer page starts a blank one, and the Edit link next to each invoice on the customer page opens it.
* **Import time & estimates** lists the customer's billable QuickBooks time (the time activities redmine_qbo makes from an issue's time entries) and their open estimates (e.g. the ones redmine_qbo_lineitems makes for parts that weren't quoted).
  * One at a time: one time entry or one estimate per **Add to invoice**, and at most one line for the time to replace (adding several at once had to guess which time replaced which line, and jumbled them). The panel stays open after adding, and what was added drops off its lists.
  * Tick the time to bill and, under **Replace this line**, the line it takes the place of (e.g. the estimate's labor line for that job). Only lines with one of the **labor products/services** from the plugin settings are offered there. With none ticked, the time goes after the last filled line.
  * The replaced line's estimate number and hours stay with the time and show under its quantity with the difference (**E1044: 3 +0.5**, or **Est. 3 +0.5** when the line wasn't from an estimate), also on the saved invoice. They're kept in Redmine only (`qbo_invoice_line_sources.estimated_quantity`) and never sent to QuickBooks. Invoices saved before this have none.
  * A ticked estimate goes right after the time for the same issue: a redmine_qbo_lineitems estimate starting "Added from: Install #116: …" lands after the time for #116, without that note line, since the time line already names the issue. Estimates with no matching time keep the note and go at the end.
  * **Undo import** takes back the last one added, until the invoice is saved.
  * A time line removed from the form (its remove button or Clear lines) goes back on the import list. Time already billed on a saved invoice isn't Billable in QuickBooks, so it's rebuilt from the line (no date or employee); saving the invoice without it unlinks it and QuickBooks makes it billable again.
  * Time and estimates older than **Import time and estimates from the last (days)** (Billing settings, default 30) are hidden, since time entries are made for every work log and not all of it is billed. **Show older than 30 days (n)** at the top of the panel shows them.
* **Where each line came from**: a line that bills a time activity shows a **Time** tag, and a line taken from an estimate (made from it, or imported) shows the estimate's number, e.g. **E1044**, on every line but subtotals. QuickBooks keeps only the invoice-level link to an estimate (it drops line-level ones), so the estimate line each invoice line came from is kept in Redmine, saved each time the editor saves the invoice. Invoices saved before this, or made in QuickBooks, have no estimate tags.
* **An estimate is billed once**: an estimate that's on an invoice (linked to one, or closed) or was rejected can't be made into an invoice or imported, and its page shows the invoice it's billed on. This is checked against QuickBooks again when the invoice is saved, so an estimate invoiced meanwhile (in another tab, by someone else, or in QuickBooks) stops the save.
* Time lines are linked to their time activities, so QuickBooks marks the time as billed. Estimates the invoice was made from, or imported into it, are linked and closed when it's saved.
* **Custom fields from the work orders**: the issues behind an invoice are the ones its time lines and lineitems estimates name. Plugins can fill custom fields from them when they're imported, and block a save (e.g. redmine_qbo_vehicles fills the VIN and mileage and allows one vehicle per invoice). On its own, redmine_qbo leaves the boxes as typed.
* **Sales person**: an invoice credits the sales person on the estimate it was made from (the first linked estimate that names one); if none does, the user who writes the invoice.
* Invoices show their status, worked out from the balance and due date like QuickBooks' invoice list: **Paid**, **Partially paid**, **Overdue**, **Open** or **Voided** (a zero total and balance, so a $0 invoice shows it too), on the customer page's invoice list and the invoice page. A paid invoice shows when it was paid in full (the later of its date and the last payment or credit memo applied to it): on the customer page's list, **Paid** when it was paid the day it was written, or **Paid +3d** when it was paid in full 3 days after its date, with the date when hovering over it; on the invoice page, the date (e.g. **Paid 11/03/2026**).
* **Void** (users with **Void invoices**): after a confirmation the invoice is voided in QuickBooks, which keeps it with its lines but zeroes its amounts and notes "Voided" in its memo, and reopens the estimates it was made from so they can be billed again. Its time stays billed in QuickBooks. A voided invoice opens read-only, without Void or Email, and can't be saved over. An invoice with a payment applied has no Void link: take the payment off (or refund it) in QuickBooks first.
* Invoices with a payment applied open read-only. The due date is left to QuickBooks (from the customer's terms) unless one is picked. The "default message shown on invoices" fills in the message.

### Payments

* **Receive payment** on the customer page or on an unpaid invoice: the customer, payment date, payment method (QuickBooks' list: Cash, Check...), reference number (e.g. the check number), amount and a memo.
* Tick open invoices to fill in the amount (their open balances added up) and pay just those; the header box ticks them all.
* With none ticked, the payment is applied to the customer's open invoices **oldest first**, like QuickBooks does; the page shows how it will be split as the amount is typed, and it's worked out again from QuickBooks when saving. Anything more than the open balances stays as a credit.
* Tick **Deposit** to keep the whole payment as a credit on the customer's account without paying any invoice (also what happens when there are no open invoices).
* The saved payment's page shows where it was applied and has **Print**, QuickBooks' payment PDF.
* **Payments** on the customer page lists all of the customer's payments from QuickBooks, newest first: date, method, reference no., the invoices each was applied to (or Deposit), memo, amount and what's still unapplied, with totals. Each date opens the payment's page and **Print** opens its PDF.

### Refunds

Refunds for canceled orders and returned parts, following SOP-OPS-014, so they don't have to be made in QuickBooks:

* **Refund** on the customer page. Pick the canceled order's estimate: its parts (the lines that aren't labor, including those in bundles, before tax) fill in the amount the restocking fee is worked out on, and can be changed (e.g. only some parts are returned). Labor carries no fee.
* Choose how the money goes back: **Company check** (with its number) or **Card** (a partial refund on the terminal). There are no cash refunds. The page shows the customer's credit, the fee and the exact amount to refund.
* **Refund** then, in QuickBooks:
  1. makes the restocking fee invoice, its line showing the math ("Restocking fee: 30% × $307.99 parts on E1068 = $92.40"), and pays it from the customer's credit, oldest first (unless QuickBooks already applied the credit to it on its own);
  2. records the rest of the credit as a refund with the category **Accounts Receivable**, from the bank account in the settings, described "Refund for deposit on E1068": a **Check** for a check, an **Expense** for a card refund;
  3. applies the customer's remaining credit to that check or expense, so the deposit, the fee invoice and the refund reconcile, and reads back the customer's balance (it should be $0.00).
* As ticked on the page, it also marks the estimate **Rejected**, sets the order's work orders to the canceled status with the reason as a note, and has QuickBooks email the customer the restocking fee invoice, like estimates and invoices. Its message explains the fee and the amount refunded, with the restocking fee terms. QuickBooks can't email a check or an expense, so a refund with no fee sends no email, and the page says so.
* Each refund has its own page, listed on the customer page: what was refunded and how, with the fee invoice (opened in Redmine), a **PDF** of the refund (QuickBooks has no PDF of a check or an expense), the fee invoice's PDF, and **Email the customer** to have QuickBooks send the fee invoice again (only when there's a fee invoice). If a QuickBooks step fails, the refund stops there and its page says which step and what was already done, to finish in QuickBooks.
* It refunds all of the customer's remaining credit held as unapplied payments. Credit held as credit memos isn't refunded here.

#### Refunding a paid invoice

Completed work that's billed and paid in full is refunded from its invoice, with a QuickBooks **Refund Receipt**, the way QuickBooks refunds a paid sale:

* **Refund** on a paid-in-full invoice (or pick it under **Paid invoice** on the customer's Refund page). The invoice's lines are listed (bundles opened up into their lines), each marked parts or labor, with what earlier refunds already took of it. Tick the lines to refund and change the **quantity** (e.g. 2 of 4 parts returned) or the **amount** (a partial refund, e.g. some of the labor). A line can't be refunded, over one or more refunds, for more than it was billed.
* **Restocking fee** is optional: when ticked, it's the rate in the settings of the *parts* refunded. Labor carries no fee, so a refund of labor alone has none. Leave it off when the parts aren't coming back.
* The page shows the lines, the invoice discount's share (if it had one), the estimated sales tax refunded, the fee and the refund. Choose **Company check** (with its number) or **Card**.
* **Refund** records the refund receipt in QuickBooks: the refunded lines with their products/services and tax codes (so the income and sales tax come back off the books; QuickBooks works out the tax), the discount's share, the fee as a negative line with the restocking fee product/service, paid out of the refund check or card refund account in the settings, with the payment method (a QuickBooks payment method named Check, or one with Card/Visa/Mastercard/Amex/Discover in its name) and the check number. The invoice stays as it is, paid.
* As ticked on the page, it also notes the refund on the invoice's work orders (their status is left alone) and has QuickBooks email the customer the refund receipt, like estimates and invoices. Its message names the invoice and, when a fee was charged, the restocking fee terms. The refund's page and PDF list the lines refunded, and show the refund receipt's exact total: refund exactly that. **Email the customer** on the refund's page sends the receipt again.

### Business report

**Business report** in the top menu compares, for a period (this or last week, month, quarter or year, or custom dates; weeks start on the day set in Redmine's *Start calendars on* setting, Monday when it follows the language):

* **Sales**: estimates written, invoices written, invoices paid in full (on the day each was paid in full) and payments received (totals and counts), invoiced vs. estimated, collected vs. invoiced, and what's still owed on those invoices. Estimates and invoices are without sales tax (QuickBooks' tax on each is cached with it); payments are as received, so collected vs. invoiced compares them with the invoices' totals with tax.
* **Sales tax**: **tax invoiced**, the sales tax on invoices dated in the period, paid or not (accrual), and **tax collected**, the sales tax on invoices paid in full in the period, counted on the day each was paid in full (cash), each with how many invoices carried tax, a line chart and a month-by-month table. A partly paid invoice's tax counts as collected once it's paid in full. Only invoices are counted: sales receipts, refund receipts and credit memos aren't kept in Redmine, so file sales tax from QuickBooks' *Sales Tax Liability* report.
* **Hours**: estimated hours on estimates, issues' estimated time, invoiced hours on invoices and time spent, with spent vs. estimated, and the **cost performance index** (CPI = invoiced hours ÷ spent hours): green at 1.00 or more, yellow below 1, red below 0.80. Each month shows its CPI too.
* **Charts**: above each set of bars, a line chart of the same figures in the same colors (Chart.js 4.5.1, MIT licensed, bundled with the plugin in assets/javascripts so it doesn't clash with other plugins' copies such as redmine_indicator's Chart.js 2), with a point per day for a week, per week for up to about three months, and per month beyond. Hovering a point shows its figures. **Compare with last year** adds last year's lines, dashed and faded, without reloading: days and weeks go back 52 weeks so weekdays line up, months go back to the same month. Clicking a figure in the legend hides it (and its last-year line); clicking *last year* stops comparing. Today's line stops at today.
* **By month**: every sales and hours figure month by month, with totals (the sales tax has its own table).
* **Projects**: pick one or more open projects (Ctrl/Cmd-click; closed and archived projects aren't listed) to count only their issues' estimated time and spent time, in the totals, charts and months; none picked counts every project. Estimates, invoices and payments have no project in QuickBooks, so they always cover the whole business (as do the CPI's invoiced hours). **Remember these projects** saves the choice in your Redmine preferences, and the report opens with it until you save another (saving none goes back to every project).

Estimates, invoices and payments count by their QuickBooks date; invoices paid in full and tax collected by the day each invoice was paid in full. Issues' estimated time counts issues created in the period, leaving out parents so subtasks aren't counted twice. Spent time counts time logged in the period. While estimates, invoices or payments are syncing, the report says so (with how many have been read) and refreshes every 30 seconds; the settings page's Synchronization table shows the same per type. Estimates and invoices synced before these figures were added have no total, hours or sales tax, and paid invoices no paid-in-full day, until a full sync (the report says how many); run one again after changing the labor products/services.

### QuickBooks custom fields

Nothing is configured in Redmine. The plugin reads QuickBooks' sales form settings, and the custom fields on the 20 most recently changed estimates, and shows them on the estimate/invoice editor:

* Every enabled **text** custom field gets a box in the editor's header (e.g. "Crew #"), saved to that field. Plugins can suggest values and fill them in (e.g. redmine_qbo_vehicles: the VIN and Mileage fields).
* A text field whose name contains **Sales** or **Rep** (e.g. "Sales Person", "Salesperson", "Sales Rep") gets the name of the Redmine user who creates the estimate. Editing an estimate keeps its sales person.

QuickBooks only shares its first three **text** custom fields with apps; dropdown custom fields can't be read or filled in. If your sales person field is a dropdown, change it to a text field in QuickBooks (Settings → Custom fields).

Newer QuickBooks custom fields (made under Settings → Custom fields) aren't listed in QuickBooks' settings, so the plugin asks QuickBooks for all custom fields on estimates and finds them on the most recently changed ones. If a new field isn't found, fill it in on one estimate in QuickBooks, then refresh.

The settings are read once an hour (every five minutes while no custom fields are found). After adding or renaming a custom field in QuickBooks, an administrator can use **Refresh QuickBooks fields** on the estimate page, which also lists the fields QuickBooks shares. Newer QuickBooks custom fields (e.g. on Advanced and sandbox companies) may not be listed in its settings; they're found once they're filled in on at least one estimate.

Estimate numbers can't be typed. QuickBooks numbers new estimates; when its "Custom transaction numbers" setting is on, the next number is filled in when the estimate is created. The "default message shown on estimates" fills in the message on new estimates.

### Products/services and accounts

Administration → Items lists the QuickBooks product/service list (synced from QuickBooks, and pushed back when an item is added or edited here). Accounts are reached from there. The plugin settings show the counts, the default income account for new items, and Sync buttons. These moved here from redmine_qbo_lineitems with the same URLs.

### What is left to QuickBooks

* Estimates with bundles open read-only, so a bundle can't be broken apart by accident.
* The sales person box is read-only: it shows who created the estimate.
* Discounts on an estimate are kept as they are; they can't be edited here.
* If an estimate was changed in QuickBooks after it was opened in Redmine, saving stops and asks to reload it, so nobody's changes are overwritten.

### Billing Settings and Permissions

1. Permissions

    1. Navigate to Administration -> Roles and permissions.
    2. Assign these global permissions as needed:
        * **Write estimates**: create and edit estimates
        * **Update estimate sourcing notes**: open estimates read-only to change their sourcing notes, add to their sourcing history, mark parts Ordered / Received and print the parts sheet, without being able to change the estimate. Estimate links open the editor for them, as for Write estimates
        * **Edit estimates linked to issues**: unlock an estimate an issue is linked to and change it (on top of Write estimates)
        * **Email estimates**: email estimates to customers (Save and send, and the Email link)
        * **Create issues from estimates**: the Create issues page (was redmine_qbo_calendar's "Create issues from appointment estimates"). Each labor line becomes an issue:
            * **Jobs:** a subtotal line ends a job. Parts and notes belong to the labor line before them, or to the job's first labor line when they come before it (parts first, then labor). Notes at the top of the estimate (e.g. the diagnosis) go with every job. With parts first and no subtotal between two jobs the page warns that some parts may be under the wrong job.
            * **Description:** the template's (or the default) description, then "From the estimate": the notes and the job's parts. A template can place them itself with `{{estimate_notes}}` and `{{estimate_parts}}` (filled once, when the issue is created).
            * **Subject:** the labor line's description; for a named labor service (anything but "Labor", e.g. Standard Alignment) its name, with the line's description added to the notes.
            * **Template matching** (with redmine_issue_templates): a template whose note has a line like `Match: ball joints, tf jl ball joints` is preselected, with its tracker, when the labor line's name or text, or its parts' product names, contain one of the phrases (whole words, ignoring case, punctuation and plural "s"). The longest phrase wins, so a "TF JL Ball Joints" part picks the JL template over a plain "ball joints" one.
        * **View payments**: a customer's Payments list, the payment page and its PDF
        * **Receive payments**: the Receive payment page, plus everything View payments allows
        * **View business reports**: the Business report
        * **Write invoices**: create and edit invoices, and import time and estimates into them
        * **Email invoices**: email invoices to customers
        * **Edit partially paid invoices** / **Edit paid invoices**: unlock an invoice with a payment applied and change it, never below what's been paid (on top of Write invoices). An unlocked invoice with a payment has **Zero the balance** beside the discount: it fills in the dollar discount that brings the total, tax included, down to the amount paid (at the exact percent QuickBooks taxed it at).
        * **Void invoices**: the Void link on the invoice page (on top of Write invoices)
        * **Issue refunds**: the Refund page (customer credit) and refunds of paid invoices, refunds and their PDFs
        * **Share issues with customers**: the Share link on issues (see Sharing an issue with the customer)

    Estimate and invoice PDFs follow these permissions: any estimate with **View customers**, **Write estimates** or **Update estimate sourcing notes**; any invoice with **View customers**, **Write invoices**, **View payments**, **Receive payments** or **Issue refunds**. Other users open only the estimates and invoices attached to issues they can see (the issue page links to them), and a shared link opens only that issue's.

2. Settings (Administration -> Plugins -> Configure)
    * **Estimates expire after (days)**: new estimates get an expiration date this many days after the estimate date (e.g. 30). Leave blank for none.
    * **Flag estimates to follow up** (off by default): lists estimates still pending in QuickBooks between **Follow up after** (25) and **Stop after** (60) days old. Users with **Write estimates** see everyone's on the Drafts page (`/qbo_drafts`) and their own in the **My estimates to follow up** My page block, matched by the QuickBooks sales person field. Run a full estimate sync once after upgrading to fill in the sales person on older estimates. Estimates made by redmine_qbo_lineitems aren't listed, and **No follow-up needed** / **Follow up again** (on the lists and in the estimate's Actions menu) switches any pending estimate.
    * **Sales tax rate**: the percent the estimate and invoice editor estimates sales tax with until QuickBooks works it out on save. Leave blank to use the rate learned from the latest taxed invoice or estimate (shown beside the box).
    * **Import time and estimates from the last (days)**: the invoice import hides billable time and open estimates older than this (default 30; they can still be shown). 0 shows everything.
    * **Labor products/services** (e.g. Labor): one list used three ways. An estimate's lines with them can become issues (their quantities are also the estimate's labor hours, which an appointment's hours can't be less than); an invoice's lines with them are offered under Replace these lines when time is imported; and their quantities are the hours on estimates and invoices in the business report. While none are chosen, products/services named Labor are used.
    * **Services that aren't parts** (e.g. Alignment): products/services left off parts sheets, with no Ordered / Received boxes. Everything else but labor is a part. QuickBooks' own type isn't used, since products added on the fly are saved as Services. None are chosen at first.
    * **Issues from estimates**: the default project and the default tracker.
    * **Refunds**: the restocking fee (SOP-OPS-014: 30%) and the product/service on its invoice or refund receipt line (e.g. a "Restocking Fee" service, which sets the income account), the bank accounts refund checks and card refunds come out of (blank: the first bank account), and the status canceled work orders are set to (blank: a closed status named Canceled).
    * Item and account counts, the default income account and their syncs are under Synchronization.

3. Writing an estimate

    1. Open the customer and click **Create Estimate**.
    2. Fill in the lines. Type in the product/service box or click it to pick from the list.
    3. Click **Save**, or **Save and send** to email it to the customer email.

## Staff guide in the wiki

The plugin ships a how-to guide for shop staff as Markdown files in [doc/](doc/) (customers, work orders, estimates, invoices, payments, refunds, the business report, troubleshooting). The text always matches the installed plugin; nothing is copied into the wiki.

* Put `{{qbo_doc_index}}` on any wiki page (e.g. *Staff guide*): it lists every plugin's pages, and each opens in that project's wiki at `/projects/<project>/guide/qbo/invoices`, with the plugin's other pages in the sidebar and previous/next links. Nothing else needs setting up. `{{qbo_doc_index(vehicles)}}` lists one plugin's pages. `/projects/<project>/guide` lists them all.
* `{{qbo_doc(qbo/invoices)}}` shows one page (`doc/06-invoices.md`) inside a wiki page of your own, e.g. with the shop's notes around it. The index and other pages' links then go to that wiki page instead.

Anyone who may read a project's wiki may read its guide pages. Links between pages (`[Invoices](06-invoices.md#voiding)`, or `[Intake](doc:vehicles/intake)` to another plugin's) follow the same rule. `{{qbo_value(bonus.goal_hours)}}` shows a figure from a plugin's settings (in any wiki page too), given by the `:qbo_doc_values` hook below, so the guide never goes stale when the settings change. Images are taken from the plugin's `assets/` folder by a path relative to the doc file (e.g. `../assets/images/docs/editor.png`), so they also preview in the repository. Files are named `NN-page.md`: the number orders the index and isn't part of the page's name. Keep each paragraph and list item on one line: Redmine's CommonMark turns line breaks into breaks on the page. Companion plugins add their own `doc/` folder through the `:qbo_docs` hook below. A plugin also adds to another plugin's page with `doc/extends/<guide>/<page>.md` (e.g. redmine_qbo_vehicles' `doc/extends/qbo/invoices.md`, its VIN and mileage section): it's shown at the end of that page while the plugin is installed, so each page only describes its own plugin, and a shop without the plugin never reads about it. Links in the docs may use lowercase anchors (`#deposits-and-credit`), as Markdown previews do; they're matched to Redmine's heading anchors.

## Plugin Hooks

The plugin exposes several hooks for extending functionality through companion plugins.

Example:

`redmine_qbo_vehicles`  
Adds support for tracking **customer vehicles** associated with Issues.

Available hooks:

|Type|Hook|Note
|--|--|--|
View Hook|:view_customers_show_contextual, { customer: @customer } | Used to add action links to the customer page's action area, under the title (return links styled like Redmine's, e.g. `link_to sprite_icon('add', 'Label'), path, class: 'icon icon-add'`). Replaces `customer_actions_top` / `customer_actions_bottom`
View Hook|:pdf_left, { issue: issue }  | Used to add text to left side of PDF
View Hook|:pdf_right, { issue: issue }  | Used to add text to right side of PDF
View Hook|:show_customer_view_right, { customer: customer } | Used to show partials on right side of customer view
Hook| :qbo_additional_entities | Used to add additional entites to be processed by the WebhookProcessJob
Hook| :qbo_full_sync | Used to add a Class to be called by the QboSyncDispatcher. Each class also gets a row in the Synchronization table on the plugin's settings page (record count, last change, Sync button), set by its `qbo_sync` call: `qbo_sync push: false, label: :locale_key, list_path: :route_helper, sync_path: :route_helper, position: 80`. All but `push` are optional; without `sync_path` the button calls the class's `sync` through `qbo/sync/:entity`. redmine_qbo's rows are positions 10-70 (default 100)
View Hook|:view_qbo_sync_settings, { settings: } | Draw your plugin's sync options under the Synchronization table; fields named `settings[...]` are saved with redmine_qbo's settings (`Setting.plugin_redmine_qbo`)
Hook|:qbo_billing_issue_values, { issues: } | Return `{ field_id => { issue_id => value } }` (QuickBooks custom field id; find yours with `RedmineQboBilling::Company.custom_field_matching(/name/)`) for the work orders behind an invoice, e.g. redmine_qbo_vehicles' VIN and mileage. They're given to the editor with imported time and estimates (the `qbo:imported` event) and put on redmine_qbo_lineitems' estimates
Hook|:qbo_bill_issue, { issue: } | Called when someone clicks **Bill Now** on an issue, to bill what your plugin has on it so far without closing it. Queue a job for it and return true, or nil when there's nothing to bill. The issue has a customer and QuickBooks is connected; its assignee may not be linked to an employee (redmine_qbo_lineitems: the unbilled line items)
Hook|:qbo_billing_validate, { document:, form:, issues: } | Return an error message (or several) to stop an estimate or invoice from saving, e.g. redmine_qbo_vehicles: one vehicle per invoice
Hook|:qbo_billing_issue_defaults, { estimate:, params:, parent_issue: } | Return `start_date`, `due_date`, `assignee`, `project`, `description`, `return_path`, `return_label`, plus any values your own fields need, for issues created from an estimate (redmine_qbo_calendar, when opened from an appointment; redmine_qbo_vehicles: the parent's or appointment's vehicle). Every plugin's hash is merged
Hook|:qbo_billing_build_issue, { issue:, estimate:, defaults:, parent: } | Set your plugin's own fields on each issue created from an estimate, before it's saved; `parent` is the parent issue, if any (redmine_qbo_vehicles sets the vehicle: the one in `defaults`, the customer's vehicle whose VIN is on the estimate, or the parent's)
View|:view_qbo_estimate_issues_form, { estimate:, defaults:, project: } | Draw your plugin's fields on the Create issues from estimate page, applied to every issue. Name them `issue_plugin_fields[name]`; the posted values reach `:qbo_billing_build_issue` in `defaults` (redmine_qbo_vehicles: the Vehicle, preselected from the estimate's VIN)
Hook|:qbo_billing_issues_created, { estimate:, issues:, params: } | Called after issues are created from an estimate
Hook|:qbo_estimate_part_received, { estimate_id:, all_received: } | Called when a part on an estimate is marked Received. `all_received.call` is true when every part on it is; it reads the estimate from QuickBooks, so call it only when the answer matters. Return a message (or several) to show the user, or nil (redmine_qbo_calendar: sets the estimate's appointments to the status in its settings)
Hook|:print_agents_documents | Called by redmine_print_agents, when it's installed: answers with the PDFs its **Print** button sends to an office printer (estimates, invoices, payment receipts, refunds, parts sheets), who may print each, and how it's made (`RedmineQboBilling::Hooks::PrintDocumentsHookListener`)
Hook|:qbo_parts_sheet_stamps, { estimate_id:, customer_id: } | Return a string (or a list of them) to stamp in bold boxes on an estimate's parts sheet header (redmine_qbo_calendar: `SCHEDULED Thu Dec 18, 8:00 AM`, the next appointment)
Hook|:qbo_issue_estimate_lines, { issue: } | Return a description (or several) to start an estimate made from an issue with, as note lines at the top (redmine_qbo_vehicles: the issue's vehicle)
Hook|:qbo_billing_field_defaults, { customer:, issues: } | Return `{ field_id => value }` for a document's work orders: used when an invoice is made from an estimate, for the fields it leaves blank. Also used for an estimate started from an issue; other new estimates and invoices start blank (redmine_qbo_vehicles: the work orders' VIN and highest mileage)
Hook|:qbo_billing_field_options, { customer: } | Return `{ field_id => [{ value:, label: }, ...] }` to suggest in the editor's custom field boxes for a customer (redmine_qbo_vehicles: the customer's vehicles for the VIN box)
View|:view_qbo_estimate_form_bottom, { form:, document: } | Add your plugin's script to the estimate/invoice editor. It can use `window.qboEditor` (`field(id)`, `fieldNamed(/name/)`, `setFieldOptions(id, options)`) and listen for `qbo:customer-changed` and `qbo:imported` on the form (redmine_qbo_vehicles fills the VIN and mileage)
View|checkboxes with `data-ticked-field="field"`, links with `data-ticked-params` on the customer page | Ticking a box adds its value to every link with `data-ticked-params`, named by that format: `issue[%s]` for the New issue link, `%s` for a plain param (e.g. redmine_qbo_calendar's Add appointment link). One box per field (redmine_qbo's estimates: `estimate_id`, redmine_qbo_vehicles' vehicles: `vehicle_id`)
Hook|:qbo_issue_macros, { issue: } | Return `{ 'name' => text }` to fill `{{name}}` in an issue's subject, description and notes when they're saved (redmine_qbo_vehicles: `{{vehicle}}`). Leave a name out, or give nil, while it has no value; the macro then waits for a later save
Hook|:qbo_billing_issue_carry_params | Return names of request params the Create issues from estimate page keeps through its form (redmine_qbo_calendar: `appointment_id`)
Hook|:qbo_mail_settings | Return `shop_name` for documents such as the refund PDF (redmine_qbo_reminders: its shop name). Blank falls back to Redmine's title. Customer emails go out from QuickBooks, so other keys are ignored
View Hook|:view_qbo_estimate_header, { estimate_id:, customer_id:, doc_number: } | Show something about a saved estimate under its title on the estimate page (redmine_qbo_calendar: its appointment's date and status)
View Hook|:view_qbo_estimate_contextual, { estimate_id:, customer_id:, custom_fields:, doc_number: } | Adds links to an estimate page's action area (e.g. redmine_qbo_calendar's Add appointment); `custom_fields` is `{ field_id => value }`
Hook|:qbo_wiki_macros | Return `{ label:, before:, after:, example:, fields: }` (or a list of them) to add your plugin's wiki macros to the toolbar's Insert menu. `before` and `after` go around the cursor or the selected text; leave `after` out for a whole macro. `fields` limits it to `'issue'` (descriptions, notes and their templates), `'issue_template'` or `'wiki'` text; leave it out for everywhere, e.g. redmine_qbo_vehicles' `{ label: "This issue's vehicle", before: '{{vehicle}}', fields: 'issue' }`
Hook|:qbo_docs | Return `{ name:, title:, plugin:, position: }` to add your plugin's staff guide to the wiki macros (see Staff guide in the wiki): its pages are read from the plugin's `doc/` folder (give `path:` for another) and shown with `{{qbo_doc(name/page)}}`. `position` orders the index (redmine_qbo is 0; default 100), e.g. `{ name: 'vehicles', title: 'Vehicles', plugin: :redmine_qbo_vehicles, position: 20 }`
Hook|:qbo_doc_values | Return `{ 'name' => 'text' }`: figures from your plugin's settings, formatted for reading, for `{{qbo_value(name)}}` in the staff guide, e.g. redmine_qbo_bonus' `{ 'bonus.goal_hours' => '110', 'bonus.technician_amount' => '$100.00' }`. Prefix the names with your guide's name
View Hook|:view_qbo_invoice_contextual, { invoice_id:, customer_id:, doc_number: } | Adds links to an invoice page's action area (e.g. redmine_qbo_labels' Print label)
View Hook|:view_qbo_footer | Add to the page footer, after the last sync and left of Redmine's "Powered by" (redmine_about: the website and the image's version)
View Hook|:view_send_to_links, { url:, title:, permissions: } | Add a way to send a link to an estimate, invoice or draft to someone, on its page and in the drafts list (redmine_chat's **Send to…**). `permissions`: any of these opens it. Estimates and invoices link to `estimates/doc?id=` and `invoices/doc?id=`, which open the editor, or the PDF for those who can't write them. A general name, so other plugins can call it for their own pages

Other plugins create estimates with `RedmineQboBilling::EstimateWriter.create_estimate(customer:, lines:, private_note:, custom_fields:, user:)`; `custom_fields` is `{ field_id => value }`, and each line is a hash of `description`, `item_id`, `quantity`, `rate` and `taxable`. When the customer has nothing to answer (work already agreed to), call `RedmineQboBilling::EstimateFollowUps.skip(estimate.id)` with the saved estimate, so it isn't listed to follow up.

---

# Screenshots

All names and figures are made up.

<table>
<tr><td width="50%"><img src="Screenshots/issue.png" alt="An issue with its customer, estimate and invoice, and Bill Now / Share"><br><sub>An issue with its customer, estimate and invoice, and Bill Now / Share</sub></td><td width="50%"><img src="Screenshots/issue_form.png" alt="The customer and estimate on the issue form"><br><sub>The customer and estimate on the issue form</sub></td></tr>
<tr><td width="50%"><img src="Screenshots/issue_list.png" alt="The Customer column in issue lists"><br><sub>The Customer column in issue lists</sub></td><td width="50%"><img src="Screenshots/customers.png" alt="Customers, searchable by name or phone"><br><sub>Customers, searchable by name or phone</sub></td></tr>
<tr><td width="50%"><img src="Screenshots/customer.png" alt="A customer: QuickBooks details, estimates and invoices"><br><sub>A customer: QuickBooks details, estimates and invoices</sub></td><td width="50%"><img src="Screenshots/estimate_editor.png" alt="Writing an estimate"><br><sub>Writing an estimate</sub></td></tr>
<tr><td width="50%"><img src="Screenshots/estimate_linked_unlock.png" alt="An estimate linked to an issue, with Unlock to edit"><br><sub>An estimate linked to an issue, with Unlock to edit</sub></td><td width="50%"><img src="Screenshots/issues_from_estimate.png" alt="Creating issues from an estimate"><br><sub>Creating issues from an estimate</sub></td></tr>
<tr><td width="50%"><img src="Screenshots/invoice_editor.png" alt="Writing an invoice"><br><sub>Writing an invoice</sub></td><td width="50%"><img src="Screenshots/receive_payment.png" alt="Receiving a payment"><br><sub>Receiving a payment</sub></td></tr>
<tr><td width="50%"><img src="Screenshots/payment.png" alt="A payment and the invoices it paid"><br><sub>A payment and the invoices it paid</sub></td><td width="50%"><img src="Screenshots/business_report.png" alt="The business report"><br><sub>The business report</sub></td></tr>
<tr><td width="50%"><img src="Screenshots/plugin_config.png" alt="Plugin settings"><br><sub>Plugin settings</sub></td><td width="50%"><img src="Screenshots/user_edit.png" alt="Linking a user to a QuickBooks employee"><br><sub>Linking a user to a QuickBooks employee</sub></td></tr>
</table>

---

# Prerequisites

Before installing the plugin:

1.  Create a QuickBooks developer account:
    

[https://developer.intuit.com/](https://developer.intuit.com/)

2.  Create an **Intuit application** to obtain:
    

*   Client ID
    
*   Client Secret
    

3.  Configure the QuickBooks webhook endpoint:
    

https://redmine.yourdomain.com/qbo/webhook

---

# Installation

## 1. Clone the Plugin

Install the plugin into your Redmine plugins directory.

```bash
cd /path/to/redmine/plugins  
git clone https://github.com/rickbarrette/redmine_qbo.git  
cd redmine_qbo  
git checkout <tag>
```

Use a **tagged release** for stability.

---

## 2. Install Dependencies

```bash
bundle install
```

Required for **Redmine 6 / Rails 7 compatibility**.

---

## 3. Run Database Migrations

```bash
bundle exec rake redmine:plugins:migrate RAILS_ENV=production
```

---

## 4. Restart Redmine

Restart your Redmine server so the plugin and hooks are loaded.

---

# Configuration

1.  Navigate to:
    

Administration → Plugins → Configure

2.  Enter your **QuickBooks Client ID and Client Secret**.
    
3.  Save the configuration.
    
4.  Click **Authenticate** to complete the OAuth connection with QuickBooks Online.
    

Once authentication succeeds, the plugin performs an **initial synchronization**.

The settings page has three sections:

* **QuickBooks connection**: client ID and secret, webhook token, sandbox, when the access token expires, and Connect to QuickBooks.
* **Synchronization**: customers, employees, estimates, invoices, payments, products/services (items) and accounts, with how many of each are stored, when each last synced and a **Sync** link for each (it re-reads every record of that type). **Sync changes** reads only what changed since the last sync; **Full sync** re-reads everything. The default income account for new products/services is shown here too.
* **Billing**: estimate expiration, the labor products/services, the trackers that leave linked estimates editable and the issues-from-estimates defaults.

---

# User Mapping

Each Redmine user must be mapped to a QuickBooks Employee.

Navigate to:

Administration → Users

Then assign the corresponding **QuickBooks Employee** to each user.

Or turn on **Keep employees in step with users** in the plugin settings: each user is linked to the QuickBooks employee with their name, or a new employee is made. QuickBooks won't let an employee share a name with a customer or vendor, so if one already has the user's name, the new employee is named "First Last (Employee)". Locking a user makes their employee inactive, and unlocking makes it active again. **Check users now** runs the check again for every user, a couple of seconds apart so QuickBooks doesn't turn the requests away; with many users it takes a minute or two to finish.

---

# Usage

To enable automatic billing:

1.  Assign a **Customer** to an Issue.
    
2.  Log billable time using **Redmine Time Entries**.
    
3.  Close the Issue.
    

When the Issue is closed, the plugin automatically generates the corresponding **Time Activity entries in QuickBooks Online**.

After the initial synchronization, the plugin receives updates through **Intuit webhooks**.

---

# Running the tests

The tests run with Redmine's own test setup on MySQL (the customer search index needs it), with QuickBooks replaced by a fake (`test/qbo_fake_service.rb`), so they never call QuickBooks:

```
bundle exec rake redmine:plugins:test NAME=redmine_qbo RAILS_ENV=test
```

---

# Troubleshooting

### Time Activities Not Created

Verify that:

*   The Issue has a **Customer assigned**
    
*   Time Entries exist for the Issue
    
*   Activity names match **QuickBooks Item names**
    

---

### "QuickBooks is busy" when saving

From December 15, 2026, QuickBooks ends Accounting API requests after 45 seconds and answers 503 or 504; it also answers when too many requests come at once. The estimate, invoice, payment and refund pages then say QuickBooks is busy. The save may have gone through anyway, so check the document in QuickBooks before trying again. Syncs read 500 records per page to stay under the limit.

---

### Webhooks Not Triggering

Ensure the QuickBooks webhook endpoint is reachable:

https://redmine.yourdomain.com/qbo/webhook

Also verify webhook configuration in the Intuit developer dashboard.

## License

> The MIT License (MIT)
>
> Copyright (c) 2016 - 2026 Rick Barrette
>
> Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
>
> The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
>
> THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.