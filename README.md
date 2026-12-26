# Multi Stack Samples
Samples of multiple application stacks, with varying design patterns organized into modules. Mostly created as a personal curiosity to compare designs, using a streamlined setup and teardown method.

## Project highlights

- **Infrastructure as code:** Modular Terraform provisions the network, data stores, and application workloads, with an `ENABLE_EPHEMERAL` option for the application stack.
- **Private workloads:** The API, database bootstrap task, and PostgreSQL RDS run in private subnets; the ALB is internal, tasks have no public IPs, and VPC endpoints provide AWS service connectivity without NAT.
- **Managed Terraform state:** Application and bootstrap-resource state uses S3 with versioning, server-side encryption, public access blocked, and native state locking.
- **CI/CD:** GitHub Actions uses OIDC for AWS access, builds and publishes container images, plans and deploys infrastructure, and runs live API checks after deployment. Pull requests also build the API.
- **Mixed AWS workloads:** A NestJS API and scheduled EventBridge-to-SNS-to-SQS container Lambda share DynamoDB event storage; the API also uses PostgreSQL with IAM database authentication.

## Repository layout

- The Terraform root configures the AWS network and the web API in `main.tf` and `modules/`.
- `modules/bootstrap_state/` creates the remote state bucket; `modules/bootstrap_resources/` manages the resource group and ECR repositories with remote state.
- `modules/web_api/` and `modules/sqs_consumer/` contain the application image build contexts.
- The SQS consumer dependencies are managed by `uv` in `modules/sqs_consumer/pyproject.toml` and `uv.lock`, and installed in its Lambda image at build time. Its `justfile` provides local dependency-install and test tasks.
- `modules/dynamodb/` provides the shared DynamoDB events table used by both workloads.
- `scripts/` contains Terraform lifecycle, image publishing, live-test, and repository-wide lint/format scripts.

## Workload documentation

See the [Web API module README](modules/web_api/README.md) for API behavior, configuration, local development, and tests. See the [SQS consumer module README](modules/sqs_consumer/README.md) for its event flow, Terraform module usage, and local development.

## Prerequisites

- Terraform `~> 1.17.3` and AWS CLI for infrastructure and live checks.
- AWS credentials with access to the configured Terraform state backend and permission to call `sts:GetCallerIdentity`. The live runner does not apply or destroy infrastructure.
- Node.js 26 and npm for local API development and live checks.
- Docker with Buildx, ECR push permissions, and SSM parameter write access to publish both images and record their tags.

The repository-wide unit-test runner requires Python 3 and installs `uv` 0.14.0 and `just` 1.59.0 when they are not already available. The SQS consumer tests use Python 3.15, which `uv` downloads as a managed interpreter if needed.

## Lint and format

Run `bash ./scripts/lint-format.sh` to format Terraform, TypeScript, and Python modules and lint the application code. It requires Terraform, npm with the `modules/web_api/` dependencies installed, and `uv`; Ruff is run through `uv` at a pinned version. Terraform validation initializes each Terraform root with the backend disabled, so it does not access AWS state.

## Configure

The application Terraform root uses uppercase variable names, supplied through matching `TF_VAR_*` environment variables. Copy `example.env` to a private `.prod.env` and replace the example values. The scripts automatically source this trusted shell-compatible file when it exists; set `PROD_ENV_FILE` to use a different file:

```bash
cp example.env .prod.env
# Edit .prod.env with your values.
```

Sourcing `.prod.env` executes it as shell code; only source files you trust. Keep `.prod.env` and Terraform state out of version control.

## Bootstrap and ECR repositories

The application root looks up existing ECR repositories named `api-${TF_VAR_ECR_REPOSITORY_NAME}` and `sqs-handler-${TF_VAR_ECR_REPOSITORY_NAME}`. First, to create the S3 bucket named by `TF_BACKEND_BUCKET`, then create the repositories, their lifecycle policies, and a resource group, run:

```sh
bash ./scripts/bootstrap-terraform.sh
```

Only the state-bucket resources remain in local state at `modules/bootstrap_state/terraform.tfstate`; the other bootstrap resources use the remote bucket at the object key `${TF_BACKEND_KEY}.bootstrap`, separate from the application state key. The bucket root must be run first because it creates the backend used by the resources root. The bootstrap AWS provider explicitly selects the AWS CLI profile `deployment`; configure that profile before using it (for example, `aws configure --profile deployment`).

