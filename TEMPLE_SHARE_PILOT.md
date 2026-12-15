# Temple Share invite-only pilot

Begin with one ward and three to five invited people, including a ward administrator and at least two participants who can try both Share and Serve. Use ward sharing for the first round. Start with a single card for an ordinary assignment and a pair for Family Name Trade. The invite-only fictional pilot is live with assigned test accounts. Use this runbook to rehearse the workflow and prepare the later real-card pilot.

## Prepare a separate environment

1. Use a dedicated hosted project and a separate pilot URL. Restore the schema into the empty project using the owner’s recovery package. Deploy both PDF server functions and enable the 15-minute retention check. Use only the new project’s publishable key in the browser. Keep the current prototype and rehearsal projects available for fictional testing.
2. Run `psql "$TEMPLE_PILOT_DATABASE_URL" -X -v ON_ERROR_STOP=1 -f scripts/check-pilot-database.sql` before adding accounts. Expect `empty_pilot_inventory`, `private_pdf_bucket_configured`, and `retention_check_scheduled` to be true. This report does not change any records. Both existing test projects correctly reported a populated inventory and passed the bucket and schedule checks.
3. Disable public registration in hosted Auth. Remove registration from the pilot pages and keep sign-in and password recovery available. Restrict email links to the pilot site’s exact URLs and provide a first-password setup path for invited members. Verify direct signup is denied as well as checking the visible page. [Supabase Auth configuration](https://supabase.com/docs/guides/auth/general-configuration) · [Redirect URLs](https://supabase.com/docs/guides/auth/redirect-urls)
4. Configure a sender that can reach an ordinary pilot participant. Supabase’s default SMTP serves project-team addresses. A successful reset to an existing test inbox is therefore insufficient evidence that pilot participants can receive emails. Verify invitation delivery and a complete reset with an authorized rehearsal inbox before sending participant invitations. [Supabase SMTP](https://supabase.com/docs/guides/auth/auth-smtp)

## Enable phone alerts

Apply the phone-alerts migration and deploy the `send-temple-phone-alerts` Edge Function. Generate a VAPID key pair and a separate random 32-byte worker token in hexadecimal. In Supabase Vault, store the values as `temple_phone_alert_public_key`, `temple_phone_alert_private_key`, and `temple_phone_alert_worker`. Set `temple_phone_alert_worker_url` to the deployed function URL and schedule `select temple_private.run_phone_alert_worker();` every minute using Supabase Cron. Keep the VAPID private key and the token in Vault. Retain the same VAPID key pair across routine releases so installed devices can keep using their subscriptions.

On an iPhone, add the pilot site to the Home Screen, launch it from its icon, sign in, and enable **Phone Alerts** in Settings. Check notifications with the web app in the background using a fictional share, trade, and chat.

## Build and configure the pilot pages

Run the builder from a clean checkout. Pass only the pilot project's publishable key and the final HTTPS directory URL. The public prototype files remain separate.

```sh
python3 scripts/build-pilot.py \
  --project-ref "$TEMPLE_PILOT_PROJECT_REF" \
  --publishable-key "$TEMPLE_PILOT_PUBLISHABLE_KEY" \
  --base-url "$TEMPLE_PILOT_BASE_URL" \
  ./pilot-output
```

Use these settings in the pilot project's **Authentication** dashboard.

| Setting | Value |
| --- | --- |
| Site URL | `https://jtg9j58497-png.github.io/temple-share/pilot` |
| Password recovery redirect URL | `https://jtg9j58497-png.github.io/temple-share/pilot/auth-test.html` |
| Invite user subject | `Your Temple Share pilot invitation` |
| Invite user body | [Pilot invitation HTML](./scripts/pilot/invite-email.html) |

The [invitation page](https://jtg9j58497-png.github.io/temple-share/pilot/accept-invite.html) keeps the token in the URL fragment only until the page loads. It verifies the token after the recipient selects **Accept invitation**, then lets them choose a password. [Supabase email templates](https://supabase.com/docs/guides/auth/auth-email-templates)

The build and JavaScript checks verified that registration controls were removed and the prototype backend reference was excluded. Tests with simulated Auth responses covered unused and expired links, password retry, and duplicate submissions. With the owner’s change saved, the hosted Auth API reported that public signup was disabled and rejected a direct signup with `signup_disabled`. Email confirmation remained required. The pilot pages are built for the `/temple-share/pilot/` path on GitHub Pages. The one-inbox invitation rehearsal is prepared. Actual email delivery and hosted first-password setup still need verification.

## Rehearse one invitation

1. Verify the configured sender and choose one owner-controlled inbox without an existing pilot Auth account. Supabase's default sender is limited to project-team recipients. To verify an ordinary recipient, use the pilot's configured custom sender and a non-team test inbox.
2. Send one approved invitation using the hosted **Authentication → Users → Invite user** action. Record whether the email arrives and whether its link opens the pilot invitation page. Keep the link and password out of test notes.
3. The recipient selects **Accept invitation**, chooses a password of at least 12 characters, and signs in from a fresh browser session. Verify that the account can request ward membership and that sharing stays unavailable until a scoped administrator approves the request.
4. Check that the invitation fails after use. Record what passed before considering real participant invitations.

## Rehearse with fictional cards

- Use a temporary ward administrator and fictional members. Verify an invited member can set a password, sign in and request ward verification. Approval should require the scoped administrator. Verify a signed-out visitor and a pending member cannot browse or open a card, and that an unrelated signed-in member cannot read card or chat data.
- Run the six database checks in the [handover](./TEMPLE_SHARE_HANDOVER.md) and the [in-app alert check](./scripts/check-in-app-alerts.sql). In a browser, publish and claim a fictional PDF, open it as the assigned member, send a private message without email consent, return the card and verify reassignment. Check that completion ends downloads and enables Circle of Gratitude. For Family Name Trade, verify both members must agree before the opposite card or chat opens. Confirm that the deployed cleanup function deletes an eligible fictional file and preserves active files.
- Verify the rehearsal account, fixture and file cleanup before adding the pilot ward and its scoped administrator. Check that the pilot page accurately describes the invitation process, Sharer responsibility to verify reservations and ordinance status, and the 72-hour retention period after completion or withdrawal.

### Hosted pilot PDF and chat rehearsal

- Three temporary fictional accounts signed in against the dedicated pilot project. The Sharer created a draft, uploaded a one-page PDF and published it. The assigned Server downloaded the exact bytes. The unassigned Server and an unrelated verified member were denied card access before assignment.
- With email sharing declined, the Server sent an on-site message that the Sharer could read. The unrelated member received no conversation. Returning the card ended the first Server's access. A different verified member then claimed it and downloaded the exact PDF.
- Reported completion ended downloads for both participants and enabled a Circle of Gratitude thank-you. The new conversation contained only the new assignment’s thank-you. The cleanup function physically removed the fictional PDF through the Storage API after the test adjusted its closure time past 72 hours. The cleanup check then found zero accounts, sessions, profiles, stakes, cards, messages and files.
- This rehearsal used the hosted APIs and pre-provisioned fictional accounts. Email invitation and redirect setup were deferred at the owner's direction. It sent no email and used no real data.

### Hosted pilot Family Name Trade rehearsal

- Three fictional verified members signed in on the dedicated pilot backend. Two posted opposite-gender trade cards with actual one-page PDFs. The offer appeared without its protected family name. A pending request appeared in the recipient's incoming count but exposed neither the other name nor an assigned card, PDF, or chat.
- Acceptance gave each member the correct assignment and matching PDF bytes. Both participants could read the private message. The unrelated verified member received neither the PDF nor a conversation.
- Reporting one card complete kept Circle of Gratitude unavailable. Reporting both complete ended assigned-card downloads and opened private thank-yous in the trade conversation. The recipient could read the thank-you.
- After adjusting the two fictional closure times past 72 hours, the retention endpoint deleted both files. Cleanup left zero accounts, sessions, stakes, cards, offers, exchanges, messages, or files. The test used the hosted APIs and sent no invitation emails.

### Hosted pilot ward approval rehearsal

- A fictional applicant requested membership. The assigned ward administrator could see the request. An administrator from another ward in the same stake and the applicant could neither see the pending review entry nor approve it. Duplicate requests and attempts to create PDF or trade drafts while pending were rejected.
- The scoped administrator approved the request. The applicant's original signed-in session could then create both types of draft. The other administrator could not revoke the verified membership. When the scoped administrator revoked it, the same applicant session again could not create either type of draft.
- The private audit history recorded approval followed by revocation with the correct actor and membership. Cleanup found zero accounts, sessions, wards, memberships, administrator assignments, drafts, audit rows, and files. The hosted check sent no email and uploaded no PDF.

### Ward membership screen after administrator setup

- The pilot administrator signed in and approved two fictional ward requests through Settings. The audit history verified both approvals. A rolled-back database check verified that revoking one request leaves the other verified.
- The published prototype and pilot now explain when no pending requests are visible and hide the request control when there are no additional wards to select. Simulated checks covered pending rows, eligible wards, an empty ward list, loading, and stale results after an account change. Published files matched the tested source.
- The four database regression checks passed again with the pilot administrator and fictional verified memberships present. Temporary regression rows rolled back.

### Hosted assigned-account journey without email

- A fictional tester replaced their temporary password. The old login and existing session stopped working, and a fresh sign-in worked with the new password.
- The tester requested ward membership. Before approval, the account could neither see nor claim an available ordinance. A scoped administrator approved it, and the same session could then see and claim.
- Private chat and its in-app alert worked with contact sharing declined. The unrelated administrator could not read the chat. Completion was denied until the tester recorded acceptance in the fictional invitation workflow.
- This rehearsal exercised the hosted Temple Share APIs. It sent no email or FamilySearch invitation.

### Hosted claim and service-limit checks

- Three pairs of overlapping claims each produced one assignee. A returned FamilySearch listing became available in the original ward after the contributor confirmed it was safe to share again. The reassigned conversation started empty.
- A ward administrator revoked a volunteer's membership during a live PDF assignment. The card went on hold and the former volunteer could no longer download it. Their return made the card available in the original ward. The next volunteer downloaded matching bytes, and completion ended downloads. The retention job removed the fictional PDF after the test moved its completion date past 72 hours.
- At the 24-hour ordinance limit and one-hour thank-you limit, two overlapping requests for the final slot produced one success each. The final totals were 300 ordinance records and 100 thank-yous. These checks used isolated fictional accounts and no live invitations.

## Run the real-card pilot after owner approval

- Invite only the owner-approved participants. The ward administrator verifies each request manually. Members choose what they share, and they verify that the ordinance is incomplete and currently reserved so another person cannot reserve it online. Temple Share uses its own accounts and file storage.
- Collect feedback on joining, finding a card, chat, returning an incomplete card, and completion. Use the existing holds and scoped administrator controls if an assignment needs review. Pause new invitations and uploads if card access or private messaging behaves unexpectedly. Keep current members informed through the pilot contact chosen by the owner.

## Current fictional pilot status

Open the [fictional pilot](https://jtg9j58497-png.github.io/temple-share/pilot/connected-test.html) and sign in with an assigned test account. Use fictional names and PDF cards. The verified ward administrator handles membership requests manually. The account and first-time guides explain how testers join. Assigned testers can change their temporary password under **Settings → Change password**. The pilot checks the current password in a separate session before changing it, then returns the tester to sign-in because Auth revokes the original session. The assigned-account rehearsal verified fresh sign-in with the new password, denial of the old password, and the normal pending-membership restrictions.

- The latest preflight found one ward, one scoped administrator and three verified memberships. There were no pending memberships, ordinance records, trade offers or stored PDFs. A populated account inventory is expected after pilot setup.
- Hosted Auth reports that public signup is disabled and email confirmation is required. Both PDF functions are active, and the private bucket accepts only PDFs up to 5 MiB. The upload and download function requires a user JWT. The retention function uses its separate signed-request check.
- The active 15-minute retention schedule showed 17 successful scheduled checks, zero recorded failures in the preceding 24 hours and no files due. Physical removal of eligible fictional files was verified in the hosted rehearsal above.
- Pending membership alerts appear in Settings for the scoped administrator. Participants see new messages in Private chats for ordinary assignments and accepted Family Name Trades. The signed-out alert API request was denied. The published pages and their local scripts matched the checked-in version.
- All seven database regression checks passed on the fictional pilot. They cover card authorization, Share and Serve privacy, trade privacy, retention, service limits, ward and stake sharing, and in-app alerts. Test records rolled back.

The one-inbox rehearsal awaits a confirmed recipient and sender. SMS remains deferred. Moving to a real-member pilot requires the owner's approval and a verified invitation and first-password flow for an ordinary recipient.
