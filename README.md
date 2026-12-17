# temple-share
Online Temple Credenza

## Pre-launch checklist

- [ ] **New-account access (December 16, 2026):** Review the Account Access section on desktop and phones. Provide a clear "New to Temple Name Share? Request an Account" link below the sign-in controls during the invite-only pilot. Confirm the request process before enabling it and ensure it does not bypass account verification or Ward/Stake membership approval. Before public launch, decide whether to change the wording to "Create an Account" and verify that the registration and membership approval flow works securely end to end.

- [ ] **Pilot account request test:** Organizer confirmed control of dedicated address `templenameshare@gmail.com`; the live link has been restored with a prefilled request (name, intended sign-in email address, Ward and Stake). Confirm delivery from phone and desktop, manually invite an approved requester, and verify membership approval before sharing, accepting or trading. Do not enable open registration during the invite-only pilot.

## Registration pilot test — December 17, 2026

- [x] Desktop account request email received at the dedicated Temple Name Share inbox.
- [x] Organizer sent an invitation through the existing Supabase project; new member received the email, verified their email address, created a password, signed out, and signed back in successfully.
- [x] New member requested Ward membership; an authorized Fremont Hills Ward administrator approved it through Settings; the database recorded verified membership and the member saw the Verified member status.
- [x] Newly approved member opened Share and the single verified Ward was preselected. No live family name card was submitted in this registration test.
- [x] Verified member confirmed additional-Ward request controls start collapsed and administrator-only requests are hidden from ordinary members.
- [ ] Repeat the new account request, invitation, and membership process on a phone; verify the new automatic Ward/Stake profile population on a fresh first-time request. Check the latest duplicate-profile-field removal visually on desktop and phone.
- [x] Implement administrator-managed invitations directly in Settings → Ward Administration → Approve new account request. The organizer reviews the existing request email; only authorized administrators can invite accounts for managed Wards. The member creates their own password; membership verification remains separate. The server validates permissions and logs throttled attempts without retaining plaintext recipient email. Pilot limits: 5 attempts per administrator and 30 total per hour, with a 10-minute cooldown per email.
- [x] Live desktop test of the in-site invitation with a fresh controlled email address: administrator invited from Settings, custom Gmail SMTP accepted the email, invite link opened account setup, new member created a password, requested Ward membership, administrator approved in Settings, member signed in again and confirmed Verified member and automatic Fremont Hills Ward selection on Share. No Supabase dashboard was needed for account or membership approval. Ordinary member administrator controls were hidden. SQL permission checks, rollback-only quota test, and simulated confirmation/cancel flow passed.
- [x] Custom Gmail SMTP configured for the pilot with the dedicated Temple Name Share address; the invitation sending, account setup and verification flow worked. Gmail is a pilot solution, not a confirmed production-grade delivery service.
- [ ] Verify password recovery and email change delivery through custom SMTP; test invitation receipt across additional email providers and mobile devices. Confirm the recipient received the actual invitation in their inbox (rather than using the sender's copy), and consider a dedicated transactional email provider before Stake expansion.
- [ ] Review and securely reconcile the previously malformed legacy test account and mistakenly addressed invitation. Do not remove accounts or modify existing membership approvals without confirming the intended cleanup.

## Future enhancements

- [ ] **Automatic Ward/Stake membership verification (December 17, 2026):** If the FamilySearch API application is approved and the granted permissions include access to authoritative current Ward/Stake membership information (or a separate authorized Church membership integration becomes available), investigate automatically matching and verifying a member's identity and Ward/Stake affiliation with their consent. API approval alone does not establish access to membership records. Preserve manual Ward administrator review as a fallback for unavailable data, ambiguous matches, or discrepancies; do not grant verified membership from self-reported information alone. Keep existing server-side membership and sharing permissions intact.