If the local `bootstrap_state` state is missing or has lost resource entries, the script checks AWS and imports the existing state bucket, versioning, encryption, and public-access configuration before applying. Missing bucket settings are left for Terraform to create; AWS lookup errors stop the script rather than risking duplicate resources. Recovery applies only to `bootstrap_state`; it does not recover the remote `bootstrap_resources` state, so preserve and migrate that state when upgrading an existing deployment.

## Publish the images

The local publishing script reads `TF_VAR_REGION`, `TF_VAR_ENVIRONMENT`, and `TF_VAR_ECR_REPOSITORY_NAME` from the configured `.prod.env`, so only `TAG` needs to be supplied for each run. Both ECR repositories must exist, and AWS CLI credentials must be authorized to push images and update SSM parameters; Docker Buildx is also required. The script builds and pushes the API and SQS consumer images from `modules/web_api/` and `modules/sqs_consumer/`, using the same `TAG` for both. ECR repositories are configured with immutable tags, so choose a new valid tag for every push. The script writes the tag to `/web_api/${TF_VAR_ENVIRONMENT}/ecr_tag` and `/sqs_consumer/${TF_VAR_ENVIRONMENT}/ecr_tag` in `TF_VAR_REGION` after both images have been pushed.

```bash
TAG="local-$(date +%Y%m%d%H%M%S)-$$" ./scripts/publish-images.sh
```

The plan, apply, and destroy scripts read the image tags from the environment-specific SSM parameters; they do not require `TAG`. Planning records both tags beside the saved plan, and apply reloads them and refuses a mismatch, so create a new plan if either parameter changes after planning. The deployment identity needs `ssm:GetParameter` in addition to the publish identity's `ssm:PutParameter` permission.

## Application infrastructure

The application scripts are in `scripts/`. Before planning, publish both images as described above; the plan script reads their tags from SSM, initializes the configured backend, validates the configuration, writes a saved plan, and prints it.

### Architecture

```mermaid
flowchart LR
  client[API clients]

  subgraph aws[AWS account]
    dns[Route 53 API alias]
    cloudfront[CloudFront<br/>HTTPS; US geo allowlist]
    dns --> cloudfront
    cloudfront -->|HTTPS VPC origin| alb

    ecr[ECR images<br/>repositories in bootstrap state]

    subgraph vpc[VPC with public and private subnets]
      igw[Internet Gateway<br/>attached to public subnets]
      subgraph public[Public subnets]
        no_public_workloads[No workloads]
      end
      subgraph private[Private subnets]
        alb[Internal Application Load Balancer<br/>HTTPS with ACM]
        api[ECS Fargate web_api service<br/>1-2 tasks; no public IP]
        db_bootstrap[One-off Fargate DB bootstrap<br/>no public IP]
        alb -->|forward to API over HTTP| api
        rds[Private PostgreSQL RDS<br/>IAM database authentication]
        endpoints[VPC endpoints<br/>S3, ECR API/Docker, CloudWatch Logs, Secrets Manager]
      end
      api -->|IAM-authenticated SQL| rds
      api -.-> endpoints
      db_bootstrap -.-> endpoints
      rds --> master_secret[RDS-managed master secret]
      master_secret -->|bootstrap only| db_bootstrap
      db_bootstrap -->|create app login and run migrations| rds
    end

    events[DynamoDB events table<br/>partition key: type; sort key: id]
    scheduler[EventBridge Scheduler<br/>every 10 minutes]
    sns[SNS topic]
    queue[SQS app-updates queue]
    dlq[SQS dead-letter queue]
    consumer[Lambda image consumer]

    scheduler --> sns --> queue --> consumer
    queue -->|after 5 receives| dlq
    consumer -->|PutItem| events
    api -->|PutItem and Query| events
    ecr -->|API image| api
    ecr -->|API image for bootstrap| db_bootstrap
    ecr -->|consumer image| consumer
  end

```

The API hostname aliases to CloudFront, which reaches the internal ALB through a VPC origin; the API tasks, database bootstrap task, and RDS use private subnets. The network module creates VPC endpoints for S3, ECR, CloudWatch Logs, and Secrets Manager before the bootstrap task runs, so the task has no public IP or NAT dependency. When `ENABLE_EPHEMERAL=false`, the VPC and DynamoDB table remain, while the application services, VPC endpoints, and RDS are omitted. The database bootstrap task runs once before the API service and must complete successfully. The separate `bootstrap_state` state creates the remote S3 state bucket; `bootstrap_resources` creates the AWS Resource Group and ECR repositories.

