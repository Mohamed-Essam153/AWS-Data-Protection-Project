# Final report and presentation materials

Deliverable 21. Owner: Mohamed Essam (team lead), with a section from each member: Ahmed Shaaban (week 1), Ammar (week 2), Ahmed Ali (week 3), Mohamed Essam (weeks 0 and 4).

| File | What it is |
|---|---|
| [`AWS-Data-Protection-Final-Report.pdf`](AWS-Data-Protection-Final-Report.pdf) | The final report (10 pages): summary, scope, architecture, one section per week, compliance matrix and risk register, test results, issues found by live testing, limits, deliverables index. |
| [`AWS-Data-Protection-Presentation.pdf`](AWS-Data-Protection-Presentation.pdf) | The presentation (14 slides, 16:9). |
| [`infographic.png`](infographic.png) | One-page infographic (2560×1440): the roadmap from problem to week 4, who owned each week, the technology used and the results. |

Results in the deployed lab: 27 tests passed, 0 failed, 1 skipped (T03, an account-level setting managed outside the lab; bucket-level blocking is proven by T04). Screenshots with explanations are in [evidence/screenshots](../evidence/screenshots/).

## Limits we state up front

- Fake data, one account, one region. Controls are mapped to GDPR, HIPAA and PCI DSS; nothing is certified.
- Everyone on the team had AdministratorAccess (R-05).
- CloudHSM, VPN, Direct Connect and VPC interface endpoints are designs only.
- No custom domain, so ACM is described but not attached.
