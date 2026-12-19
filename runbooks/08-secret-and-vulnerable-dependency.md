# Incident 8: Leaked secret and vulnerable dependency

## Symptom
A change reaches review containing either a credential in the code, or a dependency with known
critical vulnerabilities. Nothing is visibly broken yet: this incident is about stopping the problem
before it ships.

## How to reproduce (both drills use a pull request, never main)
    # Secret: add a token to a file, commit with --no-verify, open a PR
    printf 'API_TOKEN = "<random 32 characters>"\n' > config_local.py
    # Dependency: add an old version with known CVEs
    echo "Django==2.2.0" >> app/requirements.txt

## What happened in the drills (real numbers)
Secret:
- The pre-commit hook blocked the commit (exit code 1).
- With `--no-verify` the commit went through and PR #1 was opened. CI failed the `secret-scan` job
  after 11 seconds. `build-scan-push` was skipped (nothing was built), `test` passed in 25 seconds.
Vulnerable dependency:
- The hook correctly allowed the commit (no secret in it). PR #2: `test` and `secret-scan` passed.
- Trivy reported 22 fixable vulnerabilities in Django 2.2 (16 HIGH, 6 CRITICAL), for example
  CVE-2019-19844 (account takeover, fixed in 2.2.9) and CVE-2022-28346 (SQL injection, fixed in 2.2.28).
- `build-scan-push` failed at the Trivy step after 44 seconds and the push step was skipped:
  no vulnerable image reached the registry.

## Defense in depth
1. Pre-commit hook (`scripts/hooks/pre-commit`, enabled with `git config core.hooksPath scripts/hooks`)
   stops secrets before they enter git history. It is advisory: `--no-verify` bypasses it.
2. CI is the enforcement: Gitleaks scans the tree, Trivy scans the built image, and the image is
   pushed only if every job passed.
3. Branch protection on `main` requires those checks to pass before merging a pull request.
4. Dependabot opens pull requests for outdated dependencies, base images and GitHub Actions.

## Response to a leaked secret (the order matters)
1. Revoke or rotate the secret immediately. This is the real fix.
2. Only then clean up: close the PR, delete the branch.
3. Remember: a pushed commit stays reachable (pull request refs, forks, clones, caches).
   Deleting it does not make the secret safe again. Rotation does.
4. Find out whether it was used: check the provider's access logs for that credential.

## Response to a vulnerable dependency
1. Read the Trivy table: package, installed version, fixed version.
2. Upgrade to the fixed version and re-run CI. If no fix exists, document the risk and mitigate.
3. Do not silence the scanner. An ignore list needs an owner and an expiry date.

## Lessons learned while building this
- The first version of CI only printed "leaks found: 1". A failing check that does not say which
  file and line is nearly useless. Both scanners now run in verbose mode with the value redacted.
- A scanner that runs but never fails proves nothing: each control was tested by triggering it.
- Third-party scanning actions are themselves a supply-chain risk (the Trivy action was compromised
  in March 2026). This pipeline pins actions to commit SHAs and runs scanners as pinned containers.

## Known gaps
- Pre-existing history is not scanned: CI scans the current tree (`gitleaks dir`). A scheduled scan of
  the full history (`gitleaks git`) would catch old leaks.
- Dependabot pull requests need a person to review and merge them.
