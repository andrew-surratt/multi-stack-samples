import json

def handler(event, context):
    # Log the incoming SQS messages
    for record in event.get("Records", []):
        print(f"Message ID: {record['messageId']}")
        print(f"Body: {record['body']}")
    return {"statusCode": 200, "body": json.dumps("Processed successfully")}
