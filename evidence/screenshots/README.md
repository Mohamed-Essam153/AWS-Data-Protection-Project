# Screenshots – evidence from the live deployment

All screenshots are from AWS CloudShell in `us-east-1`. The account ID, account name and email are blacked out. Each one has a short explanation and a line you can say when presenting.

---

## 1. Week 0 – The lab is built from code

![Stacks created](W0-03-stacks-created.png)

**What it shows:** `aws cloudformation describe-stacks` listing our stacks `dp-lab-foundation`, `dp-lab-kms`, `dp-lab-s3`, `dp-lab-datastores` and `dp-lab-app` in `CREATE_COMPLETE`. The deploy script then adds the sixth stack, `dp-lab-detection`.

**Say:** “Nothing was clicked in the console. One script deploys six CloudFormation stacks in order – foundation, keys, S3, databases, API and detection – so the whole lab is repeatable and reviewable.”

---

## 2. Week 0–4 – Every control is tested against real AWS

![Test run all pass](W0-04-test-run-all-pass.png)

**What it shows:** `./tests/run-tests.sh` running tests T01–T28 against the deployed lab. Every runnable test prints `PASS` and the summary shows **0 failures**.

**Say:** “Each line is a real AWS call, not a description. For example, the test really tries to upload a file without encryption and checks that AWS refuses it.”

---

## 3. The full test list – one test per control

![Test results list](W0-05-test-results-list.png)

**What it shows:** All 28 tests with the control each one proves:
- **T01–T02 (Week 0):** CloudTrail with log validation, budget alert.
- **T04–T11 (Week 1):** S3 baseline, HTTPS only, SSE-KMS enforced, access point, Access Analyzer, lifecycle, classification tags.
- **T12–T17 (Week 2):** key rotation, KMS lab (disabled key → access denied), DynamoDB, EBS, Glacier, RDS encryption.
- **T18–T25 (Week 3):** secret rotation, SecureString, TLS 1.2+ only, no HTTP, 401 without login, no personal data in the response, WAF, throttling.
- **T26–T28 (Week 4):** Macie, GuardDuty, KMS calls visible in CloudTrail.

**Say:** “Every deliverable maps to an automated check. The four marked SKIP here are the paid services – they were tested in a separate run, shown in screenshot 8.”

---

## 4. Week 1 – The test that caught a real security bug

![T08 security bug found](W1-05-t08-security-bug-found.png)

**What it shows:** The first live run of **T08** reporting **FAIL**. The analytics role should read `internal/` through the access point and be denied everything else; instead the permissions were wrong. Below it, T25 sent 60 requests and none were throttled.

**Say:** “This is our most valuable finding. Investigating this failure showed the analytics role could read *restricted* card and health data, even though the policies looked correct. We fixed the bucket policy and the role policy in code and the test now passes. Lesson: only a test that tries the forbidden path proves a control.”

---

## 5. Week 2 – Encrypted database running

![RDS available](W2-05-rds-encrypted-available.png)

**What it shows:** The RDS PostgreSQL instance `dp-lab-db` in state **available**, and the `dp-lab-datastores` stack updated successfully.

**Say:** “The database is created by CloudFormation, encrypted with our own `dp-lab-db` KMS key, not public, and it refuses connections without TLS.”

---

## 6. Week 3 – Secrets are generated and rotated, never printed

![Secret versions](W3-03-secret-versions.png)

**What it shows:** The version IDs of the third-party API key after rotation – only IDs, never the values. Then the customer table is seeded and a Cognito test user is created, with its password saved outside the repository. Ends with `POST-DEPLOY EXIT 0`.

**Say:** “No secret is in our code or Git. Secrets Manager generates and rotates the key, and the old version is kept as AWSPREVIOUS so nothing breaks during rotation.”

---

## 7. Week 3 – API throttling and least privilege

![API throttling settings](W3-05-api-throttling-settings.png)

**What it shows:**
- **Top:** AccessDenied messages – the analytics role cannot read `restricted/payments.csv` or go to the bucket directly.
- **Bottom:** the API stage settings – `throttlingRateLimit: 5.0`, `throttlingBurstLimit: 10`, metrics on, data tracing off.

**Say:** “The API accepts at most 5 requests per second with bursts of 10, and extra requests get 429. Data tracing is off so request bodies with personal data never land in logs. And the analytics role is limited to its own folder.”

---

## 8. Week 2–4 – The paid services running

![Paid services on](W4-05-paid-services-on.png)

**What it shows:** One command listing:
- RDS `dp-lab-db` – **available**, encrypted **True**
- WAF web ACL – `dp-lab-api-acl`
- Macie – **ENABLED**
- GuardDuty – detector ID
- All six `dp-lab-*` stacks complete

**Say:** “Here all the services of the architecture are live together: the encrypted database, the web firewall in front of the API, and both detection services.”

---

## 9. Week 3–4 – WAF, Macie and GuardDuty tests pass

![Paid tests](W4-06-paid-tests.png)

**What it shows:**
- **T24 PASS** – WAF blocks an XSS attack with 403.
- **T26 PASS** – Macie enabled; it finds the card numbers we planted in an “Internal” file.
- **T27 PASS** – GuardDuty on with S3 Protection.
- Last line: the database is encrypted (`True`) and not public (`False`).

**Say:** “The firewall blocks attacks before they reach the API, and the detection layer is on. T17 shows FAIL here because of a bug in the test script itself – the database was checked directly and TLS is forced – so we fixed the test.”
