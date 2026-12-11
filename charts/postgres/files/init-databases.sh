#!/usr/bin/env bash
# PostgreSQL 컨테이너의 빈 데이터 디렉터리를 처음 초기화할 때 실행합니다.
set -euo pipefail

# 관리자 접속 정보와 서비스 DB별 비밀번호를 실행 환경에서 받습니다.
: "${POSTGRES_USER:?POSTGRES_USER 환경변수가 필요합니다.}"
: "${POSTGRES_DB:?POSTGRES_DB 환경변수가 필요합니다.}"

# Identity·Notification은 공유하고 Strategy·Trading·Asset은 paper/live로 나눕니다.
databases=(
  "tradeflow_identity:TRADEFLOW_IDENTITY_DB_PASSWORD"
  "tradeflow_strategy_paper:TRADEFLOW_STRATEGY_PAPER_DB_PASSWORD"
  "tradeflow_strategy_live:TRADEFLOW_STRATEGY_LIVE_DB_PASSWORD"
  "tradeflow_trading_paper:TRADEFLOW_TRADING_PAPER_DB_PASSWORD"
  "tradeflow_trading_live:TRADEFLOW_TRADING_LIVE_DB_PASSWORD"
  "tradeflow_asset_paper:TRADEFLOW_ASSET_PAPER_DB_PASSWORD"
  "tradeflow_asset_live:TRADEFLOW_ASSET_LIVE_DB_PASSWORD"
  "tradeflow_notification:TRADEFLOW_NOTIFICATION_DB_PASSWORD"
)

# 일부 DB만 생성된 뒤 누락 설정을 발견하지 않도록 모든 비밀번호를 먼저 검사합니다.
for entry in "${databases[@]}"; do
  password_variable="${entry#*:}"
  : "${!password_variable:?필수 서비스 DB 비밀번호가 누락됐습니다.}"
done

# DB명과 계정명을 맞추고 다른 서비스 DB의 기본 접근 권한은 회수합니다.
for entry in "${databases[@]}"; do
  database="${entry%%:*}"
  password_variable="${entry#*:}"
  psql \
  --username="$POSTGRES_USER" \
  --dbname="$POSTGRES_DB" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --set=database="$database" \
  --set=password="${!password_variable}" \
  <<'SQL'
-- psql의 식별자·문자열 인용으로 이름과 비밀번호를 안전하게 전달합니다.
CREATE ROLE :"database" LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION
  PASSWORD :'password';
CREATE DATABASE :"database" OWNER :"database";
REVOKE ALL ON DATABASE :"database" FROM PUBLIC;
SQL
done
