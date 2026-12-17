# TradeFlow GitOps

공통 Helm Chart·서비스별 환경 values를 관리합니다. Python 앱은 소유 서비스, 공통 라이브러리는 Common에 둡니다. 전역 설계/현황은 [docs](https://github.com/tradeflowdev/tradeflow-docs), DB 비밀번호·JWT PEM·마스터 키·LocalStack 토큰 준비는 [Infra](https://github.com/tradeflowdev/tradeflow-infra/blob/main/README.md)를 따릅니다.

## 로컬 배포 전제

아래 명령은 **GitOps 저장소**에서 kind-tradeflow-local / tradeflow를 대상으로 실행합니다. 클러스터를 삭제하거나 PVC를 초기화하지 않습니다. 새 환경의 PostgreSQL 이미지·namespace·Secret·DB 시작 순서는 Infra README의 kind Secret 준비 절을 먼저 따릅니다. 앱 migration보다 DB/Secret이 먼저 준비돼야 합니다.

현재 values/local 기준 이미지입니다(2026-12-17). 이후 기능 변경 시 이미지 태그와 values를 함께 갱신합니다. 이 태그를 운영 버전 정책으로 간주하지 않습니다.

| 실행 단위 | 이미지 | migration |
| --- | --- | --- |
| postgres | tradeflow-postgres:16 | 최초 빈 볼륨 DB/계정 초기화 |
| identity | tradeflow-identity:local | Alembic0003 |
| trading-live | tradeflow-trading:tf18 | Alembic0001 |
| asset-live | tradeflow-asset:tf18 | Alembic0003 |
| strategy-live | tradeflow-strategy:tf20 | Alembic0001 |
| strategy-market-live | 위 Strategy와 동일 | API 배포에서 먼저 적용 |
| localstack | tradeflow-localstack:2026.11.3 | ready.d 검증 큐 생성 |

## 앱 이미지 빌드·kind 로드

    # 서비스별 저장소 하나만 build context로 사용합니다.
    docker build -t tradeflow-identity:local ../tradeflow-identity
    docker build -t tradeflow-trading:tf18 ../tradeflow-trading
    docker build -t tradeflow-asset:tf18 ../tradeflow-asset
    docker build -t tradeflow-strategy:tf20 ../tradeflow-strategy
    kind load docker-image tradeflow-identity:local tradeflow-trading:tf18 tradeflow-asset:tf18 tradeflow-strategy:tf20 --name tradeflow-local

Common은 Trading/Asset 이미지 빌드 중 승인 커밋/해시로 설치됩니다. Common 저장소를 복사하거나 서버를 따로 배포하지 않습니다. PostgreSQL/LocalStack wrapper 이미지 준비 스크립트는 Infra가 소유합니다.

## 서비스별 Helm 배포

    # DB·Secret 준비 후 API release를 독립 배포합니다.
    helm upgrade --install identity charts/app --kube-context kind-tradeflow-local --namespace tradeflow --create-namespace -f values/local/identity.yaml --wait --timeout 180s
    helm upgrade --install trading-live charts/app --kube-context kind-tradeflow-local --namespace tradeflow --create-namespace -f values/local/trading-live.yaml --wait --timeout 180s
    helm upgrade --install asset-live charts/app --kube-context kind-tradeflow-local --namespace tradeflow --create-namespace -f values/local/asset-live.yaml --wait --timeout 180s
    helm upgrade --install strategy-live charts/app --kube-context kind-tradeflow-local --namespace tradeflow --create-namespace -f values/local/strategy-live.yaml --wait --timeout 180s
    # Strategy API migration 성공 후 같은 이미지의 수집 Worker를 시작합니다.
    helm upgrade --install strategy-market-live charts/app --kube-context kind-tradeflow-local --namespace tradeflow --create-namespace -f values/local/strategy-market-live.yaml --wait --timeout 180s
    # Infra의 이미지/토큰 Secret 준비 후 독립 LocalStack을 설치합니다.
    helm upgrade --install localstack charts/localstack --kube-context kind-tradeflow-local --namespace tradeflow --create-namespace -f values/local/localstack.yaml --wait --timeout 180s

전부 재배포할 필요 없이 변경된 실행 단위만 빌드/로드/배포합니다. 같은 태그를 재사용하면 Deployment 설정이 같아 Pod가 교체되지 않을 수 있습니다. 의도한 변경에 해당하는 release의 rollout restart/status를 별도로 확인합니다. 앱 재시작과 DB/Secret 교체를 혼동하지 않습니다.

## Migration·확인·복구 경계

공통 app Chart의 선택적 pre-install/pre-upgrade Job은 앱과 같은 이미지·모드·Secret에서 alembic upgrade head를 실행합니다. 실패하면 앱 배포를 중단하고 backoffLimit 0으로 표시합니다. 다음 배포 때 이전 Job을 before-hook-creation 정책으로 교체하며 성공/실패 Job을 확인할 수 있습니다.

    kubectl --context kind-tradeflow-local -n tradeflow get pods,svc,jobs
    kubectl --context kind-tradeflow-local -n tradeflow logs job/asset-live-migration
    kubectl --context kind-tradeflow-local -n tradeflow exec deployment/asset-live -- alembic current
    kubectl --context kind-tradeflow-local -n tradeflow exec deployment/asset-live -- alembic check

위는 Asset 예이며 대상 release 이름으로 바꿔 확인합니다. 앱은 정상인데 기존 port-forward가 끊겼다면 Infra make clean/dev로 연결을 다시 유지합니다. Identity의 DB readiness와 다른 앱의 현재 생존 검사 구성을 동일하게 가정하지 않습니다.

Helm rollback은 이미 적용된 DB migration을 되돌리지 않습니다. 실제 메시지/자금 기록이 있는 DB downgrade는 삭제·호환성 영향을 별도로 판단합니다. 스키마/데이터/PVC를 지우는 자동 복구는 제공하지 않습니다. 이 Task는 문서 변경이며 위 배포를 다시 실행하지 않습니다.

## Strategy API·수집 Worker

strategy-live는 Uvicorn 조회 API와 Migration Job, strategy-market-live는 별도 수집 명령입니다. 같은 이미지·자체 DB를 사용하고 별도 release별 Secret을 참조합니다. Worker는 command/args·service.enabled=false를 사용해 HTTP Service/호스트 포트를 만들지 않습니다.

두 종목·초기200구간·시장갱신300초·REST평가3초·종료후최초확인3초·WS재연결5초와 REST요청간격은 values의 환경변수입니다. BTC/ETH는 로컬 검증용이며 운영 전체시장 제한이 아닙니다. Worker 1/1 Ready는 데이터 최신 확인 자체가 아니므로 API의 REST 확인 경계/coverage/오류를 봅니다. 정책/설정 상세는 [Strategy](https://github.com/tradeflowdev/tradeflow-strategy/blob/main/README.md)에 둡니다.

## 범위와 검증

공통 app Chart는 서비스별 독립 release로 재사용하고 values/local과 values/prod를 분리합니다. 현재는 kind 수동 Helm 검증이며 EKS·Argo CD Application/CD·운영 values 배포는 미완료입니다. 실제 업무 SQS Worker·실주문은 실행하지 않습니다.

main 대상 PR CI에서 Chart lint/render를 검사합니다. 비밀값은 values에 넣지 않고 기존 Secret 이름만 참조합니다. 미정인 자원 요청/상한과 운영 큐 수치는 이 문서 작업에서 확정하지 않습니다.
