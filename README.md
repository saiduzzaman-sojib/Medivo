# MEDIVO

Pharmacy stock and expiry planner for pharmacy chains in Bangladesh.
Flutter app (Android, iOS, web) on a Supabase (PostgreSQL) backend.

MEDIVO forecasts demand per medicine and branch, then plans orders and branch
transfers so stock is sold or moved before it expires. Every approval is checked
by the database, and every action is written to a tamper-evident audit chain.

## Who can do what

| Action | Pharmacist | Purchaser | Branch manager |
|---|---|---|---|
| View overview, forecasts and the audit log | yes | yes | yes |
| Import sales, run forecasts | yes | yes | no |
| Add and validate batches | yes | no | no |
| Submit a plan review | no | yes | no |
| Approve and lock a plan, record outcomes | yes | no | no |
| Approve or reject transfers, approve recalls | no | no | yes |

The same matrix lives in the app (`lib/core/models/permissions.dart`) and in the
database (`role_permissions`). The Security tab checks that the two agree.

## Security model

| Layer | What it does |
|---|---|
| Sign-in | Password plus a 6-digit authenticator code (TOTP), required by the database, not only the app |
| Session | Kept in the Keychain or Keystore. Auto-locks after idle time, biometric unlock |
| Tenants | Every row belongs to one organisation. Row level security shows people only their own |
| Writes | The app role can only read. Every change is a database function that checks role, tenant and version |
| Plans | An approved plan revision can never change, even for the database owner |
| Audit | Append-only, hash-chained. The Security tab verifies the chain |
| Offline | Saved reads only, per user, wiped on sign-out. Writes are never queued |

## Setup

1. Install Flutter and an editor. Create a Supabase project and turn **off** "Allow new users to sign up".
2. Run the SQL files in `supabase/migrations/` in order (001 to 019).
   Skip `004_seed.sql` on a real project.
3. Create users in the Supabase dashboard, then link them with `supabase/migrations/005_link_users.sql`
   (or the admin functions in `018_admin.sql`).
4. Copy `env/dev.example.json` to `env/dev.json` and fill in the project URL and the publishable key.
   Never put the service role key anywhere in this repository.
5. Run:

```bash
flutter pub get
flutter analyze && flutter test
flutter run --dart-define-from-file=env/dev.json
```

## Project layout

```
lib/
  core/        theme, router, auth, offline, security, models, utils
  features/    auth, home, stock, overview, forecast, plan, security
  shared/      small shared widgets
supabase/migrations/   schema, security rules, functions, seed data, tests
docs/                  backup and restore, release checklist
```

## Tests

- `flutter test` runs the unit tests (rules, planner, forecast engine, offline cache).
- The `*_tests.sql` files in `supabase/migrations/` check the database rules.
  Run each in the SQL editor. They roll back, so they change nothing.
- The Security tab in the app runs 14 live acceptance checks per role.

## Limits (be honest in a pilot)

- Forecasts and plans are calculated on the device and recorded on the server. The server
  re-checks the rules, but a server-side worker is still to come.
- Offline mode shows saved data only. Changes need a connection.
- The interface is English only.
- No accuracy is claimed. Numeric targets are agreed with the owner first.

See `docs/BACKUP_RESTORE.md` and `docs/RELEASE_CHECKLIST.md` before going live.