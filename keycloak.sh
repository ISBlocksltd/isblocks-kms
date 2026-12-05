#!/bin/bash

# Configuration - Change these to match your environment
KC_URL="https://kms1.isblocks/auth"  # Use "https://kms1.isblocks" for Keycloak 18+
ADMIN_USER="admin"
ADMIN_PASS="admin"
REALM="isblockskms"
CLIENT_ID="react-dash"
USER_NAME="kms"
USER_PASS="foo12"

# 1. Get Admin Access Token from Master Realm
echo "Authenticating as admin..."
ACCESS_TOKEN=$(curl -s -X POST "$KC_URL/realms/master/protocol/openid-connect/token" \
  -H "Content-Type: application/x-www-form-urlencoded" \
  -d "username=$ADMIN_USER" \
  -d "password=$ADMIN_PASS" \
  -d "grant_type=password" \
  -d "client_id=admin-cli" | jq -r '.access_token')

if [ "$ACCESS_TOKEN" == "null" ]; then
    echo "Failed to get access token. Check credentials and URL."
    exit 1
fi

# 2. Create the Realm
echo "Creating realm: $REALM..."
curl -s -X POST "$KC_URL/admin/realms" \
  -H "Authorization: Bearer $ACCESS_TOKEN" \
  -H "Content-Type: application/json" \
  -d "{
    \"realm\": \"$REALM\",
    \"enabled\": true
  }"

# 3. Create the Client
echo "Creating client: $CLIENT_ID..."
curl -s -X POST "$KC_URL/admin/realms/$REALM/clients" \
  -H "Authorization: Bearer $ACCESS_TOKEN" \
  -H "Content-Type: application/json" \
  -d "{
    \"clientId\": \"$CLIENT_ID\",
    \"enabled\": true,
    \"protocol\": \"openid-connect\",
    \"publicClient\": true,
    \"standardFlowEnabled\": true,
    \"directAccessGrantsEnabled\": true,
    \"redirectUris\": [\"https://kms1.isblocks/*\", \"http://localhost:5173/*\"],
    \"webOrigins\": [\"https://kms1.isblocks\", \"http://localhost:5173\"]
  }"

# 4. Create the User with Password
echo "Creating user: $USER_NAME..."
curl -s -X POST "$KC_URL/admin/realms/$REALM/users" \
  -H "Authorization: Bearer $ACCESS_TOKEN" \
  -H "Content-Type: application/json" \
  -d "{
    \"username\": \"$USER_NAME\",
    \"enabled\": true,
    \"credentials\": [{
        \"type\": \"password\",
        \"value\": \"$USER_PASS\",
        \"temporary\": false
    }]
  }"

echo "Setup complete."
