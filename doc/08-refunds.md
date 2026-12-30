# Refunds

Refunds are done from Redmine, so they don't have to be entered in QuickBooks by hand. Money goes back by **Company check** (with its number) or **Card** (refunded on the card terminal).

> [!NOTE]
> There are no cash refunds.

## A canceled order (refunding a deposit)

1. On the customer page, open the **Actions** menu and click **Refund**.
2. Pick the canceled order's estimate. Its parts fill in the amount the restocking fee is worked out on. Change it if only some parts came back. Labor has no fee.
3. Choose check or card. The page shows the customer's credit, the fee and **the exact amount to refund**.
4. Tick what else should happen: mark the estimate **Rejected**, cancel the work orders (the reason is added as a note), and email the customer from QuickBooks.
5. Click **Refund**.

Behind the scenes, QuickBooks gets the restocking fee invoice, the refund check or card refund, and the credit applied, so the customer's balance ends at $0.00.

QuickBooks emails the customer the restocking fee invoice, which explains the fee and how much is being refunded.

> [!NOTE]
> With no restocking fee, the customer isn't emailed: QuickBooks can't email a check or a card refund. Let them know another way.

> [!NOTE]
> This refunds all of the customer's remaining credit from payments. Credit from credit memos isn't refunded here.

## A paid invoice (completed work)

1. Click **Refund** on an invoice that's paid in full, or pick it under **Paid invoice** on the Refund page.
2. Tick the lines to refund. Change the **quantity** (e.g. 2 of 4 parts returned) or the **amount** for a partial refund.
3. Tick **Restocking fee** only if parts are coming back. Labor has no fee.
4. Choose check or card, and click **Refund**.

The refund is recorded in QuickBooks as a refund receipt, and QuickBooks emails it to the customer. The invoice stays paid.

> [!IMPORTANT]
> **Refund exactly the total shown**: it includes the sales tax QuickBooks worked out.

A line can't be refunded for more than it was billed, even over several refunds.

## After a refund

Each refund has its own page, listed on the customer page, with a **PDF** of the refund, the fee invoice's PDF, and **Email the customer** to have QuickBooks send the refund receipt or fee invoice again.

> [!WARNING]
> If a QuickBooks step fails, the refund stops there. Sending the same page again shows that refund instead of making a second one. Its page says which step failed and what was already done, so it can be finished in QuickBooks.
