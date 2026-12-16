#!/usr/bin/env bash
# 무료 로컬 환경은 재시작마다 비어 있으므로 검증용 Queue와 DLQ를 다시 준비합니다.
set -euo pipefail
# 고정한 공식 이미지의 SDK 가상환경을 사용합니다. 시스템 Python에는 boto3가 없습니다.
/opt/code/localstack/.venv/bin/python - <<'PY'
import json
from pathlib import Path

import boto3
from botocore.config import Config

# 컨테이너 내부 LocalStack에만 연결합니다. 계정 토큰과 AWS 테스트 인증은 별개입니다.
client = boto3.client(
    "sqs", endpoint_url="http://127.0.0.1:4566", region_name="ap-northeast-2",
    aws_access_key_id="test", aws_secret_access_key="test",
    config=Config(proxies={}),
)
for kind in ("standard", "fifo"):
    suffix = ".fifo" if kind == "fifo" else ""
    attributes = {"FifoQueue": "true"} if suffix else {}
    dead_url = client.create_queue(
        QueueName=f"tf10-check-{kind}-dlq{suffix}", Attributes=attributes,
    )["QueueUrl"]
    dead_arn = client.get_queue_attributes(
        QueueUrl=dead_url, AttributeNames=["QueueArn"],
    )["Attributes"]["QueueArn"]
    # 2초·3회는 기존 송수신 검증용 값입니다. 실제 업무 큐 정책은 후속 작업에서 정합니다.
    client.create_queue(
        QueueName=f"tf10-check-{kind}{suffix}",
        Attributes={
            **attributes, "VisibilityTimeout": "2",
            "RedrivePolicy": json.dumps({"deadLetterTargetArn": dead_arn, "maxReceiveCount": "3"}),
        },
    )

# 모든 큐 준비에 성공한 경우에만 readiness를 허용합니다. 메시지는 발행하지 않습니다.
Path("/tmp/tradeflow-sqs-ready").touch()
print("TradeFlow verification queues ready")
PY
