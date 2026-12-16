import os
import sys
import types
import unittest
import uuid
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "modules" / "sqs_consumer"))

import index


class FakeTable:
    def __init__(self):
        self.items = []

    def put_item(self, *, Item):
        self.items.append(Item)


class SqsConsumerTests(unittest.TestCase):
    def test_generate_uuid7(self):
        generated = uuid.UUID(index.generate_uuid7())

        self.assertEqual(generated.version, 7)
        self.assertEqual(generated.variant, uuid.RFC_4122)

    def test_handler_writes_one_sqs_consumer_item(self):
        table = FakeTable()
        table_names = []

        def table_factory(name):
            self.assertEqual(name, "events")
            return table

        def resource(service_name):
            table_names.append(service_name)
            return types.SimpleNamespace(Table=table_factory)

        with patch.dict(os.environ, {"EVENTS_TABLE_NAME": "events"}), patch.dict(
            sys.modules,
            {"boto3": types.SimpleNamespace(resource=resource)},
        ):
            response = index.handler({"Records": []}, None)

        self.assertEqual(table_names, ["dynamodb"])
        self.assertEqual(response["statusCode"], 200)
        self.assertEqual(len(table.items), 1)
        self.assertEqual(table.items[0]["type"], "sqs_consumer")
        self.assertEqual(uuid.UUID(table.items[0]["id"]).version, 7)


if __name__ == "__main__":
    unittest.main()