# MEDIVO device test plan

Run this on a real Android phone and a real iPhone before the pilot, using the
production configuration. Tick each line. Write down the date, the phone model and
who tested.

## All roles
- [ ] Sign in with the right password and the authenticator code. The home screen opens.
- [ ] A wrong password shows one general message. Five wrong tries lock sign-in.
- [ ] Close the app and open it again. It asks for the biometric (or a new sign-in).
- [ ] Leave the app idle until it locks. It asks to unlock.
- [ ] Switch apps. In the app switcher the MEDIVO screen shows only the logo.
- [ ] Turn off the internet. Saved screens still open and the offline banner shows.
- [ ] Turn the internet on. Pull down. The banner goes and the data refreshes.
- [ ] Security, Run all: all 14 checks pass.
- [ ] Sign out. Sign in as someone else. Nothing of the first person is visible.

## Pharmacist
- [ ] Stock: add a batch. An expired date is refused.
- [ ] Stock: validate a batch. The tick appears.
- [ ] Stock: import a valid CSV. Rows are accepted. The same file again says "Already imported".
- [ ] Stock: import a CSV with a patient column. It is refused on the phone.
- [ ] Forecast: pick a medicine, switch AI model, Baseline and Manual. Run forecast. Run again: "Reused".
- [ ] Plan: Generate plan. Orders and transfers appear, all in whole packs.
- [ ] Plan: after the purchaser's review, Approve plan. It asks for validated batches and handling rules.
- [ ] Plan: after approval, Export approved and Record outcome work.

## Purchaser
- [ ] Plan: Submit review. The Approve button stays off for this role.
- [ ] Stock: Add batch is not offered. Validate is not offered.
- [ ] Forecast: Manual forecast needs an assumption before it can be saved.

## Branch manager
- [ ] Plan, Transfers: Approve and Reject work, once each. A second try is refused.
- [ ] Plan, Recalls: a recall asks for a reason and a fresh authenticator code.
- [ ] Forecast: viewing works, running a forecast is not offered.

## Look and feel
- [ ] Dark, Light and Match device all look right and are remembered.
- [ ] Portrait and landscape both work. Large system text does not break screens.
- [ ] Every button can be reached with one thumb on a small phone.

## Result
Date: ____  Phone: ____  Tester: ____  Passed: ____ / ____  Notes: ____