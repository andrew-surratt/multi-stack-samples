import json
import os

from uuid6 import uuid7


def generate_uuid7():
    return str(uuid7())


def handler(event, context):
    import boto3

    table = boto3.resource("dynamodb").Table(os.environ["EVENTS_TABLE_NAME"])
    table.put_item(Item={"type": "sqs_consumer", "id": generate_uuid7()})

    # Log the incoming SQS messages
    for record in event.get("Records", []):
        print(f"Message ID: {record['messageId']}")
        print(f"Body: {record['body']}")
    return {"statusCode": 200, "body": json.dumps("Processed successfully")}
