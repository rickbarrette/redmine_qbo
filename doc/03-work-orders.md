# Work orders and billing time

A work order (a Redmine issue) is linked to QuickBooks through its **Customer** and its **Estimate**. Both are picked on the issue form. The fields a work order needs, its trackers and statuses are set out in [Work Orders](sop:Work%20Orders).

Work orders are normally created when the vehicle is checked in, [from the estimate](05-issues-from-estimates.md), so the customer, estimate and vehicle are already filled in.

## The subject prints on the invoice

A work order's subject becomes the line on the customer's invoice, so write it in plain language with no shorthand. Wait services, Fluid Film and Frame Evaluations use the subject formats in [Work Orders](sop:Work%20Orders#3.1%20Subject%20Naming).

## Logging time

Log your time on the work order with the stopwatch, and switch timers when you move to another work order. The **activity** you pick is the labor code, and it matters: it must match a QuickBooks product/service (for example *Labor*), which sets the labor rate. A wrong code bills the wrong rate. See [Time Tracking & Labor Codes](sop:Work%20Orders#6.%20Time%20Tracking%20&%20Labor%20Codes).

## Parts that weren't on the estimate

Add them to the work order as line items, so they're billed when it's closed. See [Parts on work orders](doc:lineitems/parts-on-work-orders).

## Extra work

Work beyond the approved estimate needs the customer's documented approval first. Record what you found in the notes, with photos, and tell the Foreman. Sales writes an additional estimate. Approved jobs are added as subtasks, and declined work is noted and not done. See [Additional Work Authorization](sop:Sales#7.%20Additional%20Work%20Authorization%20&%20Declined%20Work).

## Closing the work order

Close the work order once the Foreman's quality check is signed off in the notes ([Closing Work Orders](sop:Work%20Orders#10.%20Closing%20Work%20Orders)). When a work order with a customer is closed:

* Its time is sent to QuickBooks as **time activities**, added up by activity.
* Time is recorded under the QuickBooks employee linked to the person the work order is **assigned to**.
* Time already sent is marked **Billed** and isn't sent again.
* An activity with no matching QuickBooks product/service is skipped.
* Its line items become an estimate for the extra parts.

The time then waits in QuickBooks, ready to be [imported into the invoice](06-invoices.md#importing-time-and-estimates).

## Bill Time

**Bill Time** on a work order sends its unbilled time right away, without closing it. It needs a customer, and the assignee must be linked to a QuickBooks employee.

## Filling in names automatically

A subject, description or note can contain placeholders that fill themselves in when the work order is saved. This is mostly used in issue templates:

* `{{customer}}`: the customer's name
* `{{estimate}}`: the estimate number

For example, *Estimate {{estimate}} for {{customer}}*. A placeholder with no value yet (no estimate linked) stays as typed and fills in on a later save. Other plugins add more, such as `{{vehicle}}`.
