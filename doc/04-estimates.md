# Estimates

Estimates are written in Redmine and saved straight to QuickBooks. The editor looks and works like QuickBooks' own estimate screen.

What every estimate must include (vehicle, job notes, part numbers, plain language, subtotals, required notes) is set out in [Estimates](sop:Estimates), and prices in [Pricing](sop:Pricing). Never give a price before the estimate is written.

## Writing an estimate

1. Open the customer and click **Create Estimate**.
2. Fill in the lines. Click the product/service box to pick from the list, or start typing.
3. Click **Save**, or **Save and send** to email it to the customer.

QuickBooks works out the sales tax and the estimate number when it's saved.

### Lines

* Picking a product fills in its description, rate and tax.
* Typing an amount works out the rate.
* There's always a spare empty line at the bottom.
* Drag a line by its handle to move it. Hold it near the top of the window, or just above the Save bar, to scroll.
* A line with only a description is saved as a note line. Put the job notes (the customer's request or the diagnosis) on the **first line**.
* Every part's description needs the manufacturer and part number.

### Subtotals

**Add subtotal** adds a subtotal after the last filled line. It totals the lines above it, back to the previous subtotal. Put a subtotal at the end of **each job**: it keeps the printed estimate in order, and subtotals also split the estimate into jobs when [work orders are created from it](05-issues-from-estimates.md).

### Typing fast

* In the product box, **Tab** picks the product your text points to, e.g. `lab` → Labor.
* Tabbing into the description, quantity or rate selects it, so typing replaces it.
* Quantity, rate and amount take simple math: `33*1.3`, `(120+15)/2`, or `x` for times.
* Type `sub`, `subtotal` or `=` in a product box and press Tab or Enter to add a subtotal.

## Templates

Templates save the lines of a common job.

* **Save as template** saves the current lines and messages under a name.
* **Insert template** adds a template's lines after the lines you've already filled in, so you can put a diagnostic and a brake job on one estimate.
* Lines saved at a product's list price always use today's price. Prices typed in by hand stay as saved.
* **Estimate templates** (on the Customers page and next to Insert template) lists them, starts a new estimate from one, and edits or deletes them.

## Following up

Open estimates that haven't been approved are followed up every week. See [Open Estimate Follow-Up](sop:Sales#6.%20Open%20Estimate%20Follow-Up).

## Duplicating

**Duplicate** starts a new estimate with the same customer, lines and messages, dated today, with you as the sales person.

## Drafts

**Save draft** keeps an unfinished estimate in Redmine only. Nothing goes to QuickBooks until the draft is opened and saved. Drafts show on the customer page and under **Drafts** on the Customers page.

## When an estimate can't be changed

An estimate locks so the work doesn't drift from what was quoted:

* **Linked to a work order**: it can be viewed, emailed and duplicated, but not changed. If the customer asks for changes, someone with permission can click **Unlock to edit**. The work orders stay linked.
* **Diagnostic work orders** are the exception: an estimate linked only to those stays editable, so it can be updated after talking with the tech.
* **Billed**: once it's on an invoice, or converted or closed in QuickBooks, it can't be changed. Its page lists the invoices it's on.
* **Bundles and discounts** can't be edited here. Change those in QuickBooks.

If someone changed the estimate in QuickBooks after you opened it, saving stops and asks you to reload, so nobody's work is overwritten.

## Emailing

**Save and send**, or the **Email** link, sends QuickBooks' own estimate email to the customer's email address.
