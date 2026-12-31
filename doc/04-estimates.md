# Estimates

{{>toc}}

Estimates are written in Redmine and saved straight to QuickBooks. The editor looks and works like QuickBooks' own estimate screen.

## Writing an estimate

1. Open the customer and click **Create Estimate**.
2. Fill in the lines. Click the product/service box to pick from the list, or start typing.
3. Click **Save**, or **Save and send** to email it to the customer.

While you work, the sales tax shown is an estimate, marked **≈**. QuickBooks works out the exact tax and the estimate number when it's saved. A customer QuickBooks has as tax exempt shows no tax, with a **Tax exempt** badge beside **Customer**.

To open an estimate later, click its number on the customer page, the work order or the **Activity** page. The PDF icon beside the number opens its PDF. Without permission to write estimates or update sourcing notes, the number opens the PDF.

The customer's phone numbers are under the title of a saved estimate. On a phone, tap one to call.

To write one for a work order, click **Create Estimate** in the work order's **Actions** menu (the **⋯** at the top), or right-click the work order in a list. The estimate opens in a new tab with the customer filled in, along with any QuickBooks field that has the same name as one on the work order. The work order needs a customer. Once the estimate is saved, pick it in the work order's **Estimate** field to link the two.

### Lines

* Picking a product fills in its description, rate and tax.
* Typing an amount works out the rate.
* There's always a spare empty line at the bottom.
* Drag a line by its handle to move it. Hold it near the top of the window, or just above the Save bar, to scroll.
* A line with only a description is saved as a note line. Notes at the very top (the customer's request, or a diagnosis) are copied to every work order [created from the estimate](05-issues-from-estimates.md).

### Subtotals

**Add subtotal** adds a subtotal after the last filled line. It totals the lines above it, back to the previous subtotal.

> [!TIP]
> Put a subtotal at the end of **each job**: it prints where you placed it, and subtotals also split the estimate into jobs when [work orders are created from it](05-issues-from-estimates.md).

### Sourcing notes

Each line can carry a **sourcing note**: where the part comes from, such as the vendor, part number, cost or ETA. Point at a line and click **Source** under its description. The note box is pale yellow so you can tell it apart from the description.

* Sourcing notes stay in Redmine. They never go to QuickBooks, so they're never printed or emailed to the customer.
* Only people who can write estimates or update sourcing notes see them.
* People with **Update estimate sourcing notes** but not **Write estimates** open the estimate read-only. They can change its sourcing notes, add to its [sourcing history](#sourcing-history), mark parts [ordered and received](#ordered-and-received) and print the [parts sheet](#parts-sheet), but they can't change the estimate itself.
* They don't show on work orders: an estimate's parts aren't always for every job on it.
* Duplicating an estimate or saving it as a draft keeps its notes. Templates and invoices don't carry them.
* Once an estimate is locked, its sourcing notes can still be added and changed in the same place, under each line's description. Click **Save sourcing notes** at the bottom to save them. Nothing else on the estimate changes.

### Ordered and Received

Once an estimate is saved, each part line has **Ordered** and **Received** boxes next to **Source**. (Labor, services such as an alignment, and note lines don't.)

* Each box saves as soon as you tick it. You don't need to save the estimate, and nothing goes to QuickBooks.
* An ordered part's line turns amber with an **Ordered** badge. A received part's line turns green with a **Received** badge. Point at a badge to see who ticked it and when.
* Ticking **Received** ticks **Ordered** too. Unticking **Ordered** unticks **Received**.
* The boxes still work when an estimate is locked.
* An administrator picks which products are services in the plugin's settings. If a part has no boxes, or a service has them, ask to have that list changed.
* A duplicated estimate starts with nothing ordered.

### Parts on order

**Customers › Parts on order** lists every estimate with a part marked **Ordered** but not **Received**. It's also in a saved estimate's **Actions** menu (the **⋯** under the title).

* Each waiting part shows its sourcing note, the day it was ordered and how long ago that was. Point at the date to see who ordered it.
* The estimate that has waited longest is at the top.
* Click an estimate's number to open it and tick **Received**. Once all its ordered parts are received, it drops off the list.
* Parts nobody has marked **Ordered** aren't listed.
* Invoiced and rejected estimates stay on the list while a part is still on order. If a part was canceled, untick **Ordered**.

### Sourcing history

Under a saved estimate, **Sourcing history** shows what happened while its parts were sourced, with who and when, like the history on a work order.

* Changes are recorded for you: a line's sourcing note (the old and new text), **Ordered** and **Received**, and lines with a note or a tick that were removed.
* To write something yourself, such as a call to a vendor or a back order, type it in the box and click **Add**. The box takes the same formatting as work order notes. Saving the estimate or its sourcing notes adds it too.
* Each change names the line by its number and product as they were at the time. If lines are moved later, older entries keep the old numbers.
* It works on locked estimates.
* It also shows on the **Activity** page as **Estimate sourcing**, for every estimate together. Click an entry to open its estimate at the history. If you don't see it, tick **Estimate sourcing** on the right and click **Apply**.
* Only people who can write estimates or update sourcing notes see it. It never goes to QuickBooks or the customer.
* Entries can't be edited or deleted. If something is wrong, add another entry.
* It starts with the first change after this feature was added. Older changes aren't in it.

### Parts sheet

**Parts sheet** (in a saved estimate's **Actions** menu, the **⋯** under the title) prints the estimate's parts for ordering. Labor, services such as an alignment, and note lines are left out, and so are prices.

* Each part shows its quantity, name, description and SKU, with its sourcing note. A part without a note gets a blank line to write the source in.
* Parts already marked [Ordered or Received](#ordered-and-received) on the estimate print ticked, with the date under the tick. The other boxes print empty, so you can tick them on paper. Mark them on the estimate afterward so everyone else can see.
* If any part is ordered, the header shows how many are received and ordered.
* If the estimate has an upcoming appointment, the header shows **SCHEDULED** with its date and time. An appointment that is still in progress today counts.
* The QR code opens the estimate, so you can update a sourcing note from your phone.
* The sheet lists the estimate's work orders at the top.

### Typing fast

| Do this | What happens |
|--|--|
| **Tab** in the product box | picks the product your text points to, e.g. `lab` → Labor |
| **Tab** into the description, quantity or rate | selects it, so typing replaces it |
| `33*1.3`, `(120+15)/2`, or `x` for times | quantity, rate and amount work out the math |
| `sub`, `subtotal` or `=` in a product box, then **Tab** or **Enter** | adds a subtotal |

## Templates

Templates save the lines of a common job.

* **Save as template** saves the current lines and messages under a name.
* **Insert template** adds a template's lines after the lines you've already filled in, so you can put a diagnostic and a brake job on one estimate.
* Lines saved at a product's list price always use today's price. Prices typed in by hand stay as saved.
* **Estimate templates** (on the Customers page and next to Insert template) lists them, starts a new estimate from one, and edits or deletes them.

## Duplicating

**Duplicate** (in the estimate's **Actions** menu) starts a new estimate with the same customer, lines, messages and sourcing notes, dated today, with you as the sales person.

## Drafts

**Save draft** keeps an unfinished estimate in Redmine only. Nothing goes to QuickBooks until the draft is opened and saved. Drafts show on the customer page and under **Drafts** on the Customers page. To keep your own drafts in view, add the **My drafts** block to **My page**: it lists the drafts you saved last.

## Changing the status

The estimate's **Actions** menu (the **⋯** under the title) has **Mark Accepted**, **Mark Rejected** and **Mark Pending**. The change goes straight to QuickBooks, and nothing else on the estimate changes. Save your other changes first.

* It works on estimates linked to a work order too, without unlocking them.
* Creating work orders from a pending estimate marks it Accepted for you.
* Once an estimate is billed, its status can't be changed.

## Estimates to follow up

When follow-ups are turned on, a pending estimate that's coming up on 30 days old is flagged **Follow up**, so someone can check in with the customer.

* **Customers › Estimates to follow up** lists everyone's, above the drafts, with the oldest first.
* The **My estimates to follow up** block on **My page** lists the ones you wrote. An estimate is yours when you're its sales person.

Click **Mark Accepted** or **Mark Rejected** beside an estimate once you know the customer's answer.

Click **No follow-up needed** to take an estimate off the lists without changing its status, e.g. when the customer asked for time. It works before an estimate is flagged too: it's in the estimate's **Actions** menu (the **⋯**), where **Follow up again** turns it back on. This stays in Redmine; nothing changes in QuickBooks.

An estimate drops off both lists once it's accepted, rejected or invoiced, or when it gets too old to chase.

Estimates made from a work order's line items start with follow-ups off. The customer already agreed to that work, and on a long job the estimate can wait a while for its invoice.

## When an estimate can't be changed

An estimate locks so the work doesn't drift from what was quoted:

* **Linked to a work order**: it can be viewed, emailed and duplicated, but not changed. If the customer asks for changes, someone with permission can click **Unlock to edit**. The work orders stay linked.
* **Diagnostic work orders** are the exception: an estimate linked only to those stays editable, so it can be updated after talking with the tech.
* **Billed**: once it's on an invoice, or converted or closed in QuickBooks, it can't be changed. Its page lists the invoices it's on.
* **Bundles and discounts** can't be edited here. Change those in QuickBooks.

> [!NOTE]
> If someone changed the estimate in QuickBooks after you opened it, saving stops and asks you to reload, so nobody's work is overwritten.

## Emailing

**Save and send**, or the **Email** link, sends QuickBooks' own estimate email to the customer's email address.
