FROM ghcr.io/astral-sh/uv:0.11.29 AS uv

# Use AWS Lambda Python base image
FROM public.ecr.aws/lambda/python:3.11

COPY --from=uv /uv /uvx /bin/

WORKDIR ${LAMBDA_TASK_ROOT}
COPY pyproject.toml uv.lock ./
RUN uv export --frozen --no-dev --no-emit-project --format requirements.txt \
      --output-file /tmp/requirements.txt && \
    uv pip install --target "${LAMBDA_TASK_ROOT}" -r /tmp/requirements.txt

COPY index.py ${LAMBDA_TASK_ROOT}

# Command to run the Lambda handler
CMD ["index.handler"]
