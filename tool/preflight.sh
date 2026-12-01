#!/usr/bin/env bash
# Checks the project before a release.
# Usage (from the project root):
#   bash tool/preflight.sh          full check (analyze and tests too)
#   bash tool/preflight.sh --quick  only the file checks
set -uo pipefail

QUICK=0
[[ "${1:-}" == "--quick" ]] && QUICK=1

FAILS=0
WARNS=0
pass() { printf '  PASS  %s\n' "$1"; }
fail() { printf '  FAIL  %s\n' "$1"; FAILS=$((FAILS + 1)); }
warn() { printf '  WARN  %s\n' "$1"; WARNS=$((WARNS + 1)); }

if [[ ! -f pubspec.yaml ]]; then
  echo "Run this from the project root (the folder with pubspec.yaml)."
  exit 2
fi

echo "MEDIVO preflight"
echo

echo "Code"
if [[ $QUICK -eq 1 ]]; then
  warn "analyze and tests skipped (--quick)"
else
  if flutter analyze >/dev/null 2>&1; then pass "flutter analyze is clean"; else fail "flutter analyze reports problems"; fi
  if flutter test >/dev/null 2>&1; then pass "flutter test passes"; else fail "flutter test has failures"; fi
fi

echo
echo "Secrets"
if git rev-parse --git-dir >/dev/null 2>&1; then
  HITS="$(git grep -nIE 'service_role|sb_secret_|eyJ[A-Za-z0-9_-]{20,}\.' -- \
    ':!docs' ':!supabase' ':!README.md' ':!.github' ':!tool' 2>/dev/null || true)"
  if [[ -z "$HITS" ]]; then pass "no keys or secrets in tracked files"; else fail "possible secret in tracked files:"; echo "$HITS" | head -5; fi

  TRACKED_ENV="$(git ls-files env 2>/dev/null | grep -v 'example' || true)"
  if [[ -z "$TRACKED_ENV" ]]; then pass "no real env file is tracked"; else fail "tracked env file: $TRACKED_ENV"; fi

  TRACKED_KEYS="$(git ls-files 2>/dev/null | grep -E '(\.jks$|\.keystore$|key\.properties$|GoogleService-Info\.plist$|google-services\.json$)' || true)"
  if [[ -z "$TRACKED_KEYS" ]]; then pass "no signing keys are tracked"; else fail "signing or service file is tracked: $TRACKED_KEYS"; fi
else
  warn "not a git repository, secret checks skipped"
fi

echo
echo "Android"
GRADLE="android/app/build.gradle.kts"
MANIFEST="android/app/src/main/AndroidManifest.xml"
if [[ -f "$GRADLE" ]]; then
  APP_ID="$(grep -E 'applicationId *= *"' "$GRADLE" | head -1 | sed -E 's/.*"([^"]+)".*/\1/')"
  if [[ -z "$APP_ID" ]]; then warn "applicationId not found"
  elif [[ "$APP_ID" == com.example.* ]]; then fail "applicationId is still $APP_ID (run tool/rename_app.sh)"
  else pass "applicationId is $APP_ID"; fi
  if grep -q 'signingConfigs' "$GRADLE" && grep -q 'key.properties' "$GRADLE"; then pass "release signing is configured"; else warn "release signing is not configured yet (see docs/RELEASE_CHECKLIST.md)"; fi
else
  warn "$GRADLE not found"
fi
if [[ -f "$MANIFEST" ]]; then
  grep -q 'android.permission.INTERNET' "$MANIFEST" && pass "INTERNET permission is in the main manifest" || fail "INTERNET permission is missing from the main manifest (release builds could not reach the server)"
  grep -q 'android:allowBackup="false"' "$MANIFEST" && pass "auto backup is off" || fail "android:allowBackup is not false"
  grep -q 'usesCleartextTraffic="false"' "$MANIFEST" && pass "plain http traffic is off" || fail "usesCleartextTraffic is not false"
  grep -q 'android.permission.USE_BIOMETRIC' "$MANIFEST" && pass "biometric permission is declared" || fail "USE_BIOMETRIC is missing"
else
  warn "$MANIFEST not found"
fi

echo
echo "iOS"
PLIST="ios/Runner/Info.plist"
if [[ -f "$PLIST" ]]; then
  grep -q 'NSFaceIDUsageDescription' "$PLIST" && pass "Face ID usage text is set" || fail "NSFaceIDUsageDescription is missing"
  BUNDLE="$(grep -rhoE 'PRODUCT_BUNDLE_IDENTIFIER = [^;]+' ios/Runner.xcodeproj/project.pbxproj 2>/dev/null | head -1 | sed 's/.*= //')"
  if [[ "$BUNDLE" == com.example.* ]]; then fail "iOS bundle id is still $BUNDLE"; elif [[ -n "$BUNDLE" ]]; then pass "iOS bundle id is $BUNDLE"; fi
else
  warn "$PLIST not found"
fi

echo
echo "Release"
VERSION="$(grep -E '^version:' pubspec.yaml | head -1 | awk '{print $2}')"
if [[ "$VERSION" == "0.1.0+1" ]]; then warn "version is still $VERSION (raise it before a release)"; else pass "version is $VERSION"; fi
if [[ -f docs/PRIVACY_POLICY.md ]]; then
  if grep -q '\[[A-Za-z ]*\]' docs/PRIVACY_POLICY.md; then warn "the privacy policy still has [placeholders] to fill in"; else pass "the privacy policy has no placeholders left"; fi
else
  fail "docs/PRIVACY_POLICY.md is missing (both stores need a privacy policy)"
fi
[[ -f env/prod.json ]] && pass "env/prod.json exists locally" || warn "env/prod.json does not exist yet (copy env/prod.example.json)"

echo
if [[ $FAILS -gt 0 ]]; then
  echo "Result: $FAILS failed, $WARNS warnings. Fix the FAIL lines first."
  exit 1
fi
echo "Result: no failures, $WARNS warnings."