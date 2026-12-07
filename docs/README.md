# Auth0 Migration

Reads users, connections, rules and actions from an Auth0 tenant, one page at a time, and prepares them for import into Gate.

## Contents

1. [Quick start](#1-quick-start)
2. [What it does and does not do](#2-what-it-does-and-does-not-do)
3. [Requirements](#3-requirements)
4. [Install and configure](#4-install-and-configure)
5. [Troubleshooting](#5-troubleshooting)
6. [What it stores and where it sends data](#6-what-it-stores-and-where-it-sends-data)
7. [Limits](#7-limits)
8. [Placeholders](#8-placeholders)
9. [Where to go next](#9-where-to-go-next)

## 1. Quick start

1. Install the extension and bind the `auth0-management` role ([Install and configure](#4-install-and-configure)).
2. `POST /runs/start` with `password_handling` set to `reset_on_first_sign_in` and the Auth0 `tenant` (and `region` when the tenant has one).
3. `POST /runs/step` with the `run_id` and the same `tenant`, again and again until the answer says `done`.
4. `POST /runs/platform-register`, then `POST /runs/platform-sync`, to hand the users to the platform.
5. `POST /runs/finish` with `outcome` set to `completed` or `failed`.

There is no SDK code example: the extension is used through these routes, listed below.

Starting a run:

```sh
curl -X POST "$GATEWAY_URL/@$PROJECT_SLUG/extensions/auth0-migration/v1/runs/start" \
  -H "Authorization: Bearer $OPERATOR_TOKEN" \
  -H "Content-Type: application/json" \
  -d "{ \"password_handling\": \"reset_on_first_sign_in\", \"tenant\": \"$AUTH0_TENANT\" }"
```

When the tenant host has a region label, add `region` to the body.

One curl example for each route you call: [`/runs/start`](snippets/illustrative/runs_start.sh), [`/runs/step`](snippets/illustrative/runs_step.sh), [`/runs/status`](snippets/illustrative/runs_status.sh), [`/runs/finish`](snippets/illustrative/runs_finish.sh), [`/runs/platform-register`](snippets/illustrative/runs_platform_register.sh), [`/runs/platform-sync`](snippets/illustrative/runs_platform_sync.sh), [`/runs/platform-status`](snippets/illustrative/runs_platform_status.sh). Their variables are listed under [Placeholders](#8-placeholders).

## 2. What it does and does not do

It:

- Extracts users and connections, translates them toward Gate identities and identity-provider connections, and records any user that cannot be translated as an inconsistency.
- Extracts Auth0 rules and actions and records a recommended target for each (workflow, policy gate, claim mapper or manual review). Rules and actions are not translated automatically. The recommendation is a port plan for you to carry out.
- Registers the run with the platform and sends it the id and email of each extracted user, so the platform can do the import.

It does not:

- Translate rules or actions automatically.
- Read, copy, store or log a password hash, salt, MFA factor or token that the source returns.
- Import password hashes. A start with `hash_import` is refused with `AUTH0_MIGRATION_HASH_IMPORT_UNAVAILABLE` and nothing is stored.
- Page through more than 1,000 users.

### Routes

All routes take a JSON `POST` body and are served by one function, `bff`.

| Route | What it does |
|---|---|
| `/runs/start` | Starts a run. The body names `password_handling`. |
| `/runs/step` | Extracts one page of the source. Call it again until the answer says `done`. |
| `/runs/status` | Reads a run: phase, counts and expiry. |
| `/runs/finish` | Ends a run as `completed` or `failed` and sets the seven-day expiry. |
| `/runs/platform-register` | Registers the run with the platform. It never registers twice. |
| `/runs/platform-sync` | Sends the ids and emails of the extracted users to the platform, 200 per call. |
| `/runs/platform-status` | Reads the platform side of a run: counts only. |
| `/runs/purge-expired` | Deletes expired runs and their rows. Called only by the platform's daily `purge-expired-runs` schedule. |

### Passwords

The operator chooses `password_handling` once, when the run starts: `reset_on_first_sign_in` or `hash_import`. `hash_import` is refused at start; choose `reset_on_first_sign_in`. The extension never reads, copies, stores or logs a password hash, salt, MFA factor or token that the source returns. It copies only the named columns listed under [What it stores](#6-what-it-stores-and-where-it-sends-data).

## 3. Requirements

- A credential role named `auth0-management` (shape `bearer`), bound to an Auth0 Management API token with `read:users read:connections read:rules read:actions`.
- The tenant host, `{tenant}.auth0.com` or `{tenant}.{region}.auth0.com`. Each call names the tenant, and the region when the tenant has one. The platform refuses any other host.

The calls made are `GET /api/v2/users`, `/api/v2/connections`, `/api/v2/rules` and `/api/v2/actions/actions`. The extension never holds or sees the token.

## 4. Install and configure

1. Install the extension in your project.
2. Bind the `auth0-management` role to the Management API token and the tenant host.

Settings: none. Feature flags (project scope, all on by default): `enable_shadow_mode`, `enable_rule_auto_translation`, `enable_hook_to_workflow_translation`, `enable_mfa_migration`.

Permissions: `egress authenticated_send` on `auth0-management`, and read, write and schema access to the extension's own tables.

## 5. Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `AUTH0_MIGRATION_VALIDATION_ERROR` | The request is not valid. | Check the body fields. |
| `AUTH0_MIGRATION_HASH_IMPORT_UNAVAILABLE` | The run was started with `hash_import`. | Start with `reset_on_first_sign_in`. |
| `AUTH0_MIGRATION_RUN_NOT_FOUND` | No run has that id. | Check `run_id`. |
| `AUTH0_MIGRATION_RUN_STATE_INVALID` | The run is not in a phase that allows the call. | Read `/runs/status`. |
| `AUTH0_MIGRATION_TOKEN_EXPIRED` | Auth0 answered 401 to the bound token. | Bind a fresh Management API token. |
| `AUTH0_MIGRATION_RATE_LIMIT` | Auth0 rate limit. | Wait as `Retry-After` says, then call again. |
| `AUTH0_MIGRATION_TENANT_TOO_LARGE` | The tenant has more users than the list endpoint can page through. | This extension cannot migrate that tenant's users. |
| `AUTH0_MIGRATION_PLATFORM_REFUSED` | The platform refused the run or the user batch; nothing was registered. | Check the request and the install. |
| `AUTH0_MIGRATION_PLATFORM_UNAVAILABLE` | The platform did not answer. | Send the call again. |
| `AUTH0_MIGRATION_NEEDS_OPERATOR` | The run may or may not be registered. It is not registered again. | An operator checks whether the platform has it. |
| `AUTH0_MIGRATION_API_ERROR` | Auth0 answered with an unexpected status or body. | Check the token's scopes and the tenant. |

## 6. What it stores and where it sends data

Tables: `auth0_migration_runs`, `auth0_extracted_users`, `auth0_extracted_connections`, `auth0_extracted_rules_actions`, `auth0_inconsistencies`.

- `auth0_extracted_users` holds the Auth0 user id, the email, and a blocked flag. It is keyed by email for erasure.
- `auth0_inconsistencies` holds the user id, email, the field in question and a severity. It is keyed by email.
- The runs, connections and rules-and-actions tables hold no personal data: counts, phases, connection names and strategies, and rule or action names with a recommendation.

A run ends `completed` or `failed`. Seven days later the schedule deletes it and its rows. A run that is never finished is deleted when its 30-day ceiling passes.

Vendor host: `{tenant}.auth0.com` or `{tenant}.{region}.auth0.com`, for the four `GET` calls. The id and email of each extracted user also go to the platform for import.

## 7. Limits

- Users: 100 per Auth0 page; a tenant at the 1,000-record list cap is refused.
- `platform-sync`: 200 users per call.
- A run is deleted 7 days after it ends, and a run that is never finished when its 30-day ceiling passes.
- Auth0 rate limits are those of your tenant.

## 8. Placeholders

| Placeholder | Stands for | Where to find it |
|---|---|---|
| `{tenant}` | Your Auth0 tenant name, the first label of the tenant host | Auth0 dashboard |
| `{region}` | The region label of the tenant host, when it has one | Auth0 dashboard |
| `$GATEWAY_URL` | The base URL of the project's gateway | Your gateway |
| `$PROJECT_SLUG` | The project's slug | Your project |
| `$OPERATOR_TOKEN` | A token the gateway accepts for the extension's routes | Your gateway |
| `$RUN_ID` | The `run_id` that `/runs/start` returns | The `/runs/start` answer |
| `$AUTH0_TENANT` | Your Auth0 tenant name, sent as `tenant` | Auth0 dashboard |

## 9. Where to go next

- [Examples](snippets/illustrative/)