### Monthly cost estimate

Approximate `us-east-1` On-Demand costs for the application root with `ENABLE_EPHEMERAL=true`, using the region in `example.env` and AWS prices checked on 2026-12-26. Infrastructure rates use the AWS Pricing API where available, and service pricing pages supply DynamoDB request rates and CloudFront allowances. Calculations use a 730-hour month; actual charges vary with region, month length, workload, and account eligibility.

| Charge | Baseline usage | Monthly | High usage | Monthly |
| --- | --- | ---: | --- | ---: |
| RDS PostgreSQL | One `db.t4g.micro` for 730 hours (`$0.016/hour`) plus 20 GiB storage (`$0.115/GiB-month`, `gp2`) | $13.98 | Same instance and storage | $13.98 |
| API on Fargate | One 0.25-vCPU / 0.5-GiB task for 730 hours | $9.01 | Two such tasks for 730 hours each | $18.02 |
| Application Load Balancer | 730 hours (`$0.0225/hour`) plus 1 average LCU for 730 hours (`$0.008/LCU-hour`) | $22.27 | 730 hours plus 3 average LCUs for 730 hours | $33.95 |
| Interface VPC endpoints | Four endpoints, each in one subnet/AZ, for 730 hours (`$0.01/endpoint-hour`) | $29.20 | Same four endpoints and hours | $29.20 |
| CloudFront | 10,000 HTTPS requests and 10 GB US data out, within the published monthly free allowance | $0.00 | 20 million HTTPS requests and 2,000 GB US data out; after the first 10 million requests and 1,000 GB allowance: `10M × $0.000001 + 1,000 GB × $0.085` | $95.00 |
| DynamoDB on-demand | 14,380 write units (4,380 scheduled plus 10,000 application writes) and 10,000 read units | $0.01 | 1,004,380 write units and 1,000,000 read units | $0.75 |
| **Estimated subtotal** |  | **$74.47** |  | **$190.90 (~$191)** |

The Fargate calculation is `(0.25 × $0.04048/vCPU-hour + 0.5 × $0.004445/GiB-hour) × 730` per task. The RDS module uses the AWS provider's `gp2` default because its `storage_type` is unset. DynamoDB is `PAY_PER_REQUEST`; the estimate uses `$0.625` per million write request units and `$0.125` per million read request units, with one unit per assumed write up to 1 KiB and one read unit per assumed read up to 4 KiB. CloudFront usage is US-only per the distribution's geo restriction. AWS's published pay-as-you-go allowance is 1 TB and 10 million requests per month; the remaining high-usage transfer is priced at `$0.085/GB` and HTTPS requests at `$0.000001/request`. The four interface endpoint prices exclude data processing, charged at `$0.01/GB`; the S3 and DynamoDB gateway endpoints have no hourly endpoint charge.

The high-usage case assumes both API tasks run all month at On-Demand rates, even though the ECS capacity-provider strategy can use Fargate Spot; the ALB's average LCU count is an estimate, not inferred from request count. CloudFront flat-rate plans were considered: the `$15` Pro plan does not include private VPC origins, while the `$200` Business plan does and costs more than the modeled `$95` high-usage CloudFront pay-as-you-go charge, so neither is applied.

