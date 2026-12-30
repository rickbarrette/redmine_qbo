# Invoices

{{>toc}}

> [!IMPORTANT]
> Close the customer's work orders first: their time only reaches QuickBooks, ready to import, once they're closed (or billed with **Bill Now**).

## Starting an invoice

* **From an estimate**: click **Create invoice** on the estimate's page. The invoice starts with the estimate's customer, lines and subtotals.
* **Blank**: click **Create invoice** on the customer page.
* To open an invoice later, click its number on the customer page, the work order or the **Activity** page. The PDF icon beside the number opens its PDF. Without permission to write invoices, the number opens the PDF.

The due date comes from the customer's terms in QuickBooks, unless you pick one.

The customer's phone numbers are under the title of a saved invoice. On a phone, tap one to call.

QuickBooks' default message for invoices fills in the message, and your QuickBooks text custom fields have boxes in the header.

## Importing time and estimates

**Import time & estimates** lists the customer's billable time (sent when their work orders were closed) and their open estimates, such as extra parts added during the job.

Add them one at a time. The list stays open after each one, so you can go straight on to the next.

* **Time:** tick one time entry. Under **Replace this line**, tick the labor line it takes the place of (e.g. the estimate's *Install Lift Kit* line), then click **Add to invoice**. With no line ticked, the time goes after the last line.
* **An estimate:** tick one and click **Add to invoice**. Its lines go right after the time for the same work order, so add the time first.

When time replaces a line, the estimate's number and hours stay under the time's quantity, with the difference: **E1044: 3 +0.5** means estimate #1044 had 3 hours and half an hour more is being billed. If the line wasn't from an estimate, it says **Est. 3** instead. It's only shown here, never on the customer's invoice. Time that didn't replace a line, and invoices saved before this was added, show nothing.

What's been added drops off the list. The invoice keeps the estimate's order and subtotals.

Deleting a time line from the invoice puts that time back on the list, even time that was billed on the invoice before. Once the invoice is saved without it, the time is billable again in QuickBooks.

**Undo import** takes back the last one added, until the invoice is saved.

Time and estimates older than 30 days are hidden. Click **Show older than 30 days** to see them.

## Deposits and credit

When the invoice is saved, QuickBooks applies any credit on the customer's account (such as a deposit) to it, if your QuickBooks company is set to apply credits automatically.

> [!TIP]
> Check the balance due on the saved invoice before taking the rest of the payment. Once anything has been paid, it shows under the amount at the top: amber with what's still due, or green when it's **Paid in full**.

## Line tags

* **Time** marks a line that bills logged time.
* An estimate number such as **E1044** marks a line that came from that estimate. On time that replaced one of its lines, it's under the quantity with the estimated hours.

## An estimate is billed once

An estimate that's already on an invoice, or was rejected, can't be invoiced or imported again. This is checked once more when the invoice is saved, in case someone else billed it in the meantime.

## Sales person

The invoice credits the sales person on the estimate it came from. If there isn't one, it credits you.

## Status

Invoices show **Open**, **Overdue**, **Partially paid**, **Paid** or **Voided**. On the customer page, **Paid +3d** means it was paid in full 3 days after it was written. Hover over it to see the date.

## Paid invoices are locked

An invoice with a payment on it opens read-only. Some people have permission to unlock it, but never below what's been paid.

To knock off what's left, for example when a customer paying cash is short a few dollars, unlock it and click **Zero the balance** beside the discount. It fills in the discount that brings the total, tax included, down to what's been paid, and the balance box turns green. Click **Save**. Once in a while the tax's rounding means it can only get within a cent, and it tells you so.

## Voiding

**Void**, in the invoice page's **Actions** menu (the **⋯** under the title), voids it in QuickBooks after you confirm. The estimates it was made from open up again, so they can be billed on a new invoice.

> [!NOTE]
> An invoice with a payment on it can't be voided: take the payment off in QuickBooks first.

## Emailing

The **Email** link sends QuickBooks' own invoice email to the customer.
