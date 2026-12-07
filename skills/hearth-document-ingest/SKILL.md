---
name: hearth-document-ingest
description: Ingest medical PDFs and scans (lab reports, prescriptions, imaging and specialist reports, discharge summaries, genetic reports) into a Hearth health record, either by uploading through the Hearth HTTP API or by extracting the content yourself and submitting review drafts through the Hearth MCP tools. Use when the user wants documents added to Hearth or asks you to process a folder of medical files.
---

# Hearth document ingest

Hearth stores every document encrypted, extracts structured items from it, and shows them as **drafts** on a review page. A human confirms drafts; nothing you submit becomes a confirmed record on its own. Your job ends at the review URL.

There are two routes. Pick the first one that applies.

| Route | Needs | Who extracts |
| --- | --- | --- |
| **A. HTTP upload** | the Hearth URL, an API token, and `curl` (or any HTTP client) | Hearth's own extractor on the server (OpenAI if the server has a key, else a mock) |
| **B. MCP ingest tools** | the Hearth stdio MCP connection (tools named `hearth_*`) | you, from the file bytes, following Hearth's JSON schema |

Route B gives better results for handwritten prescriptions and odd layouts because you read the page yourself. Route A is enough for printed lab reports.

## Before either route

1. Identify the **profile** (person) the documents belong to. Route B: `hearth_list_profiles`. Route A: the user gives you the profile id from Hearth's Profiles page, or you read it through the MCP read tools if connected.
2. Confirm the **document type** per file: `lab_report`, `prescription`, `imaging`, `specialist_report`, `discharge_summary`, `genetic_report`, `invoice`, `other`. Ask when unsure; the type steers extraction.
3. Supported formats: PDF, JPEG, PNG, WebP, up to 20 MB. Password-protected PDFs fail; ask the user for an unlocked copy.
4. One profile per batch. Never upload a file to a profile you have not confirmed with the user.

## Route A: HTTP upload

```bash
curl -fsS -X POST "$HEARTH_URL/api/documents/upload" \
  -H "Authorization: Bearer $HEARTH_API_TOKEN" \
  -F "file=@/path/to/report.pdf" \
  -F "profileId=<profile uuid>" \
  -F "documentType=lab_report" \
  -F "source=files" \
  -F "documentDate=2026-06-28"
```

- `documentDate` is optional (`YYYY-MM-DD`, the date printed on the document). `source` is one of `apollo`, `whatsapp`, `camera`, `files`, `manual`, `unknown`.
- `201` returns `{ "document": { "id": ... }, "extractionJob": { "id": ..., "status": ... } }`. Extraction starts on its own.
- `409` means this exact file was already uploaded for that profile; the body has the existing `documentId`. Do not re-upload.
- `401` token problem, `413` too large, `415` unsupported format.
- Review URL: `$HEARTH_URL/documents/<document id>/review`.

Tell the user, per file: filename, document id, review URL, and whether it was a duplicate. Then tell them to open the review page and confirm the drafts.

## Route B: MCP ingest tools

Tools: `hearth_list_profiles`, `hearth_scan_ingest_folder`, `hearth_read_file_for_extraction`, `hearth_upload_document`, `hearth_get_extraction_schema`, `hearth_submit_extraction_result`, `hearth_get_document_status`, `hearth_list_recent_documents`.

Files must be under the folders allowed by the server's `HEARTH_INGEST_ROOTS` (on a Docker install that is `/app/ingest`, which is `/opt/hearth/ingest` on the host). Ask the user to copy files there first.

Steps per batch:

1. `hearth_scan_ingest_folder` with `recursive: true` and the `profileId`. Skip entries whose duplicate status is already uploaded.
2. For each new file: `hearth_upload_document` (`filePath`, `profileId`, `documentType`, `source`, `documentDate`). Keep the returned `documentId`.
3. `hearth_get_extraction_schema` once. Read it; it is the contract you must satisfy. A summary is in [references/extraction-schema.md](references/extraction-schema.md).
4. `hearth_read_file_for_extraction` for the file. Read every page. Extract into the schema shape.
5. `hearth_submit_extraction_result` with `documentId`, the JSON, `modelUsed` (your model name) and `promptVersion` (for example `skill-hearth-document-ingest-1`).
6. `hearth_get_document_status` to confirm the draft count and get the review URL.
7. Report filename, document id, number of drafts, warnings and the review URL. Do not mark anything accepted; you cannot, and you must not try.

## Extraction rules (Route B)

- **Transcribe before you structure.** Put the full text of the document in `raw_text`. Then fill the arrays from it.
- **Never invent.** A value you cannot read is `null` with a note in `uncertain_items`. Do not interpolate, do not "correct" a lab's number, do not infer a condition from a drug.
- **Every key present.** Unknown scalars are `null`; unknown lists are `[]`. Omitted keys fail validation.
- **Numbers are numbers.** `value` is numeric; non-numeric results ("Positive", "Trace") go in `value_text` with `value: null`.
- **Units verbatim** as printed. Reference ranges as printed (`reference_low`, `reference_high`); if the range is one-sided, leave the other side `null`.
- **Dates are `YYYY-MM-DD`.** If only month and year are readable, use the first of the month and say so in `warnings`.
- **Diagnoses need certainty.** "Suspected", "rule out", "query" → `certainty: "suspected"`. Only an unhedged clinician statement is `confirmed`. A lab flag is not a diagnosis.
- **Medications** go in `medications` (brand, generic, strength, dose, frequency, duration). Prescriber, facility and date go in a `reports` entry with `report_type: "specialist"` for prescriptions.
- **Page numbers** on each item (`page_number`, `page_start`/`page_end`) so the reviewer can check them.
- **Coverage** must be honest: `pages_processed` equals pages you actually read; unreadable pages go in `unmatched_pages`.
- **Confidence** is per item, 0–1. Use below 0.7 for anything you squinted at.
- Patient name: fill `patient_name` from the document. If it does not match the profile's name, stop and ask before submitting.

## What not to do

- Do not upload the same file to several profiles.
- Do not send documents to any service other than the Hearth server the user named.
- Do not paste full medical text back into the chat; summarise and link the review page.
- Do not create profiles, accept drafts, or change records. This skill only adds drafts.
