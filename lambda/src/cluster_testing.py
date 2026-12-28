import json
import logging
import os
import time
import uuid

from aws_msk_iam_sasl_signer import MSKAuthTokenProvider
from kafka.sasl.oauth import AbstractTokenProvider
from kafka import KafkaConsumer, KafkaProducer
from kafka.admin import KafkaAdminClient, NewTopic
from kafka.errors import TopicAlreadyExistsError

logger = logging.getLogger()
logger.setLevel(logging.INFO)

REGION = os.environ["MSK_REGION"]
BOOTSTRAP_SERVERS = os.environ["BOOTSTRAP_SERVERS"].split(",")
TEST_TOPIC = os.environ.get("TEST_TOPIC", "lambda-connectivity-test")
REPLICATION_FACTOR = int(os.environ.get("REPLICATION_FACTOR", "2"))
TIMEOUT_SECONDS = int(os.environ.get("TEST_TIMEOUT_SECONDS", "30"))


class MSKTokenProvider(AbstractTokenProvider):
    def token(self):
        token, _ = MSKAuthTokenProvider.generate_auth_token(REGION)
        return token


def kafka_config():
    return {
        "bootstrap_servers": BOOTSTRAP_SERVERS,
        "security_protocol": "SASL_SSL",
        "sasl_mechanism": "OAUTHBEARER",
        "sasl_oauth_token_provider": MSKTokenProvider(),
        "request_timeout_ms": 10000,
        "api_version_auto_timeout_ms": 10000,
    }


def lambda_handler(event, context):
    run_id = uuid.uuid4().hex
    payload = json.dumps({"run_id": run_id, "message": "MSK connectivity test"})
    admin = producer = consumer = None

    try:
        admin = KafkaAdminClient(**kafka_config(), client_id="msk-smoke-admin")
        topic_future = admin.create_topics([
            NewTopic(
                name=TEST_TOPIC,
                num_partitions=1,
                replication_factor=REPLICATION_FACTOR,
            )
        ])[TEST_TOPIC]

        try:
            topic_future.result(timeout=TIMEOUT_SECONDS)
            logger.info("Created topic %s", TEST_TOPIC)
        except TopicAlreadyExistsError:
            logger.info("Test topic %s already exists", TEST_TOPIC)

        consumer = KafkaConsumer(
            **kafka_config(),
            group_id=f"msk-smoke-{run_id}",
            auto_offset_reset="latest",
            enable_auto_commit=False,
        )
        consumer.subscribe([TEST_TOPIC])

        # Let the consumer join its group and establish its starting offset
        # before producing, so it only needs to find this run's message.
        deadline = time.monotonic() + TIMEOUT_SECONDS
        while not consumer.assignment():
            consumer.poll(timeout_ms=500)
            if time.monotonic() >= deadline:
                raise TimeoutError("Timed out waiting for consumer partition assignment")
        consumer.poll(timeout_ms=500)

        producer = KafkaProducer(
            **kafka_config(),
            client_id="msk-smoke-producer",
            acks="all",
        )
        producer.send(TEST_TOPIC, value=payload.encode("utf-8")).get(
            timeout=TIMEOUT_SECONDS
        )

        deadline = time.monotonic() + TIMEOUT_SECONDS
        while time.monotonic() < deadline:
            records = consumer.poll(timeout_ms=1000)
            for batch in records.values():
                for record in batch:
                    if record.value.decode("utf-8") == payload:
                        logger.info("Produced and consumed test message %s", run_id)
                        return {
                            "ok": True,
                            "topic": TEST_TOPIC,
                            "run_id": run_id,
                            "message": "MSK IAM connection, topic creation, produce, and consume succeeded",
                        }

        raise TimeoutError("Timed out waiting to consume this run's test message")

    except Exception:
        logger.exception("MSK connectivity test failed")
        raise
    finally:
        if consumer is not None:
            consumer.close()
        if producer is not None:
            producer.close()
        if admin is not None:
            admin.close()
