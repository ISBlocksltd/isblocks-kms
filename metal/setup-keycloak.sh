#!/usr/bin/env bash
set -euo pipefail

BASE_URL="http://localhost:8080"
ADMIN_USER="admin"
ADMIN_PASSWORD="admin"

REALM_NAME="isblockskms"
CLIENT_ID="kms"
USERNAME="kms"
USER_PASSWORD="kms"

extract_json_value() {
  local json="$1"
  local key="$2"
  echo "$json" | sed -n "s/.*\"$key\":\"\([^\"]*\)\".*/\1/p" | head -n 1
}

get_admin_token() {
  curl -sS -X POST "${BASE_URL}/realms/master/protocol/openid-connect/token" \
    -H "Content-Type: application/x-www-form-urlencoded" \
    -d "client_id=admin-cli" \
    -d "username=${ADMIN_USER}" \
    -d "password=${ADMIN_PASSWORD}" \
    -d "grant_type=password"
}

realm_exists() {
  local token="$1"
  local status
  status=$(curl -s -o /dev/null -w "%{http_code}" \
    -H "Authorization: Bearer ${token}" \
    "${BASE_URL}/admin/realms/${REALM_NAME}")
  [[ "$status" == "200" ]]
}

ensure_realm() {
  local token="$1"

  if realm_exists "$token"; then
    echo "Realm '${REALM_NAME}' already exists. Ensuring enabled..."
    curl -sS -X PUT "${BASE_URL}/admin/realms/${REALM_NAME}" \
      -H "Authorization: Bearer ${token}" \
      -H "Content-Type: application/json" \
      -d "{\"realm\":\"${REALM_NAME}\",\"enabled\":true}" >/dev/null
  else
    echo "Creating realm '${REALM_NAME}'..."
    curl -sS -X POST "${BASE_URL}/admin/realms" \
      -H "Authorization: Bearer ${token}" \
      -H "Content-Type: application/json" \
      -d "{\"realm\":\"${REALM_NAME}\",\"enabled\":true}" >/dev/null
  fi
}

get_client_internal_id() {
  local token="$1"
  local response
  response=$(curl -sS -X GET \
    "${BASE_URL}/admin/realms/${REALM_NAME}/clients?clientId=${CLIENT_ID}" \
    -H "Authorization: Bearer ${token}")

  extract_json_value "$response" "id"
}

ensure_client() {
  local token="$1"
  local internal_id
  internal_id="$(get_client_internal_id "$token")"

  local payload="{\"clientId\":\"${CLIENT_ID}\",\"enabled\":true,\"publicClient\":true,\"directAccessGrantsEnabled\":true,\"standardFlowEnabled\":true,\"redirectUris\":[\"*\"],\"webOrigins\":[\"*\"],\"protocol\":\"openid-connect\"}"

  if [[ -n "$internal_id" ]]; then
    echo "Client '${CLIENT_ID}' already exists. Updating settings..."
    curl -sS -X PUT \
      "${BASE_URL}/admin/realms/${REALM_NAME}/clients/${internal_id}" \
      -H "Authorization: Bearer ${token}" \
      -H "Content-Type: application/json" \
      -d "$payload" >/dev/null
  else
    echo "Creating client '${CLIENT_ID}'..."
    curl -sS -X POST \
      "${BASE_URL}/admin/realms/${REALM_NAME}/clients" \
      -H "Authorization: Bearer ${token}" \
      -H "Content-Type: application/json" \
      -d "$payload" >/dev/null
  fi
}

get_user_id() {
  local token="$1"
  local response
  response=$(curl -sS -X GET \
    "${BASE_URL}/admin/realms/${REALM_NAME}/users?username=${USERNAME}" \
    -H "Authorization: Bearer ${token}")

  extract_json_value "$response" "id"
}

ensure_user() {
  local token="$1"
  local user_id
  user_id="$(get_user_id "$token")"

  if [[ -n "$user_id" ]]; then
    echo "User '${USERNAME}' already exists. Ensuring enabled..."
    curl -sS -X PUT \
      "${BASE_URL}/admin/realms/${REALM_NAME}/users/${user_id}" \
      -H "Authorization: Bearer ${token}" \
      -H "Content-Type: application/json" \
      -d "{\"id\":\"${user_id}\",\"username\":\"${USERNAME}\",\"enabled\":true}" >/dev/null
  else
    echo "Creating user '${USERNAME}'..."
    curl -sS -X POST \
      "${BASE_URL}/admin/realms/${REALM_NAME}/users" \
      -H "Authorization: Bearer ${token}" \
      -H "Content-Type: application/json" \
      -d "{\"username\":\"${USERNAME}\",\"enabled\":true}" >/dev/null

    user_id="$(get_user_id "$token")"
  fi

  printf '%s' "$user_id"
}

set_user_password() {
  local token="$1"
  local user_id="$2"

  echo "Setting password for user '${USERNAME}'..."
  curl -sS -X PUT \
    "${BASE_URL}/admin/realms/${REALM_NAME}/users/${user_id}/reset-password" \
    -H "Authorization: Bearer ${token}" \
    -H "Content-Type: application/json" \
    -d "{\"type\":\"password\",\"temporary\":false,\"value\":\"${USER_PASSWORD}\"}" >/dev/null
}

echo "Getting admin token..."
TOKEN_RESPONSE="$(get_admin_token)"
TOKEN="$(extract_json_value "$TOKEN_RESPONSE" "access_token")"

if [[ -z "$TOKEN" || "$TOKEN" == "null" ]]; then
  echo "Failed to get admin token"
  echo "$TOKEN_RESPONSE"
  exit 1
fi

ensure_realm "$TOKEN"
ensure_client "$TOKEN"
USER_ID="$(ensure_user "$TOKEN")"
set_user_password "$TOKEN" "$USER_ID"

echo
echo "Completed successfully:"
echo "  Realm:  ${REALM_NAME}"
echo "  Client: ${CLIENT_ID}"
echo "  User:   ${USERNAME}"