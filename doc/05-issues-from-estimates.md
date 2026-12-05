# Creating work orders from an estimate

When the customer approves an estimate, **Create issues** on the estimate's page turns its labor lines into
work orders.

1. Open the estimate and click **Create issues**.
2. Pick the project, and the tracker and template for each job.
3. Fill in any fields that apply to all of them.
4. Click **Create issues** at the bottom of the page.

## What each work order gets

* **Subject**: the labor line's description. For a named labor service such as *Standard Alignment*, the
  service's name.
* **Estimated time**: the line's quantity.
* **Description**: the template's text, then *From the estimate*: the notes and the job's parts.
* The work orders from one estimate are related to each other.

## How lines are grouped into jobs

* A **subtotal** ends a job.
* Parts and notes belong to the labor line before them. If they come first in a job, they go with the job's
  first labor line.
* Notes at the very top of the estimate (such as the diagnosis) go with every job.
* If parts might be under the wrong job, the page warns you.

## Templates are picked for you

If an issue template has a line like `Match: ball joints, tf jl ball joints` in its note, it's preselected
when a job's labor or parts mention one of those phrases. The longest matching phrase wins.

## Afterwards

* The estimate is marked **Accepted** in QuickBooks, unless it was already accepted, closed or rejected.
* A line already turned into a work order can't be created again.
* Opened from a calendar appointment, the work orders get the appointment's dates, technician and vehicle.
