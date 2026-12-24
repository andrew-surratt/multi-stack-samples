# Multi Stack Samples
Samples of multiple application stacks, with varying design patterns organized into modules. Mostly created as a personal curiosity to compare designs, using a streamlined setup and teardown method.

## Repository layout

- The Terraform root configures the AWS network and the web API in `main.tf` and `modules/`.
- `modules/bootstrap_state/` creates the remote state bucket; `modules/bootstrap_resources/` manages the resource group and ECR repositories with remote state.
- `modules/web_api/` and `modules/sqs_consumer/` contain the application image build contexts.
- The SQS consumer dependencies are managed by `uv` in `modules/sqs_consumer/pyproject.toml` and `uv.lock`, and installed in its Lambda image at build time. Its `justfile` provides local dependency-install and test tasks.
- `modules/dynamodb/` provides the shared DynamoDB events table used by both workloads.
- `scripts/` contains Terraform lifecycle, image publishing, and live-test scripts.

## Shared DynamoDB events table

The application root creates one on-demand DynamoDB table named `events` through `modules/dynamodb/`. Its string partition key is `type` and its string sort key is `id`; every item must provide both. The `web_api` ECS task and `sqs_consumer` Lambda both receive the table name through `EVENTS_TABLE_NAME`. The API role can query and write the table; the Lambda role can only write items. Neither role permits DynamoDB scans.

The module also supports an optional sort key and DynamoDB streams for other callers; it outputs the table name, ID, ARN, and stream metadata.

## Private PostgreSQL IAM authentication

When `ENABLE_EPHEMERAL=true`, the application root also provisions a private PostgreSQL RDS instance in the network module's private subnets. Public access is disabled and IAM database authentication is enabled. PostgreSQL ingress is limited to the `web_api` task security group and a dedicated bootstrap-task security group.

After RDS is available, Terraform runs a one-off Fargate task using the same API image as the deployment. It uses the managed master secret only to create the configured PostgreSQL login, grant it `rds_iam`, and grant `CONNECT`, `USAGE`, and `CREATE` on the application database schema. The bootstrap task then uses its task role's narrowly scoped `rds-db:connect` permission to apply the Drizzle migrations. Terraform waits for successful migration completion before creating the `web_api` service; a failed bootstrap or migration fails the apply.

The bootstrap task runs in a private subnet without a public IP. The network module creates VPC endpoints for ECR, S3, CloudWatch Logs, and Secrets Manager before the task runs, so it can pull the API image, write logs, and retrieve the RDS-managed master secret without a NAT gateway. It has no inbound security-group rules; its security group is allowed to connect to the private RDS instance. Its execution role can pull the API image from its specific ECR repository, read only the RDS-managed master secret, and write to its short-retention CloudWatch log group; the separate task role can only connect to the configured PostgreSQL login. The master secret is injected into the bootstrap container only and is never provided to `web_api`.

The Terraform apply identity needs `ecs:RunTask`, `ecs:DescribeTasks`, and `iam:PassRole` for both bootstrap task roles. The `web_api` task receives only non-secret `DATABASE_HOST`, `DATABASE_PORT`, `DATABASE_NAME`, and `DATABASE_USERNAME` settings; its role can connect only as that PostgreSQL login and the application generates fresh IAM tokens for new connections with TLS certificate verification enabled. Event writes and reads remain on the shared DynamoDB table.

The database settings use `DATABASE_NAME` and `DATABASE_IAM_USERNAME` (defaults: `application` and `web_api`).

## Events API

The web API accepts messages at `POST /events` as a JSON array, for example `[ {"message": "hello"} ]`. Each message is stored in the shared DynamoDB table as a `web_api` item with a UUIDv7 `id` and the supplied `message`.

`GET /events?after=<epoch-milliseconds>` returns up to 10 table items, including `web_api` and SQS consumer events, whose UUIDv7 timestamp is strictly later than the supplied millisecond timestamp. Results are returned in chronological order as `{ "items": [...], "nextCursor": "..." }`; `nextCursor` is `null` when the results are complete. To continue, pass that opaque cursor as `cursor` while keeping the same `after` value, for example `GET /events?after=1700000000000&cursor=<nextCursor>`. Each DynamoDB query is limited to 10 items.

