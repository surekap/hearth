# Worked examples and pitfalls

## "What is my latest HbA1c?"
Observations only. Filter metric HbA1c (also stored as "Glycated haemoglobin"), take the row with the greatest `observedAt`. Reply with value, unit, range, flag, date, lab name if present in the document, and the document id.

## "Compare my cholesterol with my father's"
Two profiles in one `hearth_get_health_records` call (`profileIds: [me, father]`, `category: "observations"`). Keep each person's rows separate. Compare like with like: total cholesterol with total cholesterol, same unit. Different labs use different ranges; show each lab's own range.

## "What medications am I on?"
`medications` category. Build the current list: start from `prescribed`/`started` events, remove anything with a later `stopped` event for the same `nameText`. Show dose and frequency from the latest event. Say if the latest prescription is old (for example more than a year).

## "Is there heart disease in my family?"
`hearth_get_family_history` with the profiles the user names. For each person list documented cardiovascular `diagnoses` (certainty confirmed), cardiac findings in `reports`, and `geneticRisks` with a cardiovascular category. Separate "documented" from "reported in notes" from "genetic predisposition". Ask who is a blood relative if unclear.

## "How did I sleep last month?"
`healthRollups` (period day, metric sleep duration) for the date range. Give mean, best and worst nights, and the number of nights with data. Mention the device from `sourceName`.

## Pitfalls
- Pagination order is by id. Sorting by date is your job.
- Units differ between labs (mg/dL vs mmol/L, U/L vs IU/L). Convert or say you did not.
- Two values a day apart from two labs are not a trend.
- `confidence` below 0.7 on an extracted row means the OCR was unsure. Mention it when it matters.
- A `suspected` diagnosis is not a diagnosis.
- If a category returns many hundreds of rows, narrow by date in your own filtering; the tool has no date filter.
