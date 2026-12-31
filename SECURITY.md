# Security policy

## Reporting a vulnerability

Report a vulnerability privately through GitHub: open the Security tab of this repository and choose "Report a vulnerability" (https://github.com/TheBenMeadows/proofmark/security/advisories/new). Do not open a public issue for a security problem.

A report should name the file or URL, the steps that show the problem, and what an attacker gains.

## Scope

In scope: the Gno realm code, scripts and tests in this repository.

Out of scope: the Gno toolchain and chain.

## Checks that run

- OpenSSF Scorecard (`.github/workflows/scorecard.yml`), weekly and on every push to `main`, with results published to the Scorecard API and uploaded to code scanning.
- Dependabot (`.github/dependabot.yml`): weekly update pull requests for the GitHub Actions in the workflows, each held until the release is 7 days old.
- CodeQL code scanning, configured in the repository settings (default setup).

## Known, accepted risks

None is recorded.