## Documents API

Documents use PostgreSQL through Drizzle and RDS IAM authentication. `POST /documents` accepts `{ "markdown": "..." }`; raw HTML and links with unsafe URL schemes are removed before the Markdown source is stored. The API supports `GET /documents`, `GET /documents/:id`, `PUT /documents/:id` with a replacement Markdown body, and `DELETE /documents/:id` (returns `204` on success). IDs are UUIDs; missing documents return `404`.

The schema is in `modules/web_api/src/database/schema.ts`; create a migration with `npm run db:generate` from `modules/web_api`. The one-off database bootstrap runs `npm run db:bootstrap` followed by `npm run db:migrate` against the API image, before ECS can start API tasks.

Interactive API documentation is available at `/api`, with the OpenAPI JSON document at `/api-json`.

## Prerequisites

- Terraform `~> 1.15.8` and AWS CLI for infrastructure and live checks.
- AWS credentials with access to the configured Terraform state backend and permission to call `sts:GetCallerIdentity`. The live runner does not apply or destroy infrastructure.
- Node.js 20 and npm for local API development and live checks.
- Docker with Buildx, ECR push permissions, and SSM parameter write access to publish both images and record their tags.

The repository-wide unit-test runner requires Python 3 and installs `uv` and `just` automatically when they are not already available. The API test suites also require Node.js and npm.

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

```bash
plan_file="production-$(date +%Y%m%d%H%M%S).tfplan"; bash ./scripts/plan-terraform.sh "$plan_file"; bash ./scripts/apply-terraform.sh "$plan_file" "$?"
```

The apply script asks you to type `yes` before applying unless `--approved` is supplied. It applies only when passed plan status `2`; inspect the saved plan before approving. Plan files and state can contain sensitive values, so store them privately.

To initialize without planning, run `bash ./scripts/init-terraform.sh`. To destroy only the application root using the configured application backend, run `bash ./scripts/destroy-terraform.sh`; Terraform's confirmation remains enabled. This does not destroy resources owned by the separate bootstrap state.

## Live check

Run the deployed API check with Node.js 20, npm, Terraform, and AWS CLI credentials configured:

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

`.github/workflows/live-api-tests.yml` supports manual dispatch with a selected GitHub Environment and reusable invocation. `.github/workflows/main.yml` calls it after the production deployment succeeds. Configure each GitHub Environment with these values:

- Variables: `AWS_REGION`, `AWS_LIVE_TEST_ROLE_ARN`; optionally `DEPLOYMENT` when the Terraform deployment name differs from the GitHub Environment name, `TF_BACKEND_REGION` when the state bucket is in a different region, and `LIVE_TEST_ATTEMPTS`/`LIVE_TEST_DELAY_SECONDS` to override retry defaults.
- Secrets: `TF_BACKEND_BUCKET` and `TF_BACKEND_KEY` for that deployment's application Terraform state.

The role in `AWS_LIVE_TEST_ROLE_ARN` must trust this repository's GitHub OIDC identity and allow the runner to read the configured state bucket and object (`s3:ListBucket`, `s3:GetBucketLocation`, and `s3:GetObject`). The workflow grants only repository read and OIDC-token permissions; the AWS role should not allow state writes, infrastructure changes, or apply/destroy operations. The runner verifies identity with `sts:GetCallerIdentity` and uses the selected environment's configured region. Hosted runner reachability may still be blocked by CloudFront geographic restrictions.

## Local API development

From the API directory, install dependencies, start the development server, or run its tests:

```bash
cd modules/web_api
npm ci
npm run start:dev
npm test
npm run test:e2e
```

The pull-request workflow currently installs dependencies and builds this API with Node.js 20; it does not run Terraform.

## Local SQS consumer development

From the SQS consumer directory, install its dependencies or run the unit tests with `just`:

```bash
cd modules/sqs_consumer
just install
just test
```
