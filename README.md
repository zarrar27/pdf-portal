# PDF Portal

[![CI](https://github.com/zarrar27/pdf-portal/actions/workflows/ci.yml/badge.svg)](https://github.com/zarrar27/pdf-portal/actions/workflows/ci.yml)
[![Release images](https://github.com/zarrar27/pdf-portal/actions/workflows/release.yml/badge.svg)](https://github.com/zarrar27/pdf-portal/actions/workflows/release.yml)

A web app for reading and downloading PDF files stored in **Amazon S3**, built step by step as a hands-on **DevOps learning project**: from a local Python API to containers, infrastructure as code and automated deployment on AWS.

The S3 bucket stays **private**. The API hands out short-lived **presigned URLs**, so PDFs travel straight from S3 to the browser and never through the server.

## Architecture

```mermaid
flowchart LR
    U[Browser] -->|localhost:8080| N[nginx container<br/>frontend + reverse proxy]
    N -->|proxy /api/*<br/>Docker DNS: api| A[FastAPI container<br/>not published]
    A -->|list + check objects<br/>boto3| S[(Amazon S3<br/>private bucket)]
    A -.->|307 redirect to<br/>presigned URL| U
    U ==>|PDF bytes, direct| S
```

1. The browser loads the frontend from **nginx** on `localhost:8080`.
2. The frontend calls `GET /api/pdfs` on the same origin; nginx proxies it to the API container, which lists the PDFs in S3 (paginated). Same origin means no CORS is needed.
3. Clicking **Read** or **Download** calls `GET /api/pdfs/{name}`; the API checks the file exists and answers **307** with a presigned S3 URL (valid for 5 minutes).
4. The browser fetches the PDF directly from S3, shown inline or downloaded.

The API container is only reachable inside the Docker network, never directly from the host.

### On AWS

```mermaid
flowchart LR
    U[Browser] -->|HTTPS| CF[CloudFront<br/>edge cache]
    CF -->|HTTP + secret header<br/>CloudFront IPs only| L[Application Load Balancer<br/>2 public subnets, 2 AZs]
    L -->|only from the ALB's<br/>security group| T
    AS[Application Auto Scaling<br/>2-4 tasks] -.->|desired count| T
    subgraph T[ECS Fargate tasks · ARM64]
        N[nginx :80] -->|127.0.0.1:8000| A[FastAPI :8000]
    end
    A -->|task role:<br/>list + read pdfs/*| S[(Amazon S3<br/>private bucket)]
    U ==>|presigned URL| S
    R[(Amazon ECR)] -.->|pull images| T
    T -.->|logs| C[CloudWatch Logs]
```

Visitors reach the app over **HTTPS through CloudFront**, which caches the frontend at the edge and passes `/api/*` through uncached. The same two images run on **ECS Fargate** inside a VPC, as 2 to 4 tasks spread over two availability zones. Both containers share the task's network, so nginx reaches the API on `127.0.0.1:8000` (set through the `API_UPSTREAM` variable). The task gets S3 access from its **IAM task role**: no keys anywhere.

## Tech stack

| Area | In use | Coming next |
|---|---|---|
| Backend | Python, FastAPI, Uvicorn, boto3, pytest, moto, ruff | |
| Frontend | HTML, CSS, JavaScript, served by nginx | |
| Cloud | AWS S3, IAM, ECR, ECS Fargate (ARM64), Application Load Balancer, VPC, CloudFront (HTTPS), Application Auto Scaling | Custom domain with Route 53 and ACM |
| Containers | Docker (slim, non-root image), Docker Compose, nginx reverse proxy, health checks | |
| Infrastructure as Code | Terraform: two roots with separate state (long-lived storage, short-lived app layer) | |
| Observability | CloudWatch Logs (structured JSON), Logs Insights, metrics, alarms, dashboard, SNS email alerts | |
| CI/CD | GitHub Actions (CI, release, deploy), OIDC to AWS, rulesets, environments with approval | |
| Tooling | Bash scripts (strict mode) | |

## API

| Method | Path | Response |
|---|---|---|
| `GET` | `/health` | `200 {"status":"ok"}`, used by health checks |
| `GET` | `/api/pdfs` | `200` JSON list of PDFs with size and last-modified date |
| `GET` | `/api/pdfs/{name}` | `307` redirect to a presigned S3 URL (`?download=true` downloads instead of displaying); `404` if missing; `400` for invalid names |

Interactive API docs are available at `/docs` while the API runs.

## Project structure

```
pdf-portal/
├── .github/workflows/
│   ├── ci.yml                 # every PR: ruff, pytest, terraform fmt/validate, arm64 image builds
│   ├── release.yml            # every merge to main: build + push images to ECR (OIDC)
│   └── deploy.yml             # button: terraform apply/destroy of infra/app, needs approval
├── compose.yaml               # the whole local stack: web + api
├── backend/
│   ├── main.py                # FastAPI app
│   ├── requirements.txt       # pinned production dependencies
│   ├── requirements-dev.txt   # test and lint tools (pytest, moto, ruff)
│   ├── pyproject.toml         # pytest and ruff settings
│   ├── tests/
│   │   ├── conftest.py        # fixtures: fake env vars, moto S3 bucket, test client
│   │   └── test_api.py        # API tests, no real AWS needed
│   ├── Dockerfile             # slim, non-root image
│   ├── .dockerignore
│   └── .env.example           # configuration template
├── frontend/
│   ├── index.html · styles.css · app.js
│   ├── config.js              # API address when run without Docker
│   ├── config.docker.js       # same-origin config, copied into the image as config.js
│   ├── nginx.conf.template    # static files + /api/ proxy to ${API_UPSTREAM} + /health
│   └── Dockerfile             # nginx image with the frontend
├── infra/                     # Terraform, long-lived layer (never destroyed)
│   ├── versions.tf            # Terraform and AWS provider version pins
│   ├── backend.tf             # remote state in S3 with lockfile locking
│   ├── providers.tf           # region and default tags
│   ├── variables.tf · outputs.tf
│   ├── s3.tf                  # PDF bucket, versioning, public access block, encryption
│   ├── ecr.tf                 # image repositories: immutable tags, scan on push, keep last 10
│   ├── iam-github.tf          # GitHub OIDC provider + release and deploy roles
│   ├── alerts.tf              # SNS alert topic + email subscription (address in terraform.tfvars, not committed)
│   ├── .terraform.lock.hcl    # exact provider version and checksums (committed)
│   └── app/                   # short-lived layer, own state, destroyed after each session
│       ├── network.tf         # VPC, 2 public subnets, internet gateway, routes
│       ├── security.tf        # security groups: internet → ALB → tasks
│       ├── alb.tf             # load balancer, target group, listener
│       ├── iam.tf             # task execution role + task role (read pdfs/* only)
│       ├── ecs.tf             # log group, cluster, task definition, service
│       ├── monitoring.tf      # alarms on the golden signals + CloudWatch dashboard
│       └── data.tf · variables.tf · outputs.tf · versions.tf · backend.tf · providers.tf
├── sample-pdfs/               # local test files (not committed)
└── scripts/
    ├── check-tools.sh         # verifies tools and AWS login
    └── dev-up.sh              # starts the stack with temporary AWS credentials
```

## Configuration

All settings come from environment variables, so the same code runs locally, in Docker and on AWS.

| Variable | Required | Default | Purpose |
|---|---|---|---|
| `S3_BUCKET` | yes | – | Bucket holding the PDFs |
| `AWS_REGION` | yes | – | Bucket region, e.g. `eu-north-1` |
| `S3_PREFIX` | no | `pdfs/` | Key prefix of the PDFs |
| `URL_EXPIRY_SECONDS` | no | `300` | Lifetime of presigned URLs |
| `CORS_ORIGINS` | no | empty | Comma-separated origins allowed to call the API. Not needed with Docker Compose (same origin) |

AWS credentials are **never** stored in the code or in `.env`. Locally they come from `aws login` (temporary credentials); on AWS they will come from an IAM role.

## Run locally

**Prerequisites:** Docker Desktop, AWS CLI v2 with `aws login`, and an S3 bucket with PDFs under `pdfs/`.

```bash
./scripts/check-tools.sh                  # check tools and AWS login
cp backend/.env.example backend/.env      # then set S3_BUCKET and AWS_REGION
./scripts/dev-up.sh                       # build and start the stack
```
Open http://localhost:8080. Stop with Ctrl + C, then run `docker compose down`.

`dev-up.sh` fetches temporary AWS credentials and passes them only to Docker Compose, so they never stay in your terminal.

Useful commands while it runs: `docker compose ps` (status and health), `docker compose logs -f api` (follow the API logs).

## Tests and linting

The tests run against an in-memory fake S3 ([moto](https://github.com/getmoto/moto)), so they need no AWS account or credentials.

```bash
cd backend
source .venv/bin/activate
pip install -r requirements-dev.txt
ruff check . && ruff format --check . && pytest --cov=main --cov-report=term-missing
```
Current coverage of `main.py`: 95%.

## Infrastructure (Terraform)

The PDF bucket and its settings (versioning, Block Public Access, SSE-S3 encryption) are managed by Terraform in `infra/`. The bucket was created by hand first and then adopted with `import` blocks; `prevent_destroy` protects it from accidental deletion.

```bash
aws login                                  # temporary credentials, no access keys
cd infra
terraform init                             # download the provider, connect to the S3 state
terraform fmt -check -recursive && terraform validate
terraform plan                             # "No changes" = AWS matches the code
terraform apply                            # only after reading the plan
```

State is stored in a separate, versioned bucket (`pdf-portal-tfstate-zarrar27-2026`) with S3-native locking. That state bucket is the one resource created by hand (bootstrap), because Terraform needs it before it can read any state.

## Deploy to AWS

Images are tagged with the Git commit they were built from, so every running version can be traced back to its code.

```bash
aws login
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
REGISTRY="$ACCOUNT_ID.dkr.ecr.eu-north-1.amazonaws.com"
TAG=$(git rev-parse --short HEAD)                 # build from a clean, committed tree

aws ecr get-login-password --region eu-north-1 | docker login --username AWS --password-stdin "$REGISTRY"
docker build --platform linux/arm64 --provenance=false -t "$REGISTRY/pdf-portal-api:$TAG" backend
docker build --platform linux/arm64 --provenance=false -t "$REGISTRY/pdf-portal-web:$TAG" frontend
docker push "$REGISTRY/pdf-portal-api:$TAG"
docker push "$REGISTRY/pdf-portal-web:$TAG"

cd infra/app
terraform init
terraform apply -var="image_tag=$TAG"           # waits until the service is healthy
terraform output app_url                          # the CloudFront HTTPS address
```

**Costs and the destroy routine.** The load balancer, its public IPv4 addresses and the Fargate tasks are billed per hour, even without visitors (CloudFront itself is pay per request and stays in the free tier here). The app layer is therefore created for a working session and removed afterwards:

```bash
terraform destroy -var="image_tag=$TAG"         # only infra/app; bucket and ECR are in a separate state
```

Tasks run in public subnets with a public IP to avoid the cost of a NAT gateway; their security group only accepts traffic from the load balancer. A production setup would use private subnets with a NAT gateway or VPC endpoints.

## CI/CD

```mermaid
flowchart LR
    PR[Pull request] --> CI[ci.yml<br/>ruff · pytest · terraform validate · docker build]
    CI -->|4 required checks green| M[Merge to main]
    M --> R[release.yml<br/>build arm64 images, push to ECR]
    R --> D[deploy.yml<br/>Run workflow: apply or destroy]
    D -->|approval in production environment| AWS[ECS Fargate behind ALB]
```

| Workflow | Trigger | AWS access | What it does |
|---|---|---|---|
| `ci.yml` | every pull request and push to `main` | none | lint, format check, tests, `terraform fmt`/`validate` for both roots (`init -backend=false`), arm64 image builds on a native arm64 runner |
| `release.yml` | merge to `main` (or manual) | role `pdf-portal-github-ecr-push`, only from `main` | builds both images, pushes them to ECR tagged with the short commit SHA; skips tags that already exist |
| `deploy.yml` | **Run workflow** button (`apply` or `destroy`, optional image tag for rollbacks) | role `pdf-portal-github-deploy`, only via the `production` environment | `terraform apply`/`destroy` in `infra/app`, after manual approval; prints the app URL in the run summary |

**No AWS keys are stored in GitHub.** Workflows get temporary credentials through **OIDC**: GitHub signs a short-lived token, and the IAM roles' trust policies only accept tokens for this repository's `main` branch (release) or its `production` environment (deploy). The roles and the OIDC provider live in `infra/iam-github.tf` and are applied locally, so the pipeline can never change its own permissions.

**`main` is protected by a ruleset:** changes need a pull request with all four CI checks green, and force pushes and deletion are blocked.

**To deploy:** Actions → *Deploy app layer* → *Run workflow* → `apply` → approve. When done, run it again with `destroy`.

## Monitoring

The API writes **one JSON log line per request** (method, path, status, duration, PDF name; health checks are skipped). Metrics come from the load balancer and ECS automatically. Alarms notify an **SNS topic** that emails both the problem and the recovery.

| Alarm | Golden signal | Fires when |
|---|---|---|
| `pdf-portal-no-healthy-targets` | availability | no healthy task behind the load balancer for 2 minutes (missing data counts as down) |
| `pdf-portal-app-5xx` | errors | 5 or more server errors per minute from the app, in 2 of 3 minutes |
| `pdf-portal-alb-5xx` | errors | 5 or more 502/503/504 from the load balancer, in 2 of 3 minutes |
| `pdf-portal-latency-p95` | latency | p95 response time above 1 second, in 3 of 5 minutes |
| `pdf-portal-cpu-high` | saturation | average task CPU above 80%, in 3 of 5 minutes |

The **`pdf-portal` dashboard** shows traffic, errors, p50/p95 latency, CPU and memory, healthy tasks and a table of the most opened PDFs. Alarms and dashboard live in `infra/app` and come and go with the app layer; the SNS topic lives in `infra/` so the email subscription only has to be confirmed once.

Example **Logs Insights** queries on `/ecs/pdf-portal`:

```
filter logger = "pdf_portal.access"
| stats count(*) as requests, pct(duration_ms, 95) as p95_ms by path
| sort requests desc
```

```
filter logger = "pdf_portal.access" and ispresent(pdf)
| stats count(*) as opens by pdf
| sort opens desc
```

Tested both ways: `aws cloudwatch set-alarm-state` for the notification path, and stopping the running task, which fired the alarm, let ECS start a replacement and sent the recovery email.

## Scaling and delivery

| Piece | Setting | Why |
|---|---|---|
| **CloudFront** | default `*.cloudfront.net` certificate, `redirect-to-https`, HTTP/2 and HTTP/3, `PriceClass_100` | HTTPS without buying a domain; cheapest set of edge locations (Europe and North America) |
| Default behavior | `Managed-CachingOptimized` | frontend files are served from the edge |
| `/api/*` behavior | `Managed-CachingDisabled` + `Managed-AllViewerExceptHostHeader` | presigned URLs expire after 5 minutes, so API answers are never cached; query strings like `?download=true` still reach the API |
| **ALB lock 1** | security group allows port 80 only from the AWS-managed prefix list `com.amazonaws.global.cloudfront.origin-facing` | nobody can reach the load balancer directly |
| **ALB lock 2** | CloudFront adds a secret `X-Origin-Verify` header (`random_password`); a listener rule forwards only when it matches, everything else gets `403` | blocks other people's CloudFront distributions, which come from the same IP ranges |
| **Auto scaling** | min 2, max 4 tasks; target tracking on CPU (60%) and `ALBRequestCountPerTarget` (300/minute); scale out after 60 s, scale in after 300 s | one task per AZ at all times, capped cost, scale out fast and in slowly |
| `ignore_changes = [desired_count]` | on the ECS service | after creation the autoscaler owns the task count, so Terraform plans don't fight it |

**Tested:**

- `http://` answers `301` to `https://`, and the browser shows the padlock.
- A direct request to the load balancer times out (dropped by the security group).
- `app.js`: first `Miss from cloudfront`, then `Hit from cloudfront`. `/api/pdfs`: always `Miss`.
- Stopping one of two tasks while requesting the API every second for a minute: **60 of 60 answers were `200`**.
- About 18,000 API requests in 3 minutes: the autoscaler went from 2 straight to the maximum of **4 tasks**, and back to 2 after the load stopped.

## Security decisions

- **Private bucket** with Block Public Access; files are only reachable through short-lived presigned URLs.
- **Least privilege:** the API only needs `s3:ListBucket` and `s3:GetObject` on one bucket.
- **Input validation:** file names containing `/` or `\`, or not ending in `.pdf`, are rejected (path traversal protection).
- **XSS protection:** the frontend inserts data with `textContent`, never `innerHTML`.
- **No secrets in Git or images:** `.env` is ignored by both `.gitignore` and `.dockerignore`.
- **Non-root API container** built from a slim base image.
- **API not published:** only nginx is reachable from the host; the API sits inside the Docker network.
- **Fail fast:** the API refuses to start without its required settings.
- **IAM task role on AWS:** the container gets temporary credentials automatically and may only list the bucket and read `pdfs/*`.
- **HTTPS for visitors:** CloudFront redirects HTTP to HTTPS. (CloudFront to the load balancer is HTTP inside AWS's network; end-to-end TLS would need a custom domain and an ACM certificate.)
- **Locked origin:** the load balancer accepts only CloudFront's IP ranges and only requests carrying the secret origin header; the secret lives in the encrypted Terraform state, never in Git.
- **Network least privilege:** tasks accept traffic only from the load balancer's security group and may only make outbound HTTPS calls.
- **Immutable image tags** in ECR with vulnerability scanning on push.
- **Keyless CI/CD:** GitHub Actions authenticates to AWS with OIDC; trust policies check the exact repository and branch or environment.
- **Least-privilege pipeline roles:** the release role can only push to the two ECR repositories; the deploy role is limited to one region, the `pdf-portal-ecs-*` roles and the app layer's state file, and needs a human approval.
- **Script injection protection:** workflow inputs reach shell steps only as environment variables and are validated.

## Roadmap

- [x] Bash tooling and Git feature-branch workflow
- [x] FastAPI backend
- [x] S3 storage with presigned URL redirects
- [x] Static frontend with configurable CORS
- [x] Docker image for the API
- [x] Docker Compose with an nginx reverse proxy
- [x] Automated tests and linting
- [x] Infrastructure as code with Terraform
- [x] CI/CD with GitHub Actions (OIDC, no stored keys)
- [x] Deployment to AWS ECS Fargate behind a load balancer
- [x] Monitoring and alarms with CloudWatch
- [x] CloudFront CDN, HTTPS and auto scaling

## Lessons learned

- **New S3 buckets and DNS propagation:** presigned URLs on the global endpoint failed for a freshly created bucket; using the regional endpoint (`s3.eu-north-1.amazonaws.com`) fixed it permanently.
- **The credential provider chain:** stale credentials in environment variables override a fresh `aws login`, which is a strong argument for IAM roles in production.
- **Layer caching:** copying `requirements.txt` before the code keeps rebuilds down to seconds.
- **Compose reads the whole file for every command:** a fail-fast `${VAR:?}` on credentials broke even `docker compose ps`, so the check moved into the start script and the variables became pass-through.
- **Restart policies ignore manual stops:** `docker compose kill` is respected as intentional; only a process that exits by itself is restarted.
- **A passing test proves only what its assert can distinguish:** removing the sort did not fail any test, because S3 already returns keys in alphabetical order. Breaking code on purpose shows what a test really checks.
- **Generated import config is a draft, not code:** `terraform plan -generate-config-out` copied read-only and deprecated attributes (`arn`, `bucket_prefix`, inline `versioning`) and failed; four short hand-written resources gave a clean `4 to import, 0 to change` plan.
- **Drift detection:** versioning was suspended by hand, `terraform plan` showed `~ status = "Suspended" -> "Enabled"`, and `terraform apply` restored it. The code in Git stays the source of truth.
- **Split Terraform state by lifecycle:** the bucket and ECR live in `infra/`, the hourly-billed app layer in `infra/app/` with its own state. `terraform destroy` there physically cannot touch the bucket.
- **ARM64 end to end:** images built natively on an Apple Silicon Mac run on Graviton Fargate tasks, which are also about 20% cheaper. The task definition's `cpu_architecture` must match the image, or the task fails with `exec format error`.
- **Provenance attestations in ECR:** BuildKit pushed an image index, the image and an attestation for one build, which counts three times against an image-count lifecycle rule. `--provenance=false` gives one plain image per push.
- **Explicit `depends_on`:** the ECS service never references the listener, but ECS needs the target group attached to a load balancer first. When no reference shows Terraform the order, it has to be written down.
- **GitHub's immutable OIDC subject (2026):** repositories created after mid-July 2026 send `repo:owner@ownerID/repo@repoID:...` instead of `repo:owner/repo:...`, so the first release failed with `Not authorized to perform sts:AssumeRoleWithWebIdentity`. The exact prefix is shown under Settings → Actions → OIDC.
- **`aud` and `sub` are different checks:** a swapped value in the trust policy gives the same vague error; reading the applied policy line by line found it.
- **Tuning least privilege with AccessDenied:** each error names the missing action and resource. Read-only wildcards (`ecr:Describe*`, `ecr:List*`, `s3:GetBucket*`) on specific ARNs ended the loop, and `git diff` between commits showed when a statement had been deleted by mistake.
- **A failed apply is not lost:** Terraform records what it created in the state, so the next apply continues and a destroy cleans up everything.
- **Logs are only useful if they can be queried:** one JSON line per request turned questions like "which PDFs are opened most?" into a one-line Logs Insights query. Skipping health checks keeps out thousands of useless lines a day.
- **Alarms need patience:** "2 of 3 minutes" thresholds and recovery emails avoid alarm fatigue. When ECS heals faster than the alarm window, no email is the correct outcome.
- **`(known after apply)` is not a deletion:** a plan showed the whole deploy policy as removed because it referenced a topic ARN that did not exist yet. The data source that builds the new policy showed every statement was kept.
- **"Error from cloudfront" means the origin answered with an error code:** `curl -I` sends `HEAD`, which FastAPI's `GET` routes answer with `405`. A real `GET` returned `200`. Check the status code before blaming the CDN.
- **Target tracking calculates, it doesn't step:** at ten times the target request rate it jumped from 2 to the maximum of 4 in one action. `max_capacity` is what keeps a traffic spike from becoming a surprise bill.
- **Global services need global permissions:** CloudFront's API lives in `us-east-1`, so a policy limited to `eu-north-1` blocks it; it gets its own statement without the region condition.
