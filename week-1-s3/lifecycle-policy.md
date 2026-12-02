# Lifecycle policy

Deliverable 5. Owner: Ahmed Shaaban. Rules are in `aws_s3_bucket_lifecycle_configuration.data` in [s3.tf](../terraform/s3.tf).

| Rule | Applies to | What happens | Why |
|---|---|---|---|
| `archive-internal` | `internal/` | Standard-IA at 30 days, Glacier at 90, deleted at 365 | Internal files lose value fast; a year covers operational needs |
| `restricted-short-retention` | `restricted/` | Glacier at 90 days, deleted at 180 | Data minimisation: GDPR Art. 5(1)(e), and PCI DSS asks to keep cardholder data only as long as there is a business need (req. 3.2) |
| `archive-restricted-retention` | `archive/` | Deleted at 180 days (objects are already in Glacier Instant Retrieval) | Old restricted data is still Restricted, so it gets the same retention as `restricted/` |
| `cleanup-old-versions-and-uploads` | whole bucket | Noncurrent versions deleted after 30 days, leftover delete markers removed, incomplete multipart uploads aborted after 7 | So versioning doesn't quietly keep deleted data forever, and partial uploads don't pile up |

**Real retention on a versioned bucket.** Expiring a current object only adds a delete marker; the data becomes a noncurrent version and is removed 30 days later by the cleanup rule. So Restricted data is actually gone after about **210 days**, not 180. For a strict 180-day limit you would expire at 150 days or shorten the noncurrent window for `restricted/`.

`public/` and `confidential/` have no automatic expiry here. For real customer data the owner would set a retention period (customer relationship plus whatever the law requires) and we'd add a rule for it.

Nothing will actually transition during a four-week lab, and S3 doesn't move very small objects to IA by default. The configuration itself is the evidence: T10 (four rules) in the test report and screenshot `W1-03-lifecycle.png`.

```bash
aws s3api get-bucket-lifecycle-configuration --bucket $DATA_BUCKET
```
