# Work orders and billing time

A work order (a Redmine issue) is linked to QuickBooks through its **Customer** and, if there is one, its **Estimate**. Both are picked on the issue form.

## Logging time

Log your time on the work order as usual. The **activity** you pick matters: it must have the same name as a QuickBooks product/service (for example *Labor*). That product/service sets the labor rate.

## Closing the work order

When a work order with a customer is closed, its time is sent to QuickBooks as **time activities**:

* Time is added up by activity.
* It's recorded under the QuickBooks employee linked to the person the work order is **assigned to**.
* Time already sent is marked **Billed** and isn't sent again.
* An activity with no matching QuickBooks product/service is skipped.

The time then waits in QuickBooks, ready to be [imported into an invoice](06-invoices.md#importing-time-and-estimates).

## Bill Time

**Bill Time** on a work order sends its unbilled time right away, without closing it. It needs a customer, and the assignee must be linked to a QuickBooks employee.

## Filling in names automatically

A subject, description or note can contain placeholders that fill themselves in when the work order is saved. This is mostly used in issue templates:

* `{{customer}}`: the customer's name
* `{{estimate}}`: the estimate number

For example, *Estimate {{estimate}} for {{customer}}*. A placeholder with no value yet (no estimate linked) stays as typed and fills in on a later save. Other plugins add more, such as `{{vehicle}}`.
