# Work orders and billing time

A work order (a Redmine issue) is linked to QuickBooks through its **Customer** and its **Estimate**. Both are picked on the issue form. Work orders made [from an estimate](05-issues-from-estimates.md) come with both already filled in.

## The subject is the invoice line

When the work order's time is billed, its subject names the line on the customer's invoice (for example *Install #134: Install Lift Kit*).

> [!TIP]
> Write subjects the customer will understand.

## Logging time

Log your time on the work order as usual.

> [!IMPORTANT]
> The **activity** you pick matters: it must have the same name as a QuickBooks product/service (for example *Labor*), and that product/service sets the rate. Time logged under the wrong activity is billed at the wrong rate, or not at all.

## Closing the work order

When a work order with a customer is closed, its time is sent to QuickBooks as **time activities**:

* Time is added up by activity.
* It's recorded under the QuickBooks employee linked to the person the work order is **assigned to**.
* Time already sent is marked **Billed** and isn't sent again.
* An activity with no matching QuickBooks product/service is skipped. Its time stays unbilled: once the product/service exists, click **Bill Now** to send it.

The time then waits in QuickBooks, ready to be [imported into an invoice](06-invoices.md#importing-time-and-estimates).

## Bill Now

**Bill Now**, in a work order's **Actions** menu (the **⋯** at the top), sends its unbilled time right away, without closing it. It needs a customer, and the assignee must be linked to a QuickBooks employee. What's been sent is marked billed, so closing the work order later only sends the rest.

## Filling in names automatically

A subject, description or note can contain placeholders that fill themselves in when the work order is saved. This is mostly used in issue templates:

| You type | It becomes |
|--|--|
| `{{customer}}` | the customer's name |
| `{{estimate}}` | the estimate number. In a description or note it shows as a link to the estimate. |
| `{{invoice}}` | the numbers of the issue's invoices. In a description or note they show as links. |

For example, *Estimate {{estimate}} for {{customer}}*. A placeholder with no value yet (no estimate linked) stays as typed and fills in on a later save.

To link any estimate or invoice by its number, type `{{estimate(1068)}}` or `{{invoice(1234)}}`. Issues created from an estimate link it this way in their description.

There's no need to remember how these are written. The **Insert** button (a page with a dollar sign) in the toolbar above any formatted text box lists them:

* **Estimate by number** and **Invoice by number** leave the cursor where the number goes. If you select a number first, it's used.
* **This issue's estimate**, **invoices** and **customer** are offered in descriptions, notes and templates, where they fill in on saving.
* On wiki pages, the menu also has the staff guide.