This is a usage estimate, not a complete account bill. It excludes CloudWatch logs/metrics, Secrets Manager, ECR image storage, the separate bootstrap resources and S3 Terraform state bucket, Route 53 hosted-zone/domain charges, inter-AZ transfer, database backups/snapshots beyond included allowances, endpoint data processing, taxes, and the low-volume EventBridge/SNS/SQS/Lambda scheduled pipeline (the schedule produces about 4,380 events per 730-hour month). DynamoDB storage beyond its included allowance and any extra indexes or retries are also excluded. See [CloudFront pricing](https://aws.amazon.com/cloudfront/pricing/pay-as-you-go/) and [DynamoDB On-Demand pricing](https://aws.amazon.com/dynamodb/pricing/on-demand/) for current allowances and rates.

### Deploy Infrastructure

```bash
plan_file="production-$(date +%Y%m%d%H%M%S).tfplan"; bash ./scripts/plan-terraform.sh "$plan_file"; bash ./scripts/apply-terraform.sh "$plan_file" "$?"
```

The apply script asks you to type `yes` before applying unless `--approved` is supplied. It applies only when passed plan status `2`; inspect the saved plan before approving. Plan files and state can contain sensitive values, so store them privately.

To initialize without planning, run `bash ./scripts/init-terraform.sh`. To destroy only the application root using the configured application backend, run `bash ./scripts/destroy-terraform.sh`; Terraform's confirmation remains enabled. This does not destroy resources owned by the separate bootstrap state.

## Live check

Run the deployed API check with Node.js 26, npm, Terraform, and AWS CLI credentials configured:

```bash
bash ./scripts/test-live.sh
```

The runner initializes the application backend, reads `aws_account_id`, `aws_region`, and `api_url` from application state, and verifies that the active AWS identity and `TF_VAR_REGION` match the deployment. Apply the current application configuration once before the first run so those outputs exist. It delegates the checks to the shared Node suite and does not apply or destroy infrastructure or inspect bootstrap state.

Select the deployment and backend settings in `.prod.env`, or point `PROD_ENV_FILE` at a different trusted environment file. For example:

```bash
PROD_ENV_FILE=/path/to/staging.env LIVE_TEST_ATTEMPTS=20 LIVE_TEST_DELAY_SECONDS=3 bash ./scripts/test-live.sh
```

The suite checks event readiness and the event POST/GET round trip, then creates, lists, reads, updates, and deletes a uniquely marked document. The event check leaves one test event in DynamoDB; documents are deleted on success, and cleanup is attempted if a later document assertion fails. The API must be reachable over HTTPS from the machine running the check. CloudFront geographic restrictions may block hosted runners. Retry behavior can be adjusted with `LIVE_TEST_ATTEMPTS` and `LIVE_TEST_DELAY_SECONDS`.

### GitHub Actions live checks

The production deployment jobs use the GitHub Environment named `production`. The live-check workflow can also be started manually with another GitHub Environment, or is called with `production` after deployment. Configure variables and secrets under **Settings → Environments → `production`** (or the selected Environment).

Add these as **variables** to the `production` GitHub Environment. The deployment jobs select this Environment before reading its variables:

| Production Environment variable | Purpose |
| --- | --- |
| `AWS_REGION` | AWS region for the application; also used as the Terraform backend region by the deployment workflow. |
| `APPLICATION_NAME` | Terraform application/resource name. |
| `DOMAIN` | Application domain name. |
| `ECR_REPO_NAME` | Unique suffix used for the API and SQS consumer ECR repositories. |
| `ENABLE_EPHEMERAL` | Terraform boolean; set to `true` to create ephemeral application resources or `false` to omit them. |

Add these as **secrets** to the `production` GitHub Environment. For a manually selected live-test Environment other than `production`, configure its matching role secret there too:

| Production Environment secret | Purpose |
| --- | --- |
| `OWNER` | Terraform resource owner value. |
| `TF_BACKEND_BUCKET` | S3 bucket containing the application's Terraform state. |
| `TF_BACKEND_KEY` | S3 object key for the application's Terraform state. |
| `AWS_ECR_PUSH_ROLE_ARN` | OIDC role used to publish the container images to ECR. |
| `AWS_PLAN_ROLE_ARN` | OIDC role used to create the Terraform plan. |
| `AWS_DEPLOY_ROLE_ARN` | OIDC role used to apply the Terraform plan. |
| `AWS_LIVE_TEST_ROLE_ARN` | OIDC role used by the live API checks. |

For a manually selected live-test Environment other than `production`, configure its `AWS_LIVE_TEST_ROLE_ARN` secret and `TF_BACKEND_BUCKET`/`TF_BACKEND_KEY` secrets for that deployment. Add `AWS_REGION` there if the live check should use a different region. These live-test Environment variables are optional because the workflow has defaults: `DEPLOYMENT` defaults to the selected Environment name, `TF_BACKEND_REGION` defaults to `AWS_REGION`, `LIVE_TEST_ATTEMPTS` defaults to `12`, and `LIVE_TEST_DELAY_SECONDS` defaults to `5`. Set the first two only when the Terraform deployment name or backend region differs; set the retry values only to override the defaults.

Each AWS role ARN must trust this repository's GitHub OIDC identity. The live-test role should allow only identity verification and state reads (`sts:GetCallerIdentity`, `s3:ListBucket`, `s3:GetBucketLocation`, and `s3:GetObject`); it must not allow state writes or infrastructure changes. The workflow grants repository read and OIDC-token permissions. Hosted runner reachability may still be blocked by CloudFront geographic restrictions.
