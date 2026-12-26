# Repository Guide

## Overview

This repository contains AWS infrastructure and two application workloads, organized as Terraform modules and image build contexts. The root `README.md` is the primary reference for architecture, configuration, deployment, and live checks; read the relevant module README before changing a workload.

## Layout

- Root Terraform files (`main.tf`, `provider.tf`, `variable.tf`, and `outputs.tf`) compose the application infrastructure.
- `modules/` contains reusable infrastructure modules, state/bootstrap modules, and workload build contexts.
- `modules/web_api/` is the NestJS/TypeScript API. Its feature code is under `src/documents/` and `src/events/`; PostgreSQL access and schema live under `src/database/`. See its README for configuration, endpoint, and test details.
- `modules/sqs_consumer/` is a Python 3.15 Lambda image, with dependencies managed by `uv` and local tasks in its `justfile`. See its README for local development and module use.
- `scripts/` contains Terraform lifecycle, image publishing, unit-test, and live-test runners. `tests/` contains shell-level regression tests for selected scripts and infrastructure behaviors.
- `example.env` documents deployment variables. Copy it to a private environment file for local use; do not commit secrets or generated Terraform state/plan files.

## Local Development and Checks

- From the repository root, `bash ./scripts/test-unit.sh` runs the API unit tests, API live-client unit tests, and SQS consumer unit tests. It requires Python 3, Node.js/npm, and the SQS module's `uv`/`just` tools (the runner may install missing Python tools).
- For API changes, use the commands in `modules/web_api/README.md`; the main local checks are `npm test`, `npm run test:e2e`, and `npm run build` from that directory.
- For SQS consumer changes, run `just test` from `modules/sqs_consumer/`.
- For Terraform changes, format the touched configuration and validate it with the configured Terraform version. Consult the root README for required backend/environment setup before using Terraform commands.

## Safety and Change Practices

- Keep changes focused on the relevant workload or Terraform module; preserve existing file naming and patterns.
- Inspect the worktree before editing and do not overwrite or discard unrelated user changes.
- Treat `.prod.env` and any file sourced by deployment scripts as trusted shell code only. Keep credentials, Terraform state, and saved plans private; plans may contain sensitive values.
- Terraform bootstrap/apply/destroy and image-publishing scripts can create, update, or delete AWS resources. Do not run them unless the task explicitly asks for those operations and the deployment context is understood. Review a saved plan before approval.
- Live API tests require a deployed API and AWS-backed services. They create an event that remains in DynamoDB; document cleanup is attempted by the test. Do not run them against production unless that side effect is explicitly acceptable.
- Prefer focused tests for the changed component. Documentation-only changes do not require application builds or test suites.
