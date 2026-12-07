# Extraction JSON contract (summary)

The authoritative version comes from `hearth_get_extraction_schema` (prompt version v9). All top-level keys are required.

```json
{
  "document_type": "lab_report | prescription | imaging | specialist_report | discharge_summary | genetic_report | invoice | other",
  "report_date": "YYYY-MM-DD | null",
  "lab_name": "string | null",
  "lab_country": "ISO 3166-1 alpha-2 | null",
  "patient_name": "string | null",
  "raw_text": "full transcription",
  "observations": [
    {
      "test_name": "as printed", "canonical_name": "string | null",
      "report_date": "YYYY-MM-DD | null",
      "value": 67, "value_text": null, "unit": "U/L",
      "reference_low": 0, "reference_high": 45,
      "interpretation": "low | normal | high | critical | unknown",
      "page_number": 1, "confidence": 0.95
    }
  ],
  "diagnoses": [
    {
      "condition_name": "string", "category": "cardiovascular | metabolic | hepatic | renal | respiratory | endocrine | musculoskeletal | neurological | gastrointestinal | hematological | immune | infectious | oncological | psychiatric | dermatological | reproductive | ophthalmic | other",
      "clinical_status": "active | recurrence | remission | resolved | inactive | unknown",
      "certainty": "confirmed | probable | suspected | ruled_out | unknown",
      "severity": null, "body_site": null, "icd10_code": null,
      "onset_date": null, "recorded_date": "YYYY-MM-DD | null",
      "doctor_name": null, "note": null, "page_number": 1, "confidence": 0.8
    }
  ],
  "reports": [
    {
      "study_name": "string", "report_type": "imaging | specialist | procedure | discharge | other",
      "report_date": null, "modality": null, "body_part": null, "specialty": null,
      "facility": null, "doctor_name": null,
      "findings": ["string"], "impression": null, "summary": null,
      "follow_up_recommended": false, "page_start": 1, "page_end": 1,
      "measurements": [
        { "name": "string", "canonical_name": null, "value": null, "value_text": null, "unit": null,
          "reference_low": null, "reference_high": null, "interpretation": "unknown",
          "category": "body | cardiovascular | respiratory | cardiac | mobility | other",
          "page_number": 1, "confidence": 0.8 }
      ],
      "confidence": 0.8
    }
  ],
  "medications": [
    { "brand_name": null, "generic_name": null, "strength": null, "dose": null,
      "frequency": null, "duration": null, "confidence": 0.8 }
  ],
  "genetic_report": null,
  "genetic_variants": [],
  "genetic_risks": [],
  "pharmacogenomics": [],
  "coverage": {
    "pages_total": 2, "pages_processed": 2,
    "sections_detected": 1, "sections_extracted": 1, "unmatched_pages": []
  },
  "warnings": ["free text"],
  "uncertain_items": ["free text"]
}
```

Genetic fields (`genetic_report`, `genetic_variants`, `genetic_risks`, `pharmacogenomics`) are only for `genetic_report` documents. Fetch the live schema for their exact shape.
