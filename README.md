# Multi Stack Samples
Samples of multiple application stacks, with varying design patterns organized into modules. Mostly created as a personal curiosity to compare designs, using a streamlined setup and teardown method.

## Repository layout

- The Terraform root configures the AWS network and the web API in `main.tf` and `modules/`.
- `modules/bootstrap/` contains separate resources for a resource group, a state bucket, and the API and SQS-handler ECR repositories.
- `modules/web_api/` is a NestJS application and its Docker build context.
- `scripts/` contains Terraform lifecycle, image publishing, and live-test scripts.

## Prerequisites

- Terraform `~> 1.15.8` and AWS CLI for infrastructure and live checks.
- AWS credentials with access to the configured backend and permissions required by the operations you run. The application AWS provider uses the normal AWS credential chain.
- Node.js 20 and npm for local API development and tests.
- Docker with Buildx and ECR push permissions to publish the API image.
- `curl` for the live API check.

## Configure

The scripts and Terraform read configuration from exported environment variables. Copy `example.env` to a private `.env`, replace the example values, and source the trusted shell-compatible file in the shell where you will run Terraform:

```bash
cp example.env prod.env
# Edit .env with your values.
set -a
source prod.env
set +a
```

Sourcing a `.env` file executes it as shell code; only source files you trust. Keep `.env` and Terraform state out of version control.

## Application infrastructure

The application scripts are in `scripts/`. The plan script initializes the configured backend, validates the configuration, writes a saved plan, and prints it. Use a new plan filename: `plan-terraform.sh` removes an existing file at its target path before planning. Terraform's detailed exit code is `0` for no changes, `2` for changes, and another value for an error.

```bash
plan_file="production-$(date +%Y%m%d%H%M%S).tfplan"
if bash ./scripts/plan-terraform.sh "$plan_file"; then
  plan_status=0
else
  plan_status=$?
fi

if [[ $plan_status == 2 ]]; then
  bash ./scripts/apply-terraform.sh "$plan_file" 2
elif [[ $plan_status != 0 ]]; then
  exit "$plan_status"
fi
```

The apply script asks you to type `yes` before applying unless `--approved` is supplied. It applies only when passed plan status `2`; inspect the saved plan before approving. Plan files and state can contain sensitive values, so store them privately.

To initialize without planning, run `bash ./scripts/init-terraform.sh`. To destroy only the application root using the configured application backend, run `bash ./scripts/destroy-terraform.sh`; Terraform's confirmation remains enabled. This does not destroy resources owned by the separate bootstrap state.

## Bootstrap and ECR repositories

The application root looks up existing ECR repositories named `api-${TF_VAR_ecr_repository_name}` and `sqs-handler-${TF_VAR_ecr_repository_name}`. The bootstrap root in `modules/bootstrap/` manages those repositories, their lifecycle policies, a resource group, and the bucket named by `TF_VAR_tf_bucket`. The bootstrap AWS provider explicitly selects the AWS CLI profile `deployment`; configure that profile before using it (for example, `aws configure --profile deployment`).

## Publish the API image

The local publishing script requires the API ECR repository to exist, AWS CLI credentials authorized to push, and Docker Buildx. It builds and pushes only the API image from `modules/web_api/`; there is currently no `modules/sqs_consumer/` build context, and the SQS build lines in the script are commented out. ECR repositories are configured with immutable tags, so choose a new valid tag for every push.

```bash
export AWS_REGION=us-east-1
export ECR_REPO_NAME="$TF_VAR_ecr_repository_name"
export TAG="local-your-unique-build-id"
./scripts/publish-images.sh
```

The application Terraform configuration currently uses the API image tag `latest`, while this script publishes the caller-supplied `TAG`. Publishing an image does not deploy it; the Terraform image reference must be deliberately updated to the published tag or digest before a deployment can consume it. Do not assume the image-publishing workflow performs that update.

## Live check

Run the read-only deployed API check with:

```bash
bash ./scripts/test-live.sh
```

The runner initializes the application backend, reads `aws_account_id`, `aws_region`, and `api_url` from application state, and verifies that the active AWS identity and `TF_VAR_region` match the deployment. Apply the current application configuration once before the first run so those outputs exist. It then retries HTTPS `GET /` and expects HTTP `200` with body `Hello World!`. The check requires Terraform, AWS CLI permission for `sts:GetCallerIdentity`, and `curl`; it does not apply or destroy infrastructure or inspect bootstrap state. When `TF_VAR_private=true`, run it from a location allowed by the CloudFront geographic restriction. Retry behavior can be adjusted with `LIVE_TEST_ATTEMPTS` and `LIVE_TEST_DELAY_SECONDS`.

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
