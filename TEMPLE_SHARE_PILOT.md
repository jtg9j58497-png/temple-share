# Temple Share invite-only pilot

Begin with one ward and three to five invited people, including a ward administrator and at least two participants who can try both Share and Serve. Use ward sharing for the first round. Start with a single card for an ordinary assignment and a pair for Family Name Trade. The owner chose a small pilot as the next milestone. Activation and participant invitations are pending.

## Prepare a separate environment

1. Use a dedicated hosted project and a separate pilot URL. Restore the schema into the empty project using the owner’s recovery package. Deploy both PDF server functions and enable the 15-minute retention check. Use only the new project’s publishable key in the browser. Keep the current prototype and rehearsal projects available for fictional testing.
2. Run `psql "$TEMPLE_PILOT_DATABASE_URL" -X -v ON_ERROR_STOP=1 -f scripts/check-pilot-database.sql` before adding accounts. Expect `empty_pilot_inventory`, `private_pdf_bucket_configured`, and `retention_check_scheduled` to be true. This report does not change any records. Both existing test projects correctly reported a populated inventory and passed the bucket and schedule checks.
3. Disable public registration in hosted Auth. Remove registration from the pilot pages and keep sign-in and password recovery available. Restrict email links to the pilot site’s exact URLs and provide a first-password setup path for invited members. Verify direct signup is denied as well as checking the visible page. [Supabase Auth configuration](https://supabase.com/docs/guides/auth/general-configuration) · [Redirect URLs](https://supabase.com/docs/guides/auth/redirect-urls)
4. Configure a sender that can reach an ordinary pilot participant. Supabase’s default SMTP serves project-team addresses. A successful reset to an existing test inbox is therefore insufficient evidence that pilot participants can receive emails. Verify invitation delivery and a complete reset with an authorized rehearsal inbox before sending participant invitations. [Supabase SMTP](https://supabase.com/docs/guides/auth/auth-smtp)

## Build and configure the pilot pages

Run the builder from a clean checkout. Pass only the pilot project's publishable key and the final HTTPS directory URL. The public prototype files remain separate.

```sh
python3 scripts/build-pilot.py \
  --project-ref "$TEMPLE_PILOT_PROJECT_REF" \
  --publishable-key "$TEMPLE_PILOT_PUBLISHABLE_KEY" \
  --base-url "$TEMPLE_PILOT_BASE_URL" \
  ./pilot-output
```

Set the pilot's Auth Site URL to the deployed directory without a trailing slash. Allow the exact `auth-test.html` password-recovery URL on that host. In the pilot project's **Invite user** email template, link to `{{ .SiteURL }}/accept-invite.html#token_hash={{ .TokenHash }}`. The page uses the pilot project to confirm the invitation when the recipient clicks **Accept invitation**, then lets them choose a password and sign in. It removes the token fragment from the address bar after loading. [Supabase email templates](https://supabase.com/docs/guides/auth/auth-email-templates)

The build and JavaScript checks verified that registration controls were removed and the prototype backend reference was excluded. Tests with simulated Auth responses covered unused and expired links, password retry, and duplicate submissions. With the owner’s change saved, the hosted Auth API reported that public signup was disabled and rejected a direct signup with `signup_disabled`. Email confirmation remained required. The pilot pages are built for the `/temple-share/pilot/` path on GitHub Pages. Live invitation delivery and hosted first-password setup remain unverified.

## Rehearse with fictional cards

- Use a temporary ward administrator and fictional members. Verify an invited member can set a password, sign in and request ward verification. Approval should require the scoped administrator. Verify a signed-out visitor and a pending member cannot browse or open a card, and that an unrelated signed-in member cannot read card or chat data.
- Run the four database regression checks listed in the [handover](./TEMPLE_SHARE_HANDOVER.md). In a browser, publish and claim a fictional PDF, open it as the assigned member, send a private message without email consent, return the card and verify reassignment. Check that completion ends downloads and enables Circle of Gratitude. For Family Name Trade, verify both members must agree before the opposite card or chat opens. Confirm that the deployed cleanup function deletes an eligible fictional file and preserves active files.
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

## Run the real-card pilot after owner approval

- Invite only the owner-approved participants. The ward administrator verifies each request manually. Members choose what they share, and they verify that the ordinance is incomplete and currently reserved so another person cannot reserve it online. Temple Share uses its own accounts and file storage.
- Collect feedback on joining, finding a card, chat, returning an incomplete card, and completion. Use the existing holds and scoped administrator controls if an assignment needs review. Pause new invitations and uploads if card access or private messaging behaves unexpectedly. Keep current members informed through the pilot contact chosen by the owner.

## Current status

The owner chose to keep the pilot fictional. The pilot page, Share form, and Family Name Trade form all ask users to use fictional names and PDF cards only. Real-member onboarding and email invitations remain deferred. The pilot's first-time guide and sign-in screens tell testers to use an account assigned by the organizer. The prototype guide still describes creating a prototype account.

The public prototype still permits account registration. Both existing hosted projects already contain fictional users, records and PDFs. With the owner’s approval, the isolated rehearsal project was paused to free an active project slot. The public prototype was verified online. The owner approved a $0 project quote and the separate Temple Share Pilot project was created. The schema recovery package was applied as one migration covering versions through `20261130200942`. Both PDF functions are active, the PDF bucket is private and PDF-only, and the 15-minute retention job is scheduled. All four database regression checks passed. The preflight verified zero accounts, wards, ordinance records, trade offers and PDFs. The pilot pages have been built for deployment and public signup is disabled for the separate backend. Pilot Auth redirects, the invitation template, and an email sender still need configuration and live rehearsal. No participant invitations have been sent and no real cards have been introduced.
