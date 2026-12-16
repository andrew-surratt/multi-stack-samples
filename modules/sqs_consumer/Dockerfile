# Use AWS Lambda Python base image
FROM public.ecr.aws/lambda/python:3.11

# Copy function code
COPY index.py ${LAMBDA_TASK_ROOT}

# Command to run the Lambda handler
CMD ["index.handler"]
