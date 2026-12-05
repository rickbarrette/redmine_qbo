# QuickBooks in Redmine

QuickBooks keeps the shop's books. Redmine is where the work happens. This plugin connects the two, so most day-to-day billing is done without opening QuickBooks.

This guide explains how to do each step in Redmine. The shop's rules for each step (what goes on an estimate, deposits, pricing, who does what) are in the shop's procedures, linked from each page. If this guide and a procedure disagree, the procedure is correct.

## What lives where

| In Redmine | Saved to QuickBooks |
|--|--|
| Customers: find, add and edit them | Yes, both ways. Changes made in QuickBooks show up here too |
| Work orders (issues) and the time logged on them | The time is sent as **time activities** when the work order is closed |
| Estimates, written in Redmine's estimate editor | Yes, as QuickBooks estimates |
| Invoices, written from an estimate or from billed time | Yes, as QuickBooks invoices |
| Payments, deposits and refunds | Yes |
| Drafts of estimates and invoices | No, drafts stay in Redmine until they're saved |

## A job, start to finish

The full workflow, with who does each step, is in the [Job Workflow Overview](sop:Job%20Workflow%20Overview). In Redmine, a job goes like this:

1. Find or add the [customer](02-customers.md) and their vehicle.
2. Write the [estimate](04-estimates.md) and email it.
3. When the customer approves, take the parts deposit as a [payment kept as credit](07-payments.md#deposits).
4. Order the parts with the estimate's PO number (E1234) and label them as they arrive.
5. Book the job on the calendar.
6. When the vehicle is checked in, [create the work orders from the estimate](05-issues-from-estimates.md).
7. Techs log their time on the [work orders](03-work-orders.md). Parts not on the estimate go on the work order as line items. The work order is closed after the quality check.
8. Write the [invoice](06-invoices.md): import the time and any extra parts estimates. QuickBooks applies the deposit when it's saved.
9. [Receive the payment](07-payments.md) and print the receipt.

If something goes wrong, see [Troubleshooting](10-troubleshooting.md).

## What you can see

Each part needs its own permission, so you may not see every link described here. Ask an administrator if you need one.
