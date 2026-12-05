# QuickBooks in Redmine

QuickBooks keeps the shop's books. Redmine is where the work happens. This plugin connects the two, so most day-to-day billing is done without opening QuickBooks.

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

1. Find or add the [customer](02-customers.md).
2. Write the [estimate](04-estimates.md) and email it.
3. If you take a deposit, receive it as a [payment kept as credit](07-payments.md#deposits).
4. When the work is going ahead, [create the work orders from the estimate](05-issues-from-estimates.md).
5. Log time on the [work orders](03-work-orders.md) and close them when the work is done.
6. Write the [invoice](06-invoices.md): import the time and any other open estimates.
7. [Receive the payment](07-payments.md).

Your shop's own procedures say who does each step and when. If something goes wrong, see [Troubleshooting](10-troubleshooting.md).

## What you can see

Each part needs its own permission, so you may not see every link described here. Ask an administrator if you need one.
