import json
import logging
import os
import boto3

from uuid6 import uuid7

logger = logging.getLogger()
logger.setLevel(os.getenv("LOG_LEVEL", "INFO").upper())

EVENTS_TABLE_NAME = os.environ["EVENTS_TABLE_NAME"]
if not EVENTS_TABLE_NAME:
    raise RuntimeError("Missing required environment variable: EVENTS_TABLE_NAME")

table = boto3.resource("dynamodb").Table(EVENTS_TABLE_NAME)


def generate_uuid7():
    return str(uuid7())


def handler(event, context):
    # Log the incoming SQS messages
    for record in event.get("Records", []):
        logger.info({"MessageID": record["messageId"], "Body": record["body"]})

    table.put_item(Item={"type": "sqs_consumer", "id": generate_uuid7()})

    return {"statusCode": 200, "body": json.dumps("Processed successfully")}
