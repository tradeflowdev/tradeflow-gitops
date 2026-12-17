# TradeFlow GitOps

서비스별 Helm values와 공통 Chart를 관리합니다. 앱 Python 코드는 각 서비스 저장소에, 공통 라이브러리는 Common에 둡니다. 새 로컬 환경의 DB·JWT·암호화 키·LocalStack 준비는 Infra README를 따릅니다.

## 실전 Trading·Asset 마이그레이션 (TF-17)

values/local/trading-live.yaml과 asset-live.yaml은 각 서비스의 독립 release에 pre-install/pre-upgrade Migration Job을 활성화합니다. 앱과 같은 이미지·모드·환경변수 Secret을 사용해 alembic upgrade head를 실행합니다. Job이 실패하면 앱 배포를 진행하지 않으며 backoffLimit 0으로 실패를 표시합니다.

기존 local 태그 이미지와 혼동하지 않도록 검증한 서비스 main 커밋을 포함한 태그를 사용합니다. 앱 변경 시 서비스 저장소에서 새 이미지를 빌드·kind에 로드하고 해당 values의 태그를 함께 변경합니다.

    # GitOps 저장소에서 형제 서비스 저장소를 빌드합니다.
    docker build -t tradeflow-trading:tf17-378da8f ../tradeflow-trading
    docker build -t tradeflow-asset:tf17-0565702 ../tradeflow-asset
    kind load docker-image tradeflow-trading:tf17-378da8f tradeflow-asset:tf17-0565702 --name tradeflow-local

    # GitOps 저장소에서 서비스별로 배포합니다.
    helm upgrade --install trading-live charts/app --kube-context kind-tradeflow-local --namespace tradeflow --create-namespace -f values/local/trading-live.yaml --wait
    helm upgrade --install asset-live charts/app --kube-context kind-tradeflow-local --namespace tradeflow --create-namespace -f values/local/asset-live.yaml --wait

Trading은 0001, Asset은 기존 자산 테이블과 메시징 구조를 포함한 0002가 head입니다. 같은 설정으로 재배포하면 이미 적용한 migration을 반복 생성하지 않습니다. 모의 release와 운영 values는 이번 작업에서 배포/변경하지 않았습니다.

Job 로그·완료 상태와 각 앱의 alembic current/check를 확인합니다. 후속 배포에서 기존 Job은 before-hook-creation 정책으로 교체됩니다. Helm 롤백은 이미 적용된 DB 마이그레이션을 되돌리지 않습니다. 실제 메시지가 기록된 뒤의 downgrade는 기록 삭제를 동반하므로 앱 버전 롤백과 별도로 판단합니다.

현재 잔고 HTTP 경로는 자체 DB를 사용하지 않습니다. 이번 작업은 메시징 테이블 적용이며 실제 Outbox 발행·Inbox 소비 Worker를 시작하지 않습니다. DB readiness나 업무 큐/DLQ·재시도 수치·보존/정리 정책은 이번 변경에 추가하지 않았습니다.

## Strategy API·시장 수집 Worker (TF-20)

두 release는 같은 tradeflow-strategy:tf20 이미지를 사용합니다. strategy-live는 Uvicorn 조회 API와 pre-upgrade Migration Job을, strategy-market-live는 별도 수집 프로세스만 실행합니다. 공통 Chart의 선택적 command/args와 service.enabled=false를 사용하며 기존 서비스는 기본값으로 동작합니다.

    docker build -t tradeflow-strategy:tf20 ../tradeflow-strategy
    kind load docker-image tradeflow-strategy:tf20 --name tradeflow-local
    helm upgrade --install strategy-live charts/app --kube-context kind-tradeflow-local --namespace tradeflow --create-namespace -f values/local/strategy-live.yaml --wait
    helm upgrade --install strategy-market-live charts/app --kube-context kind-tradeflow-local --namespace tradeflow --create-namespace -f values/local/strategy-market-live.yaml --wait

먼저 Infra의 Secret 준비를 실행합니다. API의 Alembic0001이 성공한 뒤 Worker를 배포합니다. Worker의 1/1 Ready는 REST/WS 데이터 최신 확인 자체를 뜻하지 않으므로 API의 확인 경계/오류와 실제 수집 행을 봅니다. Worker Service/호스트 포트를 추가하지 않으며 두 release 모두 자원 요청/상한은 미지정입니다.

로컬 BTC·ETH2종목과 초기200구간·시장갱신300초·REST평가3초·종료후최초확인3초·WS재연결5초는 values의 환경변수로 주입합니다. 종목/주기는 Python에 로컬 전용 값으로 고정하지 않습니다. 운영 values/전체 시장 규모 검증·사용자 전략별 수요 연결은 이번 배포에 포함하지 않습니다.
