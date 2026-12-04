# Screenshots

Screenshots from the live deployment in AWS CloudShell (`us-east-1`). The account ID, account name and email are blacked out. The full command output for every test is in the test reports in [evidence/](../).

| File | What it shows | Why it matters |
|---|---|---|
| [`W0-04-test-run-all-pass.png`](W0-04-test-run-all-pass.png) | `./tests/run-tests.sh` running T01–T28 against the deployed lab: every runnable test prints `PASS`, the summary shows 0 failures. | Proves the controls of all four weeks work in a real account, not only on paper: CloudTrail and budget (T01–T02), S3 baseline, TLS-only policy, SSE-KMS enforcement and access point (T04–T11), KMS keys, rotation and the disabled-key lab (T12–T16), secrets, TLS 1.2+, Cognito login, throttling (T18–T25), KMS calls in CloudTrail (T28). |
| [`W4-05-paid-services-on.png`](W4-05-paid-services-on.png) | One CloudShell command listing the paid services: RDS `dp-lab-db` **available** and **encrypted (True)**, WAF web ACL `dp-lab-api-acl`, Macie **ENABLED**, the GuardDuty detector ID, and all six `dp-lab-*` CloudFormation stacks in `CREATE_COMPLETE` / `UPDATE_COMPLETE`. | Proves the optional paid services (RDS, WAF, Macie, GuardDuty) were deployed and running, together with the full stack set. |
| [`W4-06-paid-tests.png`](W4-06-paid-tests.png) | Test run for the paid services: T24 WAF blocks an XSS attempt with 403 (**PASS**), T26 Macie enabled (**PASS**), T27 GuardDuty with S3 Protection (**PASS**). The last line confirms the database: encrypted `True`, public `False`, parameter group in sync. | T24/T26/T27 pass. T17 shows FAIL here because of a bug in the test script, not in the database: with `--output text` the AWS CLI applied the query to each result page and printed `None` for pages without `rds.force_ssl`. The value was checked directly (`rds.force_ssl = 1`, TLS forced) and the test is fixed in `tests/run-tests.sh`. |

## Not captured as pictures

Console-only views (root MFA, IAM user list, bucket property tabs, key policies, Macie finding details, GuardDuty sample findings) are covered by the automated tests above and their saved output. Take them from your own deployment if a reviewer asks; use the names `W<week>-<nn>-<topic>.png` and black out the account ID and emails.
