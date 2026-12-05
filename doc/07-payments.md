# Payments

Enter every payment **as soon as it's received**, and print its receipt. Payment methods, the card surcharge and cash handling are in [Payment Processing](sop:Payment%20Processing).

## Receiving a payment

Click **Receive payment** on the customer page, or on an unpaid invoice.

1. Pick the payment method (Cash, Check...) and enter the reference number, such as the check number.
2. Choose what it pays:
   * **Tick invoices** to pay just those. The amount fills in with their balances.
   * **Tick none** to apply it to the oldest open invoices first, like QuickBooks does. The page shows how it will be split as you type the amount.
   * **Tick Deposit** to keep the whole payment as a credit on the customer's account. See [Deposits](#deposits).
3. Save, then click **Print** on the payment's page.

Anything more than the open balances stays on the account as a credit.

## Deposits

The parts deposit is taken when the customer approves the estimate, before any parts are ordered ([Customer Deposits](sop:Payment%20Processing#4.%20Customer%20Deposits)):

1. Click **Receive payment** on the customer page.
2. Tick **Deposit**, so it stays as a credit instead of paying an invoice.
3. Put the estimate number (for example `E1234`) in the reference number.
4. Save and print the receipt.

When the invoice is written, the credit is applied to it, and the rest is collected.

## After saving

The payment's page shows which invoices it paid. **Print** opens QuickBooks' payment receipt.

## A customer's payments

**Payments** in the customer page's **Actions** menu lists every payment, newest first: date, method, reference number, the invoices it paid (or Deposit), memo, amount and anything still unapplied.
