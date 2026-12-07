# Illustrative: shows the shape of the call. Replace the placeholders for your project.
# When the tenant host has a region label, add "region" to the body (us, eu, au, jp, uk or ca).
curl -X POST "$GATEWAY_URL/@$PROJECT_SLUG/extensions/auth0-migration/v1/runs/start" \
  -H "Authorization: Bearer $OPERATOR_TOKEN" \
  -H "Content-Type: application/json" \
  -d "{ \"password_handling\": \"reset_on_first_sign_in\", \"tenant\": \"$AUTH0_TENANT\" }"
