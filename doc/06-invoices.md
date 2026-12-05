# Invoices

## Before you start

Check that **every** work order for the customer and vehicle is closed, the quality check is signed off, and everything billed was approved. The full audit is in [Pre-Invoicing Audit Checks](sop:Invoices#2.%20Pre-Invoicing%20Audit%20Checks).

## Starting an invoice

* **From an estimate**: click **Create invoice** on the estimate's page. The invoice starts with the estimate's customer, lines and subtotals.
* **Blank**: click **Create invoice** on the customer page.
* **Edit** next to an invoice on the customer page opens it.

The due date comes from the customer's terms in QuickBooks, unless you pick one.

The invoice needs the **VIN** and **mileage**. With vehicles installed, they're filled in from the work orders when you import their time. Add the required disclaimers to the invoice's message ([Invoices](sop:Invoices#5.%20Mandatory%20Customer%20Disclaimers)).

## Importing time and estimates

**Import time & estimates** lists the customer's billable time (sent when their work orders were closed) and their open estimates, such as extra parts added during the job.

1. Tick the time to bill.
2. Under **Replace these lines**, tick the labor lines that time takes the place of.
3. Tick any estimates to add.

Each time entry replaces the line named after its work order. Work orders created from an estimate are named after its lines, so the time lands in the right spot. Extra time goes after the last replaced line. The invoice keeps the estimate's order and subtotals.

**Undo import** puts the lines back, until the invoice is saved.

Time and estimates older than 30 days are hidden. Click **Show older than 30 days** to see them.

## The deposit

When the invoice is saved, QuickBooks applies the customer's credit (their parts deposit) to it. Check the balance due on the saved invoice before taking the rest of the payment.

## Line tags

* **Time** marks a line that bills logged time.
* An estimate number such as **E1044** marks a line that came from that estimate.

## An estimate is billed once

An estimate that's already on an invoice, or was rejected, can't be invoiced or imported again. This is checked once more when the invoice is saved, in case someone else billed it in the meantime.

## Sales person

The invoice credits the sales person on the estimate it came from. If there isn't one, it credits you.

## Status

Invoices show **Open**, **Overdue**, **Partially paid**, **Paid** or **Voided**. On the customer page, **Paid +3d** means it was paid in full 3 days after it was written. Hover over it to see the date.

## Paid invoices are locked

An invoice with a payment on it opens read-only. Some people have permission to unlock it, but never below what's been paid.

## Voiding

**Void** on the invoice page voids it in QuickBooks after you confirm. The estimates it was made from open up again, so they can be billed on a new invoice. An invoice with a payment on it can't be voided: take the payment off in QuickBooks first.

## Emailing

The **Email** link sends QuickBooks' own invoice email to the customer. When the vehicle is ready, add a note to the work order with the date, time and how the customer was told ([Invoices](sop:Invoices#6.%20Physical%20Document%20&%20Key%20Storage)).
