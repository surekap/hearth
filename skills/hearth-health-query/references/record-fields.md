# Record fields by category

All rows carry `id`, `profileId` and `createdAt`. Dates are ISO strings. Numbers may be strings when stored as `numeric`; parse before comparing.

## observations (labs, vitals, measurements)
`documentId`, `observationTypeId`, `metric` / `category` (joined from observation_types), `observedAt`, `startAt`, `endAt`, `valueNumeric`, `valueText`, `unit`, `referenceLow`, `referenceHigh`, `interpretation` (low | normal | high | critical | unknown), `source`, `aggregation`, `externalSourceType`, `externalSourceId`, `sourceName`, `deviceName`, `metadataJson`, `confidence`, `status` (always `confirmed` here).

## diagnoses
`documentId`, `clinicalReportId`, `conditionName`, `normalizedName`, `category` (cardiovascular, metabolic, hepatic, renal, respiratory, endocrine, musculoskeletal, neurological, gastrointestinal, hematological, immune, infectious, oncological, psychiatric, dermatological, reproductive, ophthalmic, other), `clinicalStatus` (active | recurrence | remission | resolved | inactive | unknown), `certainty` (confirmed | probable | suspected | ruled_out | unknown), `severity`, `bodySite`, `onsetDate`, `recordedDate`, `resolvedDate`, `doctorName`, `note`, `pageNumber`, `confidence`.

## reports (imaging, specialist, procedure, discharge)
`documentId`, `reportType`, `studyName`, `modality`, `bodyPart`, `specialty`, `reportDate`, `facility`, `doctorName`, `summary`, `findingsJson` (array of strings), `impression`, `followUpRecommended`, `pageStart`, `pageEnd`.

## medications (events)
`medicationMasterId`, `nameText`, `dose`, `route`, `frequency`, `courseStartDate`, `courseEndDate`, `courseDurationText`, `eventType` (prescribed | started | stopped | taken …), `eventTime`, `documentId`, `notes`.

## healthEvents (wearable or phone events: sleep sessions, workouts)
`eventType`, `label`, `startAt`, `endAt`, `source`, `sourceName`, `deviceName`, `metadataJson`, `externalSourceType`, `externalSourceId`.

## healthRollups (daily or periodic summaries)
`period`, `periodStart`, `periodEnd`, `observationTypeId`, `metric` / `category`, `valueNumeric`, `unit`, `aggregation` (sum, mean, min, max …), `sourceObservationCount`, `metadataJson`.

## healthBridgeRecords (raw source rows)
`sourceTable`, `sourceKey`, `payload` (exact source JSON), `deletedAt` (non-null means removed at the source), `updatedAt`. Use only when rollups are not detailed enough.

## geneticReports / geneticVariants / geneticRisks / pharmacogenomics
Reports: vendor, report name, test kind, genome build, summary. Variants: gene, variant id, genotype, classification. Risks: `category`, `conditionName`, `assessment`, `riskLevel`, `lifetimeRiskPercent`, `populationRiskPercent`, `variantScore`, `summary`. Pharmacogenomics: gene, phenotype, affected drugs, recommendation. Consumer genetic risk scores are probabilistic; say so.

## profiles
`id`, `displayName`, `relationship` (self, partner, child, parent, sibling, other …), `relationshipRelativeTo` (`authenticated_user` for the token owner's own profiles, `profile_owner` for shared ones), `dateOfBirth`, `sexAtBirth`, `bloodGroup`, `notes`.
