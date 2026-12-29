# Multi-Cloud CI/CD: One Pipeline, AWS and Azure, No Stored Keys

A push to `main` checks a static website, then deploys the same build to AWS and Azure. GitHub Actions signs in to both clouds with OpenID Connect (OIDC), so the repository holds no cloud keys or client secrets.

```mermaid
flowchart LR
  P["Push to main"] --> V["Validate<br/>and stamp the commit"]
  R["Pull request"] --> V
  V -->|"main only"| A["Deploy to AWS"]
  V -->|"main only"| Z["Deploy to Azure"]
  A -->|"OIDC, temporary credentials"| S["Private S3 bucket"]
  S --> C["CloudFront"]
  Z -->|"OIDC, no secret"| W["Azure Storage<br/>static website"]
```

## What it does

- **No stored keys:** each run gets temporary credentials. GitHub holds only names and IDs.
- **Exact trust:** both clouds accept this repository's `main` branch and nothing else.
- **Least privilege:** the AWS role can write to one bucket and clear one CloudFront cache. The Azure identity can write to one storage account.
- **Build once:** both clouds receive the same artifact, not two separate builds.
- **Checks the live site:** each deploy passes only when the public URL returns the commit that was just pushed.
- **Pull requests can't deploy:** they run the checks only, with no cloud access.
- **Pinned actions:** every action is fixed to a commit, not a tag that can move.

## Scripts

| Script | What it does |
|---|---|
| `00-config.sh` | Shared names and regions |
| `01-github-repo.sh` | Checks sign-ins, creates the repository, reads its OIDC subject |
| `02-aws-setup.sh` | Private bucket, CloudFront, identity provider and deploy role |
| `03-azure-setup.sh` | Storage account, static website, app registration and federated credential |
| `04-github-variables.sh` | Gives the workflow its names and IDs |
| `05-deploy.sh` | Pushes and watches the run; also handles new releases and rollback |
| `06-test-pull-request.sh` | Opens a pull request with a broken page to test the checks |
| `99-teardown-*.sh` | Deletes everything the lab created |

## Run it

You need git, the GitHub CLI, AWS CLI and Azure CLI, signed in to all three accounts.

```bash
bash scripts/01-github-repo.sh
bash scripts/02-aws-setup.sh
bash scripts/03-azure-setup.sh
bash scripts/04-github-variables.sh
bash scripts/05-deploy.sh             # first deploy
bash scripts/05-deploy.sh lab-v2      # new release
bash scripts/05-deploy.sh rollback    # undo it
bash scripts/06-test-pull-request.sh
```

## The OIDC subject format changed

Many guides trust `repo:OWNER/REPO:ref:refs/heads/main`. Repositories created after July 15, 2026 send numeric IDs as well:

```
repo:OWNER@OWNER_ID/REPO@REPO_ID:ref:refs/heads/main
```

With the older text, both clouds refuse the sign-in. The IDs also mean that someone who later takes over a deleted repository's name can't inherit its access. `01-github-repo.sh` reads the correct value from GitHub.

## Limits of this lab, and what I would add for production

- **Approvals:** a staging site and a GitHub Environment with a required reviewer before production.
- **Branch protection:** `main` should require a reviewed pull request and a passing check.
- **Both or neither:** the two deploys run separately, so one cloud can update while the other fails.
- **Deleted files:** the S3 sync removes files that are no longer in the site; the Azure upload doesn't.
- **Terraform** for the cloud resources.

## Clean up

```bash
bash scripts/99-teardown-aws.sh
bash scripts/99-teardown-azure.sh
```
