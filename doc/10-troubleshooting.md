# Troubleshooting

## "QuickBooks isn't connected"

A yellow bar across the top of every page means Redmine has no QuickBooks connection, so customers, estimates, invoices and billing don't work. An administrator clicks **Connect to QuickBooks** in the bar and signs in to QuickBooks. Everyone else, ask an administrator.

## "QuickBooks is busy"

QuickBooks sometimes takes too long or gets too many requests at once.

> [!WARNING]
> **The save may have gone through anyway**: check the estimate, invoice or payment in QuickBooks before trying again, so it isn't entered twice. Clicking the button twice, or sending the same page again, doesn't enter a payment or refund twice. Opening a new page and filling it in again does.

## Time didn't show up in QuickBooks

Check that:

* the work order has a **customer**,
* it's **assigned** to someone who is linked to a QuickBooks employee (an administrator sets this on the user's page; with **Keep employees in step with users** on, new users are linked for you),
* the time's **activity** has the same name as a QuickBooks product/service, such as *Labor*.

Then click **Bill Now** on the work order. It tells you when an activity has no matching product/service. To find such time on every work order, open **Spent time** and filter by **Billed: no**.

## "The estimate was changed in QuickBooks"

Someone changed it in QuickBooks after you opened it. Click **Reload the estimate** and make your changes again.

## I can't edit an estimate or invoice

It's locked on purpose: it's linked to a work order, already billed, or paid. See [when an estimate can't be changed](04-estimates.md#when-an-estimate-cant-be-changed) and [paid invoices are locked](06-invoices.md#paid-invoices-are-locked).

## A link or button described here is missing

It needs a permission you don't have. Ask an administrator.
