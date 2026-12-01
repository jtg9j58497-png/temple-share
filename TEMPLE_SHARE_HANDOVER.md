# Temple Share — Master Development & AI Handover
Baseline: 2026-11-28. Reconstructed handover, not a complete historical archive.

## Start here
You are the delegated developer and QA coordinator. The owner is not expected to program, reconstruct requirements, or supervise minor steps. Recover existing work before changing it. Work independently in substantial batches; ask only for necessary permissions, product decisions or authenticated browser actions. Verify exact UI labels and page context against current source. Never invent test results, claim background work, or count code inspection as runtime testing. Maintain this record after every meaningful change. Preserve existing security; use fictional test data only. Do not expose credentials, personal data, real ordinance cards or account identifiers in documentation or commits.

## Vision and boundaries
Temple Share connects people who have family temple ordinance opportunities with people willing to serve. Motto: Share a Name. Bless a Family. Turn Hearts. Temple Share is an independent prototype with its own accounts and private storage. Testing uses fictional ordinance cards. Members choose what they share and are responsible for the cards they submit. Completion reports are entered by members.

## Infrastructure
- Repository: https://github.com/jtg9j58497-png/temple-share (public, main). Do not put secrets or private records here.
- Connected test: https://jtg9j58497-png.github.io/temple-share/connected-test.html
- connected-test.html is current connected test UI; index.html is older local prototype; auth-test.html handles auth test flow. Inspect repository history for other artifacts.
- Supabase project: Temple Share. Owner should connect their existing project through authorized tools; do not create a replacement database. Dashboard: https://supabase.com/dashboard/projects
- Supabase Auth, Postgres, RLS, RPCs, private Storage. Frontend uses publishable key only. Never expose service-role credentials. Hosting deployment must be independently verified.
- Live schema inventory verified: public.profiles, stakes, wards, memberships, membership_administrators, shared_ordinances, ordinance_batches, gratitude_messages. Private helper schema temple_private. Private bucket temple-cards, 5 MiB limit, application/pdf. Obtain live schema-only export/migrations and function definitions before implementation; this document is not a database backup.

## Recovered product requirements
- Navigation: Home, I'd Like to Share, I'd Like to Serve, My Shared Names, My Temple Service, Settings. Preserve navigation help and accessible feedback.
- Auth: registration/email verification, sign in/out, password recovery, profile persistence. Own profile only; ward/stake profile text is not membership authority.
- Membership: stakes/wards, unique user/ward membership, pending/verified/revoked, scoped administrator approval/revocation/reinstatement. No self-approval. Verified membership required for sharing and claiming in authorized ward/stake scope. Pending/anonymous access restricted.
- Sharing: fictional names, ordinance type, ward/stake scope, FamilySearch invitation or PDF card. Group/batch review before publish; one method per batch; up to 100 opportunities per batch; one name per PDF; draft before upload and publication. Exact UI labels: Save group & continue; Review and share; Publish reviewed batch.
- Claiming: exclusive assignment, consent optional for contributor to see volunteer email for FamilySearch invitation. No email disclosure without consent. Invitation Sent — Awaiting Acceptance; acceptance -> Ready to Perform. Completion disabled before acceptance; confirmation required; Reported complete; remove completion/return actions when complete.
- Returns: request, review, safe reassignment, Keep on Hold, administrator review of revoked assignments. Preserve safe-return confirmation; do not silently reassign held assignments.
- Contributor revocation hides available records and prevents claims; verified membership locked on claim. Reinstatement restores eligibility subject to suspension/restoration rules. Existing assignments involving revoked contributor or volunteer require scoped review. Preserve existing implementation; recover exact manual restoration semantics from live functions and prior records before changes.
- Circle of Gratitude: private messages, sender role/timestamps, navigation and prompts. Historical gratitude preserved after revocation; revoked members cannot send. Whether revoked participants may read historical messages is unresolved.
- Limits approved: 100 gratitude messages/hour, no daily gratitude cap; 300 new ordinance records/24 hours including drafts. Batch cap 100. Preserve idempotency and concurrency protections.

## Security baseline (live inspections)
- RLS policies: profiles own SELECT/UPDATE; memberships own SELECT; shared_ordinances contributor own SELECT, verified available SELECT, assigned volunteer SELECT. Other five public tables have RLS with no policies, consistent with RPC-only access; do not add permissive policies to silence advisor.
- Storage objects SELECT and INSERT only for authenticated under ordinance-specific path <ordinance UUID>/card; no ordinary UPDATE/DELETE. SELECT status and verified contributor/assigned volunteer scope conditions; completed cards hidden. INSERT verified contributor, unassigned draft/available. Review whether sharing_method must explicitly be card and whether held/suspended states need additional restrictions.
- Card RPCs create_card_draft, prepare_card_batch, publish_card_draft, publish_card_batch authenticated only; guard_card_availability not callable by anon/authenticated, enabled BEFORE INSERT OR UPDATE trigger. Functions use restricted search paths; verify auth/ownership/membership/size checks and batch ownership/atomicity. Metadata MIME/size does not establish valid PDF content.
- UI checks %PDF- header, <=5 MiB, one name per card; upload upsert:false; retry compares bytes; downloads via authenticated Storage API, not signed public links. Browser header checks are not server validation.
- Supabase advisor: five RLS-without-policy INFO, 30 authenticated SECURITY DEFINER warnings (review intended grants and authorization individually), leaked-password protection disabled WARN. No error-level findings in that scan; not a security certification.
- Latest functional security commit 74fa5e7cdaceabf3997eaef220da324f30d9fd1c: clear temporary PDF links on auth changes and ordinance refresh, reject stale async downloads, expire links 30 seconds after preparation. Source verified; browser expiry confirmed. No CI/deployment status returned for commit. Already saved files cannot be revoked.

## Development history and evidence quality
Prior reports: auth/profile stages 1–5 passed registration, sign-in/out, recovery, own-profile isolation; stage 6 membership foundation and limits; stage 7 contributor availability, claim protection and revoked assignment review; stage 9C restoration browser tests; stage 10 browser regression reported complete. Stage 11A.1–.2 permission inspections; earlier reports of 34, 74 and 85 checks in various sessions are not reconciled and must not be added together. Stage 11A.3–.5 reportedly passed profile/private access checks; recover exact evidence before relying on them. One earlier privacy finding not fully recovered.
Current Stage 11A.7 session: 44 cumulative checks reported, mostly configuration/source inspections; not 44 independent end-to-end tests. Actual role-based SQL SELECTs: anonymous and three authenticated test identities saw zero of three completed PDF objects. This does not establish active-card isolation. Publication-without-PDF behavioral SQL test blocked by execution tool; no result. User created fictional PDF Security Test as Test Volunteer One, published it, clicked Prepare test PDF and saved a file; file opening not confirmed. User observed Save PDF link disappear automatically without saving: live expiry PASS. Refresh/sign-out/navigation cleanup not verified. Previous assistant gave incorrect labels and page instructions; do not repeat. No further user testing requested after user stopped.

## Current prototype status

The published site is a fictional-card prototype. Use the checkpoints below as historical evidence and this section for the current handoff.

- Verified ward members can share up to 12 PDFs per submission or up to 100 FamilySearch invitations per batch. The 24-hour limit is 300 new records, including drafts. Share and Family Name Trade explain the member’s responsibility to verify ordinance status and the reservation before submitting.
- Assigned members have private on-site chat regardless of email consent. Trade members get chat and reciprocal card access after accepting an exchange. Circle of Gratitude is a private thank-you in the conversation after reported completion. Completed thank-yous remain readable to their participants after revocation. New messages require current authorization.
- The private PDF functions control uploads and downloads. A returned, incomplete card can be reassigned. Completion and withdrawal stop downloads and start the 72-hour retention period for the stored file. The 15-minute scheduler checks for eligible PDFs.
- Published browser assets and the source of both deployed PDF functions matched GitHub. All four repository database checks passed together on both hosted projects and left zero fixture stakes. The checks covered PDF authorization, Share and Serve privacy, trade privacy, and the retention cutoff. The latest scheduler check and reusable commands are recorded below.
- The owner received a live password reset email and opened its link to the published new-password form. Separately, hosted rehearsal verified saving a changed password using a signed-in disposable account. Fresh sign-in rejected the old password and accepted the new password. A single hosted run from the emailed reset link through submission and fresh sign-in remains unverified. Spoken output from a screen reader also remains unverified. The owner deferred the oversized hosted upload check. The isolated runtime verified the size limit. The earlier browser and hosted tests are labeled by environment below.
- The owner chose to prepare a small invite-only pilot. See the [pilot runbook](./TEMPLE_SHARE_PILOT.md) for the isolated setup and rehearsal. Activation and invitations are pending. Administrator membership requests and unread private chats show in-app alerts. Administrator SMS is deferred. The prototype currently shows incoming trade requests on site. The FamilySearch permission-request task is closed.

## Family Name Trade

**Proposed site description:** Exchange temple ordinance cards with another member. Help with one of their family names while they help with one of yours.

Members can offer family names and ordinance cards for work they need someone else to do, and find another member willing to exchange. For example, Sally needs help with ordinances for her male ancestors, and Mike needs help with ordinances for his female ancestors. They agree to exchange cards so each can help with the other's family work. The exchange is voluntary and assumes the existing Temple Share membership and private card protections.

The exchange workflow uses one PDF card per participant and the existing private PDF upload and download paths.

**Agreed private chat design.** A sharer and server will have one private on-site conversation after a claim or, for Family Name Trade, after both members agree to the exchange. Chat will work without sharing email addresses. Circle of Gratitude will be a thank-you option within the same conversation after reported completion. The connected prototype supports private conversations for claimed names and accepted trades.

**Circle of Gratitude in chat.** After reported completion, show a visible **Circle of Gratitude** button near the top of the conversation with the text “Send a private thank-you.” Either participant can use it to open a thank-you composer in the same thread.

## Working protocol
Use GitHub and Supabase directly where authorized. Inspect before changing. Prefer reproducible automated tests in isolated environment; never run destructive production tests. Document exact commits and database changes, test results and limitations. Ask owner only for genuine decisions or browser tests; batch browser instructions, verify exact labels and page, provide direct link, no repetitive Continue requests when work can proceed in the current run. Never infer service quality from subscription tier. Maintain a portable record independent of AI vendor.

## Transfer instructions
Connect this existing repository to the receiving coding agent (Claude Code, Codex, etc.) and authorize existing Supabase project separately through supported secure connection. Ask it to read this file and audit before modifying anything. Do not paste passwords, service-role keys, real cards or private database dumps into chats. Existing app/database stay in place. If migrating providers, export prior chats separately for historical reference; this handover is a reconstructed baseline, not a complete export. Owner retains control of accounts and approvals.

## Recovery checkpoint — 2026-11-28 (after handover)
- Fixed navigation PDF cleanup gap in connected-test.html: go(p) now clears temporary PDF links and increments ordinanceLoad before changing page, including Home and Settings. Commit 77999aa2d4aba4f458c71082187023ffbb554f42. Refetched blob db3a9aab8d8e12b32b77d17b7791125a1b994ee1 and confirmed exact change. Browser deployment and behavior remain unverified.
- Fresh live read-only Postgres catalog inspection: all eight public application tables have RLS enabled, no anon SELECT, no authenticated INSERT or DELETE. 32 configuration assertions passed; not behavioral tests. No database modifications.
- Next: active PDF authorization tests and browser regression; server PDF validation remains open. Do not treat earlier aggregate counts as cumulative evidence. No subscription upgrade required for these completed actions.

## Stage 11A.7 verification — 2026-11-29

- Confirmed the deployed connected-test.html matched GitHub blob `db3a9aab8d8e12b32b77d17b7791125a1b994ee1` byte for byte. The live Supabase `temple-cards` bucket is private, with a 5 MiB limit and an `application/pdf` allowlist.
- Used the existing fictional PDF fixture, starting with an available, unassigned ward card and a verified test volunteer in the same ward. Queried the fixture's Storage row under the anonymous role and authenticated claims for the test accounts. The contributor could read it. An anonymous visitor and an unassigned verified ward peer could not. The live public Storage endpoint also denied the anonymous request for the fixture.
- Ran the actual claim, completion, and return RPCs in rolled-back SQL transactions. The verified assignee gained Storage row access after claim. Revocation, approved return, and reported completion removed the assignee's access. Completion also removed the contributor's access. Verified the fixture and membership were restored after the tests.
- A still-verified assignee retained access while a requested return was on hold. This is observed behavior. Decide whether a hold should suspend further downloads by that assignee while the contributor retains access.
- Created one fictional single draft and one fictional batch draft in a rolled-back transaction. The single and batch publication RPCs rejected missing uploads with their expected errors. Both drafts remained unpublished before rollback. Verified that the drafts and batch were absent after rollback.
- Ran Chromium against the deployed HTML with simulated Supabase Auth and Storage responses. A downloaded one-page fictional PDF matched its input bytes and parsed successfully. Home, Settings, refresh, sign-out, and account switch removed the temporary link and revoked the object URL. A download finishing after navigation did not recreate the link. The earlier live 30-second expiry observation remains the evidence for expiry.
- Stage 11A.7 is still open. Complete the authenticated Storage API and signed-in browser checks, including upload type, size, overwrite and delete behavior. Live inspection confirms that publication checks Storage metadata, with server-side validation of PDF contents still pending. The browser regression above used simulated responses, and the database role checks evaluated Storage row visibility.

## PDF return and revocation workflow — 2026-11-29

- A volunteer who confirms the ordinance is incomplete can return their assigned PDF card immediately, including after their Temple Share membership is revoked. The same card returns under the original sharer with its original sharing scope. The former assignee loses download access. A revoked sharer's card remains suspended under the existing contributor protection.
- Revocation that removes eligibility automatically puts outstanding PDF assignments on hold. An assignee can still return a held card. New PDF downloads by the assignee stay blocked while the card is held, even after reinstatement.
- An authorized administrator can use Settings → Revoked assignments → Confirm incomplete and repost after manually checking the Church records. The action releases the hold and makes the original card available to eligible volunteers if the sharer has verified membership. Temple Share does not access the Church records. An administrator should leave a card on hold when the ordinance is complete or its status cannot be confirmed.
- Membership requests still require the existing administrator approval. The FamilySearch invitation return flow is unchanged.
- Supabase migration 20261129203336 was applied. All 21 checks passed against the live database in rolled-back SQL scenarios using the fictional PDF fixture. Four Chromium scenarios passed with simulated Supabase sign-in and responses. Live signed-in browser checks and server-side validation of PDF contents remain open.

## PDF upload and download verification — 2026-11-29

- The live database lists migrations 20261129205133 and 20261129205455 as applied. Ordinary clients are blocked from direct uploads and downloads in the private bucket. The Edge Function validates uploaded PDFs and checks the caller's current download eligibility before reading the file.
- Forty checks passed against the live APIs using isolated fictional accounts and cards. Coverage included upload authorization, wrong MIME, malformed and truncated files, a broken cross-reference table, missing-file publication denial, batch draft retry, overwrite and delete protections, signed URL denial, and exact download bytes. A verified assignee could download after claiming. Revocation blocked the same session, reinstatement preserved a hold, an explicit return removed the former assignee's access, a new claim restored it, and completion blocked both parties. The oversized live request timed out. Local runtime testing confirmed the 5 MiB rejection.
- Live Edge Function version 2 returns HTTP 502 when an authorized draft has no stored PDF. The connected test page needs HTTP 404 in that case to start the first upload or resume a partial batch. The proposed function maps the Storage SDK's raw missing-object response to HTTP 404. Nine local runtime checks with a simulated backend and three Chromium checks with simulated backend responses passed. Chromium verified rejected-file replacement with the original submission key, exact downloaded bytes, and temporary link removal on navigation.
- The automatic deployment review blocked the replacement Edge Function. Deploying the revised Edge Function and connected test page still requires authorization. After both are deployed, verify the public page and repeat the browser upload, replacement, publish and download flow with a real fictional test account before closing Stage 11A.7.

## Approved deployment and signed-in verification — 2026-11-29

- Deployed `upload-temple-card` version 3 with JWT verification enabled. Confirmed that the deployed function sources match the approved revision and that the public `connected-test.html` matches GitHub commit `16e5b2575f933ef268838ad81243d9fb055cec53`.
- Live API smoke tests confirmed HTTP 404 when an authorized draft has no PDF, HTTP 422 for malformed bytes, and an empty draft after rejection. The live request one byte over 5 MiB timed out again. The same code returned HTTP 413 in the isolated runtime test.
- Chromium used the published page and real Supabase sign-in with fictional accounts. The contributor replaced a rejected file in the same batch, published it, and saved the exact bytes. Home navigation removed the temporary link. The volunteer had no PDF download action before claiming, saved the same bytes after claiming, and returned the card from My Temple Service. The database showed the returned card was immediately available under the original sharer. The fictional browser-test card was withdrawn after verification.
- An immediate click on a card still displayed from the previous view was discarded during navigation. The signed-in volunteer download succeeded once My Temple Service rendered its refreshed card list. The live file-size boundary remains the open verification item from these checks.

## Stage 11A.8 concurrency and transaction verification — 2026-11-29

- Eight assertions passed with concurrent calls to the live APIs using a fictional ward, accounts and cards. Two simultaneous claims produced one assignment and only the winner could download the PDF. A return racing with a new claim left a consistent final state and blocked the former assignee. A claim racing with revocation left the revoked volunteer without PDF access.
- Concurrent batch preparation with the same submission key returned the same two drafts. Reusing the key with different entries was rejected. With one PDF missing, neither card became available. Retrying after the second upload and calling publish concurrently returned the same two available cards. The test restored the fictional volunteer's verified membership and withdrew the four published test cards.
- A rolled-back live database test verified that the 300th ordinance draft in 24 hours succeeded, the 301st was denied, and a two-draft batch submitted at 299 left neither a partial draft nor a batch record. The rollback left zero test rows. Live catalog inspection confirmed that the ordinance and gratitude limit triggers take transaction-level advisory locks keyed to each contributor or sender. Simultaneous requests at the quota boundary and the hourly gratitude boundary were not exercised in this run.
- The live upload one byte over 5 MiB timed out again over HTTP/2. The function log review did not show a corresponding HTTP 413. The isolated runtime remains the verified evidence of the size boundary.

## Circle of Gratitude limits and access — 2026-11-29

- The owner directed us to skip the live oversized-PDF check and continue. The 5 MiB enforcement remains in place. The live boundary is unverified, with an isolated runtime pass recorded above.
- A rolled-back live database test on a completed fictional card confirmed that one sender can send 100 messages in an hour and that the 101st is denied. The other participant could still send. Moving the first 100 test messages outside the hourly window allowed another message within the same 24-hour period.
- The contributor and assigned volunteer could read their message history. A pending nonparticipant could neither read nor send. After the scoped administrator revoked the volunteer's membership, the volunteer could still read the history of their own completed assignment, while sending was denied. This is existing behavior, with no policy decision implied by the test. The transaction rolled back the membership change and left zero test messages.

## Ward administrator scope and privacy — 2026-11-29

- Live database tests ran under the authenticated role with fictional account claims in a rolled-back transaction. Ordinary verified members could neither see the administrative membership directories or held-assignment list nor approve, revoke or reinstate membership or repost a held PDF card.
- A verified ward administrator could see their ward's pending and verified members, approve a request, revoke and reinstate a member, and see the revocation and resulting PDF hold. A same-stake ward in which the administrator had ordinary verified membership did not extend their administrative authority. Its directory records and held card were hidden, and attempts to approve, revoke or repost there were denied.
- Reposting in the authorized ward required explicit confirmation that the ordinance was incomplete. The repost preserved the original sharer and scope, cleared the assignment and hold, and made the card available. The test supplied a fictional confirmation and did not check Church records. A revoked ward admin lost directory access and could no longer revoke a member.
- The anonymous role had execute permission on none of the eight administrator functions checked. The rollback removed the temporary ward and restored the completed fictional card. The test covered ward administrator authorization in the database. Global administrator behavior and audit history were outside this run.

## Global administrator scope and audit history — 2026-11-29

- Live database tests granted a fictional account the global administrator role inside a rolled-back transaction. Without a verified membership, the account could see membership requests in multiple wards, approve other users, and revoke and reinstate a member outside its original stake. It could not approve its own request. Removing the role removed administrative access.
- The global administrator could see and repost a held PDF assignment outside its original stake after explicitly confirming the ordinance was incomplete. The repost preserved the original sharer and sharing scope. Administrative authority did not grant PDF download authorization or access to the participants' private gratitude messages.
- The rollback restored the completed fictional card, removed the test stake and message, and returned the project to its original one global administrator. The tests used the authenticated database role with fictional account claims.
- Audit gap confirmed. The available gateway logs showed requests to administrator endpoints. The inspected application schema has current state and timestamps, with no dedicated history recording the actor, action and affected record for membership approvals, revocations, reinstatements or held-card reposts. Supabase Auth audit logs are available for authentication events, and ordinary app roles do not have direct read grants on the Auth audit table. No audit history feature was added during verification.

## Private administrator audit migration — 2026-11-29

- Deployed `20261129233411_private_administrator_audit_history.sql` with owner approval. It records successful membership approvals, rejections, revocations, reinstatements and held-PDF reposts. Each entry contains an actor ID, timestamp, action, ward ID and target ID. History starts at deployment. The table is in `temple_private` with RLS enabled and direct privileges revoked from application roles. Database operators can query it through privileged database access.
- Eight checks passed on isolated PostgreSQL using the current function definitions and a minimal fictional schema. They verified the event fields, RPC grants and authorization, absence of entries for denied or duplicate requests, persistent state transitions, rollback, and atomic failure when the audit write is rejected.
- Live verification under the authenticated role produced exactly six expected entries covering all five action types and two wards. Denied actions produced no extra entries, and the rollback removed all test entries. Catalog checks confirmed RLS, zero direct audit table or sequence grants for application roles, and the original execute grants on all four admin functions. The Supabase security advisor reported no error-level findings and flagged the intentionally policy-free audit table as informational.

## Profile privacy, email consent and API exposure — 2026-11-29

- Rolled-back live tests with fictional accounts confirmed that signed-in users could read and edit their own profile. Other profiles and other users' membership rows were hidden. Editing a profile ID or changing membership directly was denied. Profile edits were limited to the display name and self-reported ward and stake. The rollback restored the profile and left no test ordinances.
- Tested the FamilySearch invitation workflow through its publication and claim functions. The contributor received the assigned volunteer's email only when consent was given. The unclaimed case, a claim without consent, the assigned volunteer, a pending nonparticipant, and a ward administrator all received no email from the contributor-only function. Revoking the volunteer's membership also ended disclosure. No email values were returned in the test output.
- All nine application tables inspected had RLS enabled. Anonymous users had no table-level SELECT grants. The only direct signed-in UPDATE grants were the three profile columns above. The live Data API denied an anonymous profile read and rejected `temple_private` as an unexposed schema. The public function inventory showed no anonymous execute permission. The advisor's 32 public SECURITY DEFINER findings identify functions callable by signed-in users and do not by themselves establish a permission bypass.
- The Supabase advisor reported no error-level findings. Leaked-password protection remains disabled. The project organization is on Supabase Free, and the native leaked-password check requires Pro or higher. No plan or live configuration change was made.

## Membership request safeguards and log sampling — 2026-11-29

- Rolled-back live checks confirmed that a valid request starts as pending and an invalid ward is rejected. A pending applicant could neither approve their own request nor publish or claim an ordinance. The database rejected another request for the same user and ward in each of the pending, verified, rejected and revoked states. Only the scoped administrator changed approval state. Rollback left no test wards or ordinances.
- A single applicant could request membership in two different wards. Each request remained pending for manual review. The request function has no application-level cap across different wards.
- Searched the preceding 24 hours of gateway, PostgREST, Postgres and Edge Function logs. The search of event messages and structured attributes found none of the selected fictional profile, gratitude or ordinance text markers, including the ordinance name used in the signed-in browser upload. This was a targeted sample, with no general claim that logs contain no personal data.

## Schema recovery rehearsal — 2026-11-29

- The four GitHub migrations matched the live Supabase migration history. The oldest migration could not start from an empty application schema because it expected the original tables and functions.
- Prepared a separate schema-only recovery snapshot through migration `20261129233411`. It recreates nine application tables, 40 functions, seven application triggers, ten row security policies, and associated constraints, indexes and grants. The recovery package was delivered to the owner with instructions for a fresh target. It contains no rows, credentials or PDFs.
- Replayed the snapshot in isolated PostgreSQL with minimal substitutes for managed Auth and Storage. The smoke tests verified profile creation and isolation, membership approval and audit writes, invitation claim and consent, gratitude, and PDF publication and claim-based authorization. No hosted project was restored in this rehearsal.
- The Supabase organization is on Free and does not have automatic daily backups. A separate protected backup and restore rehearsal are still needed for application rows, Auth accounts and Storage files. The underlying PDF files require separate backup even when database backups are available.

## Fictional data and PDF recovery rehearsal — 2026-11-29

- Rebuilt independent source and target PostgreSQL databases from the verified recovery snapshot. Each used minimal local substitutes for managed Auth and Storage. Populated the source with four fictional accounts, memberships, an invitation and gratitude message, audit history, and two PDF cards. Exported a data-only PostgreSQL dump and restored it into the clean target.
- Verified exact row equality across ten populated tables, including the fictional Auth rows, profile links, audit events and Storage metadata. All four Auth-to-profile links survived without duplicates. After restoring, a fresh session with row security enabled preserved claim-based PDF authorization and gratitude privacy. The next administrator action wrote a new audit ID and placed the assigned card on hold as expected.
- The database restore recreated two PDF metadata rows without restoring either PDF file. The missing-file check identified both. Restoring the files from a separate backup recovered both original SHA-256 hashes and both PDFs opened as one-page documents.
- The rehearsal used only fictional data and cleaned up its temporary backup files. No live customer data or passwords were copied. A hosted restore, real Supabase Auth sign-in after recovery, and managed Storage object recovery remain unverified. Use the supported Supabase database and Storage transfer processes to rehearse those on an isolated hosted target.

## Deployment verification and hosted recovery readiness — 2026-11-29

- The public connected test page matched the GitHub main branch's page blob `ebfb6ac0dfe04135863e1321a87f209e381ba1f3` byte for byte. The active Supabase PDF function was version 3, with JWT verification enabled and both deployed source files matching GitHub. The live database migration history still matched the four files in the repository.
- The Supabase connection listed only the live Temple Share project. A hosted rehearsal needs a separate Supabase project. The owner must choose the organization before that project can be provisioned and its cost confirmed. The hosted rehearsal is scoped to fictional accounts, rows and PDFs.

## Hosted recovery rehearsal — 2026-11-29

- Supabase quoted $0 per month and created the separate Free project Temple Share Recovery Rehearsal in the existing organization. Loaded the recovery snapshot into the clean hosted database, configured a private PDF bucket, and deployed the matching PDF Edge Function with JWT verification.
- Restored a data-only PostgreSQL dump from a local fictional source. It included four Auth users and identities, four profiles, membership records, a completed invitation with a gratitude message, audit history, and two PDF drafts. All four accounts authenticated with their original fictional passwords through managed Supabase Auth. The hosted Data API preserved profile and gratitude privacy.
- The restored drafts could not publish before PDF files were transferred separately. The original PDF bytes uploaded through the hosted Edge Function, and both downloads matched their source SHA-256 hashes. A volunteer gained access only after claiming. Revocation placed the card on hold and removed access. An authorized repost made it available again while the former assignee remained unable to download.
- The restored audit history accepted the next three events in sequence, covering revocation, reinstatement and repost. Both Supabase projects were healthy at the end. The rehearsal project remains separate and active with fictional data only. This tested PDF recovery from draft status and did not copy live records, sessions, accounts, or PDFs.

## Ordinance-list navigation fix — 2026-11-29

- Reproduced the previously observed stale-card click in Chromium by delaying the ordinance list response. The previous connected test page showed the outgoing card while the new view was loading.
- The connected page now clears the old cards and temporary PDF links before showing the new view, then displays loading or failure feedback. The existing refresh action retries a failed load.
- Published GitHub commit `00adcc45f4f3d5eb3f0bd5fcbaaf3ac921694068` and confirmed the served HTML matched its GitHub blob byte for byte. Four Chromium regression checks using simulated Supabase responses passed against the published source. They covered immediate removal of the old card and link, an in-flight download finishing after navigation, overlapping list requests and error recovery, and a successful PDF save after the new list loaded.

## Connected-page accessibility — 2026-11-29

- Improved contrast for the small gold headings on Home. Inline confirmations now have an accessible name, start with keyboard focus on Cancel, support Escape, and return focus to the initiating button when dismissed.
- Automated axe checks for WCAG 2.0 and 2.1 A/AA rules found zero violations in the five tested signed-in views at desktop and mobile widths using fictional responses. Keyboard tests verified Escape and Cancel focus restoration. The served page matched commit `84abde64bdf30abbfa2c9fe0e120cb03473569bf`, and the desktop accessibility and four PDF navigation checks passed again using the served HTML. Screen-reader usability was outside this pass.

## Assistive technology semantics — 2026-11-29

- The connected test page moves focus to the destination heading after navigation. A persistent polite live region exposes ordinance loading and completion. Errors use the existing global status region and the share form still displays contextual feedback visually.
- Chromium accessibility-tree checks with simulated Supabase responses verified the persistent loading and completion region, page heading focus, a single live load error, and the named confirmation with Cancel initially focused. The published page matched commit `f52e4bc4d164b4bd0a37f12db410add2d6b62880` and passed those checks and the mobile axe scan. The PDF navigation regression passed before publishing. Spoken output in a screen-reader application was not tested.

## Narrow-viewport keyboard verification — 2026-11-29

- Re-fetched the published connected test page and verified it matched GitHub. In Chromium with simulated Supabase responses, six signed-in views fit a 320 CSS-pixel viewport without horizontal scrolling and passed the selected axe accessibility rules.
- Keyboard-only checks verified visible focus through the service actions and Save PDF link, cancellation with Escape, and tab order through the share form and its conditional PDF file input. The workspace had no installed screen reader or speech engine. These checks provide browser evidence, with spoken output still unverified.

## Signed-out navigation and keyboard sign-in — 2026-11-29

- Choosing a protected view while signed out moves focus to Account access, describes the sign-in requirement, and remembers the destination. A successful sign-in opens the requested view and focuses its heading. Signing out resets navigation to Home.
- The account form now supports Enter from the email or password field. The browser checks required fields, and the submit button is disabled while sign-in is pending. A failed sign-in can be retried. A successful sign-in clears the password field.
- The public page matched commit `7c3ed18e86bc91388d74f2e77036ada103ae9ba7`. Browser checks with simulated Supabase responses verified signed-out guidance, keyboard sign-in and retry, focus, sign-out navigation, and the four PDF navigation regressions. The signed-out view passed the selected axe rules.

## Password recovery keyboard flow

- The password reset landing page and connected test page now focus the new-password field when a recovery session starts. Enter submits, the form enforces the existing 12-character minimum, and only one request can be pending. An error allows retry. Success clears the password field and returns focus to the page; sign-out also clears the recovery field.
- Both public pages matched commit `f514c34f7332226ea87613df04fe8f44652a8c1b`. Chromium tests against the published pages exercised recovery, failure and retry, duplicate submission prevention, successful update and sign-out during recovery. These tests used simulated Supabase responses. They did not send a live password reset email.

## Expired and invalid authentication links

- Both test pages now explain expired or invalid email links and tell users resetting a password to request a new email. Signed-out keyboard focus moves to the notice, followed by Account access. The notice uses fixed text. Valid callbacks continue through Supabase Auth.
- The two public pages and their shared feedback script matched commit `c3302cabce7d300ec4f04912a073a9a516a64ffd`. Chromium checks on the published files covered expired fragments, invalid query callbacks, normal navigation, valid recovery callbacks, and PDF navigation. A separate test with the current Supabase JavaScript SDK confirmed that a simulated expired callback leaves Account access usable. No reset email was sent.

## Password reset request feedback

- Both test pages validate the email address before asking Supabase to send a reset link. The button is disabled while the request is pending. Rate limits and service failures have retry guidance, and the success message does not say whether an account exists.
- The two published pages and the shared script matched commit `cab8193459663f477c54bc438974b6d1d979a547`. Browser checks on both pages passed for input validation, keyboard use, redirect destination, prevention of duplicate submissions, rate limits, generic failures, and retries. These checks used simulated responses.
- On 2026-11-30, the hosted Auth endpoint accepted one authorized reset request for a fictional account. The owner received the email, opened the link, and showed the connected prototype’s Reset password form with focus in the new-password field. The check ended at the form, before password submission.
- In the isolated hosted rehearsal, a disposable account signed in, changed its password through the hosted Auth user-update endpoint used by the form, and signed in again with the new password. A fresh sign-in with the previous password was rejected. Cleanup verified zero corresponding users, profiles, or sessions. This rehearsal used an ordinary signed-in session.

## Contributor restoration on the connected page

- The current connected page regains the existing Restore Sharing function for a contributor's unassigned, suspended listing once the contributor's membership in that exact ward is verified again. The page displays the suspension and requires explicit confirmation. The older integrated preview now links to the connected page for PDF work because its direct Storage calls no longer work.
- The live database test with a fictional FamilySearch listing confirmed that a revoked contributor could not restore it, reinstatement alone did not make the listing visible to volunteers, and explicit restoration did. The test rolled back all changes. On published commit `2eccd97d16573577e9cb8f6824c525183705dd88`, the two served pages matched GitHub and Chromium with simulated responses verified the reinstatement gate, cancellation, confirmation, refreshed availability and four PDF navigation regressions.

## Legacy preview PDF handoff

- The older integrated preview now links to the current connected test page for PDF sharing, assigned cards, and administrator review. Removed its obsolete direct PDF Storage calls and upload and download controls. FamilySearch invitations still use the existing review and publication flow on the older preview.
- The published preview matched commit `ee31ed5e1b47887db4a162ad5df3f305666e5822`. Chromium tests with simulated Supabase responses confirmed the PDF handoff for contributors, assignees, and administrators, and verified that claimable FamilySearch invitations remain visible and the review flow submits a two-name invitation batch. The connected page returned HTTP 200.

## Connected serve filters

- The current I'd Like to Serve page filters already visible opportunities by ordinance type and fictional name. The two filters combine without additional database requests, show when there are no matches, persist across refresh and navigation within the session, and reset on account change or sign-out.
- The published connected page matched commit `4665727acbb2ed39591e18288a99b83f921a1f45`. Chromium checks with simulated Supabase responses passed for combined filtering, in-session retention, sign-out reset, and the PDF navigation regression. Six views also passed a local 320-pixel layout and axe scan.

## Duplicate names in connected batch review

- Batch review now warns when a saved name repeats for the same ordinance type, including across groups and with different capitalization. The warning updates when entries change. Contributors can still confirm publication with all entries intact.
- The published HTML matched commit `e593873588bb9f99fb8541317042881f05bf375f`. Chromium tests with simulated Supabase responses verified matching and distinct types, removal, duplicate entries inside one group, and successful submission of all confirmed entries. The Serve filter checks also passed on the served HTML.

## Batch retry across views

- A failed publication keeps the same draft batch and submission key when a contributor leaves Share and returns in the same signed-in tab. While a publication request is pending, the page asks the contributor to wait before navigating. A failed list refresh after confirmed publication no longer marks the batch as unconfirmed.
- The published HTML matched commit `b31120e22524cf93e3906509a430da46d1a36e80`. Chromium with simulated Supabase responses confirmed unchanged retry payloads after navigation, preservation of publication success after a failed list refresh, and replacement of a rejected PDF after leaving and returning. The duplicate-warning regression passed again.

## Batch isolation across account changes

- The current page clears the batch, selected files, pending confirmation, and submission key when a user signs out or switches accounts. Delayed results from the previous batch cannot change the new account's batch, or start more PDF requests after the account changes. An action already sent to Supabase may still complete under the original session. Ordinary same-session navigation still preserves a batch for retries.
- The published HTML matched commit `073d5f9d0212b71f591f6503311a7124b6d78306`. Chromium tests with simulated Supabase responses verified a direct account switch while publication was pending, sign-out and sign-in to the same account while PDF preparation was pending, and the existing retry and replacement flows.

## Settings isolation across account changes

- Profile fields, membership lists and ward selectors now clear at the same account boundary as the batch. The save button waits for the current profile. Responses from a previous session cannot populate profile fields, membership lists or status feedback from a pending profile save.
- The published HTML matched commit `42540c0f7a782589c0050dc7a0b73624b7060067`. Chromium checks with simulated Supabase responses verified a direct account switch with a delayed membership response and sign-out followed by sign-in to the same account with a delayed profile response. The account and batch isolation regressions passed on the served HTML.

## Hosted browser regression and manual refresh

- Ran the current connected browser page against the isolated hosted Supabase rehearsal project by substituting only its project URL and publishable key. Real hosted responses verified keyboard sign-in, private profile save, PDF publication, name filtering, claim, exact byte download, return, and withdrawal. Signing out and signing in as a fictional nonmember cleared the previous profile and unsent batch. No main-project records were used.
- The first run exposed a refresh race in which an outdated card action could open a confirmation that disappeared when the refresh finished. Manual refresh now clears the outdated rows immediately and shows the existing loading state. The hosted browser flow passed after the fix, and both fictional test listings were withdrawn.
- The public connected page matched commit `7813bec675761836999a91a2666482a1b4fe2cf3`. Its Chromium test with delayed simulated responses verified that manual refresh hides outdated actions until the list is ready, while PDF link cleanup and save checks still pass.

## Hosted browser verification of manual invitations

- Ran the published connected-page source against the isolated hosted Supabase rehearsal project with fictional accounts. Published two FamilySearch invitation opportunities as one batch. The volunteer claimed one with optional email consent and one without it. Only the consented claim revealed an email to its contributor.
- The browser hid completion before acceptance. The contributor marked the simulated invitation sent, the volunteer marked it accepted and reported completion, and both could read the private gratitude message. A fictional nonmember saw neither test listing nor message.
- The second claim went through request return and contributor approval, then the contributor withdrew it. Verified one reported-complete test listing, one withdrawn listing, and zero open test invitations. The browser used real Supabase responses, and the test took no action on FamilySearch or sent an external invitation.

## Hosted ward administrator browser verification

- A fictional ward admin revoked a volunteer with a claimed PDF. The same signed-in volunteer session received HTTP 403 for a new download, and My Temple Service hid the card name and download action while offering the held-card return action.
- Canceling the admin confirmation kept the hold. Confirming the fictional review reposted the card under its original sharer. The former assignee remained blocked after reinstatement until a new claim. The contributor withdrew the test card and the audit table showed one correctly attributed revocation, repost and reinstatement in order.
- The first run reproduced outdated membership controls being replaced during an administrator confirmation. Settings now clears those controls while refreshing and ignores out-of-date membership responses. The full workflow passed on the isolated hosted rehearsal project after the fix. The public page matched commit `767d72267ed519971ea80354fb7ae12c83ba7e27` and passed browser regression checks with simulated responses. No main-project data or Church records were used.

## Ward and stake visibility and claim verification

- Ran live database tests under the authenticated role using a fictional PDF card. Ward-only sharing let a verified volunteer in the same ward see and claim the card. A verified volunteer from a different ward in the same stake and a verified volunteer from another stake could neither see nor claim it.
- Stake-wide sharing extended visibility and claim eligibility to the verified volunteer in a different ward of the same stake. Verified membership in a different stake still gave no access. In both sharing modes, the PDF download authorization became available only after a valid claim and ended on return.
- For the stake-wide assignment, revoking one in-scope membership preserved the assignment and download authorization while another verified membership in the same stake remained. Revoking the last in-scope membership put the assignment on hold and blocked downloads. The revoked volunteer could return it, which restored the original sharer's stake-wide listing. The transaction rolled back and restored the original fictional fixture with no test wards left.

## Stake-wide invitation consent

- Rolled-back live tests used a fictional volunteer in another ward of the same stake. The volunteer could claim a stake-wide invitation and opt in or out of email sharing. The sharer received the email only for the consented claim. A ward admin did not gain email access through that role.
- A verified volunteer from another stake could neither see nor claim the invitations. Revoking the assigned volunteer's final in-scope membership ended the sharer's email access. Rollback left no test wards or invitations.

## Hosted membership approval browser verification

- Ran the published connected-page source against the isolated hosted rehearsal project. A fictional applicant requested a ward membership and saw it as pending. The applicant could neither claim an opportunity nor select a verified publishing ward or see the administrator's pending list. The same ward could not be selected for a duplicate request.
- A fictional ward administrator approved the application. The same browser session then showed the verified membership, eligible claim actions and the verified publishing ward. Revocation removed the claim actions again in that session. The audit history recorded the approval and revocation in order with the correct actor and membership. The fictional membership was left revoked.

## Published prototype regression checkpoint

- Fetched the published connected page, authentication page, older preview and shared auth feedback script. All four matched GitHub byte for byte. The live database still reported the four documented migrations, and the PDF Edge Function remained active with JWT verification.
- Ran 18 Chromium test runs against the published source with simulated Supabase responses. All passed. Coverage included account and batch isolation, sign-in and recovery screens, legacy preview links, restore sharing, batch retry and duplicate warnings, filters, PDF navigation and refresh, keyboard focus, accessibility-tree announcements and six narrow-layout axe checks.
- The prior isolated hosted browser rehearsals covered real Supabase sign-in, membership approval and revocation, PDF publication and return, FamilySearch invitation consent and completion, and the private audit trail. Actual password reset email delivery and spoken output from a screen reader remain unverified. The live oversized upload test was deferred at the owner's direction. The new chat and Family Name Trade designs remain separate from the tested prototype.

## PDF card submission limit and Sharer notice

- A single submission accepts up to 12 PDF cards, one name and one PDF per entry. A Sharer can submit additional batches within the existing daily limit. FamilySearch invitation batches retain their 100-name limit.
- Both submission pages ask the Sharer to verify on FamilySearch that each ordinance is incomplete, that the Sharer holds the reservation, and that others cannot reserve it online.
- The browser and database enforce the PDF cap. Retrying a previously prepared larger PDF batch with the same key and payload returns its original draft IDs. Local browser and database tests covered the cap and retry behavior. Rolled-back tests in the rehearsal and primary databases confirmed that 12 PDF cards succeeded, a 13th was rejected without partial records, a second PDF batch succeeded, and 13 invitation entries were accepted.

## Hosted quota concurrency verification

- On the isolated hosted rehearsal site, a fictional Sharer signed in through managed Auth and sent two concurrent two-card PDF batch requests at 298 ordinance records in 24 hours. The database observed both API requests waiting on the same quota lock. One batch succeeded and brought the count to 300. The other hit the daily limit and left no drafts or batch record.
- In the same rehearsal, two concurrent Circle of Gratitude requests reached the quota lock with 99 messages in the previous hour. One succeeded and the other hit the hourly limit. The final count was 100 in the hour and 250 in the day, confirming that older messages did not count against the hourly limit.
- Removed the fictional accounts, sessions, ward, memberships, drafts, batch record and gratitude messages. The cleanup check found zero test records. The public prototype was unchanged.

## Private chat for claimed names

- Both participants can open Private chat from My Shared Names or My Temple Service after a claim, independent of FamilySearch email consent. Each new assignment gets a new conversation. An unrelated ward admin cannot read it, and a returned or re-claimed name does not expose its prior chat to the next Server.
- Once completion is reported, the conversation offers a visible Circle of Gratitude button for sending a private thank-you. Previous gratitude messages remain visible to the participants. If a participant loses the required verified membership, the conversation stops accepting messages and completed assignments retain read-only access to past gratitude.
- Verified hosted browser exchanges in both directions before simulated invitation acceptance with email consent off, and checked both participants’ completed thank-you view and badge count. Rolled-back database tests covered the active PDF assignment, participant-only access, reassignment, stale sends, revocation, historical gratitude and all three levels. The browser also passed the 12-card submission regression.
- The rehearsal security advisor reported no error-level findings. Its notices identified the private table that has row-level security with no direct-access policies and the two authenticated chat functions. Tests verified that anonymous callers lack function access and authenticated callers lack direct access to the private table.

## Circle of Gratitude simplification

- The owner clarified that Star, Moon and Sun were intended as badges for members based on thank-yous received. The owner chose to set aside badges. The composer now accepts a plain thank-you, and the thread displays the message with its Circle of Gratitude label. Earlier thank-you text remains readable.
- Browser checks confirmed that regular chat works before completion and that the Circle of Gratitude button opens a plain message field after completion. Database checks confirmed that new and cached clients can send a plain thank-you, earlier messages remain readable, and participant and completion checks still apply.

## Family Name Trade implementation and verification

- Verified members can post one fictional PDF per offer and request a reciprocal exchange for a card of the opposite gender within both offers’ approved ward or stake scopes. Browsing shows ordinance type and card gender. Family names and PDFs are available to the other member only after acceptance. Requests can be declined or canceled, and offers can be withdrawn. A returned PDF goes back to its original trade channel.
- Acceptance assigns both cards in one transaction. Participants can save their assigned PDF or report completion under My Temple Service. Family Name Trade shows one private chat for both participants without email disclosure. Circle of Gratitude opens after both report completion.
- A real hosted browser rehearsal verified both fictional PDF uploads, HTTP 403 for the other member’s download before acceptance, exact-byte downloads on both sides after acceptance, the shared chat, and a private thank-you after both completions. The two completed fictional cards remain in the isolated rehearsal project. The test accounts were disabled and their sessions removed.
- Rolled-back database tests covered draft and proposal retries, missing PDFs, attempts to publish or claim trade offers through the ordinary workflow, opposite-gender matching, participant-only access, ward and stake boundaries, permission grants, revocation before acceptance, decline and return. The ordinary private chat and plain thank-you browser regression also passed.

## Hosted Family Name Trade concurrency verification

- Two fictional verified members submitted live API requests for the same offer in the isolated rehearsal project. PostgreSQL observed both requests waiting on that offer before releasing the lock. Only one pending exchange was created. The other request reported that the offer was no longer available. The successful request retried with its original exchange ID. A pending exchange gave no access to the other card or private chat.
- Canceling the first request let the second member request the offer. Withdrawing the offer canceled that pending exchange, and neither member gained card access. All three fictional accounts, sessions, trade offers and exchange records were removed. The cleanup query found zero records for this run.

## Accepted trade revocation and recovery verification

- A rolled-back test in the isolated hosted rehearsal database used two accepted fictional trades. A ward administrator revoked one participant. Both pairs of PDFs went on hold, neither participant could download the other member’s PDF or open their trade chat, and the revoked participant could still return the cards they held without seeing the family names.
- A voluntary return reopened one card in Family Name Trade under its verified Sharer. The ward administrator reposted the other held card after supplying the simulated incomplete-status confirmation. A non-admin and an admin without that confirmation were denied. An admin could not repost a card on behalf of a revoked Sharer.
- Reinstatement let the returned card’s Sharer restore their offer, while the old exchange and the former download access stayed closed. All released cards stayed in the trade channel. The audit history recorded revocation, repost and reinstatement in order. The fixture used storage metadata inside the rollback for access checks. No PDF files were uploaded, and no fictional ward remained.

## Family Name Trade refresh and browser regression

- Reproduced a stale Accept trade button while the Family Name Trade list was refreshing. Entering or manually refreshing the trade view now removes outdated offers and requests immediately and disables posting while it checks the verified ward. If refreshes overlap, only the latest response updates the list or enables posting.
- The focused Chromium regression failed before the fix and passed after it, including an older response arriving after a newer response removed eligibility. The broader 22-run browser pass covered account navigation and recovery, settings and batch isolation, PDF publication and download, Serve filters, the legacy preview, chat and Circle of Gratitude, and Family Name Trade at 320 pixels. Browser responses used fictional fixtures. The trade screen had no violations in the selected axe checks.

## Chat continuity during same-account session updates

- A same-account token refresh or repeated sign-in notification previously refreshed the current view and discarded unsent chat text. These notifications now update the current account record while keeping the open conversation, unsent text and keyboard focus. Real sign-out, account changes and password recovery retain their existing handling.
- Browsers still revoke prepared PDF links for these notifications, and a PDF request started before the notification cannot create a new link afterward. An ongoing assignments list request can finish normally.
- The focused browser test failed before the fix and passed after it for ordinary claims and Family Name Trade. A separate browser test verified link revocation, interrupted downloads and a successful fresh download with the original bytes. Eight further checks passed for sign-in and recovery, account isolation, navigation, trade refresh and Circle of Gratitude.

## Incoming Family Name Trade requests in navigation

- The Family Name Trade navigation item displays the number of actionable incoming requests for the current signed-in member. It checks on sign-in, when the page becomes visible, and every 30 seconds while visible. The trade list also updates the count after a recipient acts. The count is local to Temple Share and includes no names or card details.
- Rolled-back hosted database tests in rehearsal and on the connected prototype verified recipient-only counts, exclusion of ineligible requests, and clearing on acceptance, cancellation and decline. A browser test verified the indicator, screen-reader label, refresh from another view, and clearing on sign-out or account switch, including ignoring a delayed response from the former account.

## Review incoming trade requests

- Family Name Trade offers a Review incoming requests shortcut when the signed-in member has a request they can accept. The shortcut refreshes the list and focuses the Trade requests and exchanges heading. Actionable incoming requests appear before past exchanges. The shortcut disappears when the last actionable request is resolved.
- A simulated mobile browser flow verified keyboard activation, focus and scroll position, priority ordering, and disappearance after acceptance. No database change was needed.

## Open the assigned PDF from a trade

- An accepted trade displays Open assigned PDF card while the signed-in member has a downloadable assignment from that exchange. The shortcut opens My Temple Service and focuses that exact card. Downloading still uses the existing private PDF action. A stale shortcut shows an unavailability notice if the assignment disappears before the service view loads.
- Rolled-back database tests verified the identifiers for both participants and blocked identifiers for pending, held, completed and returned cards, as well as for unrelated members. Browser tests verified keyboard navigation to the exact assignment with duplicate names, the existing PDF download, and a safe fallback when the assignment was withdrawn from the visible list.

## Membership gate after the trade navigation updates

- Rolled-back tests in the isolated rehearsal database and connected prototype verified all six trade RPC grants and no direct member access to the private offer and exchange tables. A fictional applicant set their profile's ward name and requested membership. They could neither browse or create offers nor approve their own membership. An administrator from another ward in the same stake was also denied.
- Approval by the correct ward administrator enabled browsing and creating an offer. Browsing and pending requests hid the other family name and denied the card and chat. Acceptance gave the participants access to their assigned card and chat. An unrelated verified member could see neither.
- Revocation removed the PDF shortcut, download authorization and open chat for both sides of the held trade. The former assignee could still see the return action without the other member's family name. Both transactions rolled back, with zero fictional test wards remaining. No application changes were needed.

## Hosted trade membership API rehearsal

- Exercised the isolated rehearsal site's Auth, Data API and PDF Edge Function over HTTP with dedicated fictional accounts. Signed-out requests were denied for trade listings, incoming counts, chat, offer creation, the private offers table and PDFs.
- A signed-in applicant updated their profile's ward text and requested membership. Their original session could see neither the trade offer nor the protected family name, could not create an offer, and received HTTP 403 for the PDF. The applicant and an administrator from another ward in the same stake could not approve the request.
- Approval by the requested ward's administrator made only the offer's public trade details visible and allowed draft creation. Name and PDF access remained blocked without a mutually accepted trade. The draft could not post without a verified upload. Revocation removed browsing and creation access in the same session.
- Confirmed the ordered approval and revocation audit events, then removed the fictional accounts, sessions, draft, offer, memberships, wards and audit rows. The cleanup query found zero fixture records. No files were uploaded and the connected prototype was untouched.

## Recovery rehearsal through Family Name Trade

- The connected prototype's ten installed migration versions match GitHub. For a clean application schema, start with the previously supplied schema-only snapshot `20261129_application_schema.sql` through `20261129233411`. Then apply the six later files from [supabase/migrations](./supabase/migrations) in order, from `20261130020349_limit_pdf_card_submissions.sql` through `20261130033044_family_trade_assigned_card.sql`. The snapshot already includes the first four migrations.
- Rebuilt independent local PostgreSQL source and target databases using that exact sequence and fictional data. A data-only backup and restore matched rows across 14 tables, including ordinary chat, trade exchanges, and gratitude. Verified that application triggers were enabled after the data import. Both participants retained their exact assigned card references. An unrelated verified member could read neither chat nor gain PDF authorization. Completed cards retained their thank-you history and stayed unavailable to download.
- Restored the four fictional PDF files separately from the database. All four matched their original SHA-256 hashes and opened. This rehearsal used local substitutes for managed Auth and Storage. No hosted database was restored and no live records or PDFs were copied.

- Packaged the verified schema-only sequence for the owner as `Temple-Share-Schema-Recovery.zip`. The archive includes a single-transaction restore entry point, checksums, and setup instructions. Replayed the extracted SQL on a clean local target and verified that a second run stops before modifying an existing Temple Share schema.

## Hosted recovery configuration cross-check

- The connected prototype and rehearsal projects both have a private `temple-cards` bucket configured for PDF files up to 5,242,880 bytes. Both have Storage row security enabled, restrictive policies that reserve uploading and downloading for the server path, and no object update or delete policies. Both have the application profile trigger enabled on managed Auth users.
- The two hosted copies of `upload-temple-card` are active, have JWT verification enabled, and match GitHub byte for byte for `index.ts` and `pdf.ts`. The download-authorization function is invoker-scoped and callable only by the signed-in app role among ordinary app roles. Signed-in members have no direct read grant on the private chat and trade tables.
- With a publishable key and no login session, both hosted projects returned HTTP 401 for the PDF Edge request and for the download-authorization RPC. The check used a fictional identifier and read configuration only. It did not transfer files, run a hosted restore, or change either project.

## Repeatable Family Name Trade privacy check

- Run the [trade privacy check](./scripts/check-family-trade-privacy.sql) against a rehearsal database with the current schema and a privileged connection.

  ```sh
  psql "$TEMPLE_REHEARSAL_DATABASE_URL" -X -v ON_ERROR_STOP=1 -f scripts/check-family-trade-privacy.sql
  ```

- The check creates disposable fictional rows in a transaction, then exercises the ordinary member and ward administrator roles. It checks the membership gate, trade visibility, reciprocal assignment, private chat, revocation and return to the trade channel. The transaction rolls back after the check. Storage metadata is simulated, so this script does not exercise file transfer.
- The script passed on the hosted rehearsal project and a clean local database rebuilt from the recovery package. Both runs left no fixture records. A separate disposable local run confirmed that granting anonymous access to the trade listing causes the script to fail.

## Repeatable Share and Serve privacy check

- Run the [Share and Serve privacy check](./scripts/check-share-serve-privacy.sql) against a rehearsal database with the current schema and a privileged connection.

  ```sh
  psql "$TEMPLE_REHEARSAL_DATABASE_URL" -X -v ON_ERROR_STOP=1 -f scripts/check-share-serve-privacy.sql
  ```

- The check covers optional email sharing, private chat before invitation acceptance, completion and Circle of Gratitude gates, fresh chat and consent after a return and new claim, stale send denial, and read-only thank-yous after revocation. It tests that a nonparticipant ward administrator cannot read the email, chat or thank-you. The check uses fictional records and rolls them back. No messages or invitations are sent outside the database.
- The check passed on the hosted rehearsal project and a clean local restore, with no fixture records left. A disposable local test confirmed that the check fails when an otherwise valid consented email is missing.

## Repeatable PDF card authorization check

- Run the [PDF card authorization check](./scripts/check-pdf-card-authorization.sql) against a rehearsal database with the current schema and a privileged connection.

  ```sh
  psql "$TEMPLE_REHEARSAL_DATABASE_URL" -X -v ON_ERROR_STOP=1 -f scripts/check-pdf-card-authorization.sql
  ```

- The check covers publication without an upload, direct Storage restrictions, access before and after a claim, unauthorized administrator or member downloads, revocation, the administrator confirmation requirement for reposting, reinstatement, voluntary return, and completion. It uses fictional Storage metadata and rolls back each test run. Physical PDF upload and download are covered by the separate hosted rehearsals.
- The check passed on the hosted rehearsal database and a clean local restore. A disposable local test confirmed it catches a missing restrictive Storage read policy.

## Independent member-to-member sharing

- The owner chose to close the FamilySearch permission-request task. The product approach is voluntary sharing between registered members through Temple Share’s own accounts and private storage. The site has no technical connection to FamilySearch. Members are responsible for the cards they choose to submit, including the existing checks for incomplete ordinances and current reservations.
- FamilySearch documents handing a printed card to someone and sharing a reservation through its own tools. Its Terms of Use address posting site content elsewhere in general terms. Ownership of downloaded ordinance-card PDFs and applicability of those terms to private hosting by Temple Share remain independently unverified. [FamilySearch sharing comparison](https://articles.familysearch.org/hc/en-us/articles/41444330740379-How-does-sharing-with-a-family-group-compare-to-other-ways-of-sharing-ordinances) · [FamilySearch Terms of Use](https://www.familysearch.org/en/legal/terms)
- Testing continues with fictional cards. The documentation update leaves the live prototype and its ward verification, claim and PDF access controls in their existing configuration.

## Member-facing sharing guidance

- Account access on both prototype pages now identifies the sign-in as a Temple Share account and describes the site as independent of FamilySearch. The Share and Family Name Trade forms say that members choose what they share and are responsible for the names and cards they submit. The existing ordinance and reservation checks remain in the form copy.
- Browser regression checks covered the sign-in notice, the Share and trade notices, mobile accessibility, the 12-card boundary, trade navigation, and the older invitation preview.

## Home guide for first-time testers

- The Home page includes a collapsible How to use Temple Share guide that is available before sign-in. It covers verification, sharing, finding an assignment, trading, chat and returns, and reporting completion with Circle of Gratitude. Instructions use the current control labels.
- A signed-out Chromium test at 320 pixels opened and closed the disclosure with the keyboard, verified the six workflows, and passed the selected accessibility checks. Sign-in, Share and the trade browser checks also passed.

## Ward verification guidance in the member workflows

- Share, Serve, and Family Name Trade show account-specific guidance when the member has no verified ward. The notice identifies pending approval, revocation, or the need for a membership request. Its shortcut focuses Ward membership in Settings.
- Opening or refreshing these views checks current membership. Share preserves a valid selected ward and adds newly verified wards to the publishing selector. Supabase continues to enforce all existing permissions.
- Browser checks covered all three states, the Settings shortcut and keyboard focus, a simulated approval followed by refresh, and the 320-pixel layout. Settings and batch account isolation, the 12-card submission boundary, and incoming trade navigation also passed.

## Hosted browser check of the ward verification notices

- Used the published browser assets from `dea261794d167331da0da9f7d02ff920dacd2f76` and pointed the app at the isolated hosted rehearsal project. The fictional applicant signed in, saw the missing-membership notice in Share, followed the shortcut to Ward membership, and requested verification. The pending notice appeared in Share, Serve, and Trade.
- A fictional ward administrator approved the request in a separate browser session. Refreshing Trade in the applicant's original session showed the eligible offer and enabled posting. Serve showed the Claim action, and Share selected the verified ward. Revocation removed those options and restored the revoked notice. Only the initial sign-in for each account was required.
- Verified the approval and revocation audit events and removed all fictional fixture rows and sessions. The cleanup query found zero records. No files were uploaded, and the connected prototype was untouched.

## Fictional-card prototype release regression

- Verified all four published browser assets against GitHub and ran 29 browser cases against the published source. They passed for account access and reset screens, membership guidance, batch submission and retry, PDF navigation, ordinary and trade chats, trade requests and assigned cards, keyboard focus, and narrow layouts. These browser runs used simulated service responses. The latest member approval and revocation flow also passed separately in signed-in sessions against hosted rehearsal.
- Ran the four repository checks together on both the prototype database and the isolated rehearsal database. PDF authorization, Share and Serve privacy, Family Name Trade privacy, and the 72-hour cutoff passed. Their transactions left zero fictional test stakes.
- Run these four files against the rehearsal database with failure on the first error. Each script rolls back independently.

  ```sh
  psql "$TEMPLE_REHEARSAL_DATABASE_URL" -X -v ON_ERROR_STOP=1 \
    -f scripts/check-pdf-card-authorization.sql \
    -f scripts/check-share-serve-privacy.sql \
    -f scripts/check-family-trade-privacy.sql \
    -f scripts/check-pdf-retention.sql
  ```

## Hosted PDF retention after lifecycle changes

- A rolled-back rehearsal confirmed that returning an ordinary claimed card preserves its private Storage object so the card can be shared again. Completion and withdrawal block further member downloads while keeping the object. A separate read-only check found matching Storage objects for two completed and two withdrawn fictional PDFs uploaded in earlier hosted tests.
- At this checkpoint, the application had no automatic PDF deletion routine. Active and returned cards use their original stored PDFs. Previously downloaded copies are handled by the member who saved them.
- No files or application rows were deleted in this review. The rollback left zero temporary test stakes.

## Read-only PDF retention inventory

- The [PDF inventory report](./scripts/report-pdf-retention.sql) groups stored objects by their current lifecycle. It reports counts, known bytes, missing sizes, and oldest and newest upload times. Held cards, paused sharing, and posted trade offers are reported separately from ordinary drafts and terminal states. The output contains no names or object paths. The script uses a read-only transaction and does not select files for deletion.
- The report ran successfully against both hosted databases. A clean local restore with fictional objects verified the nine expected lifecycle categories, unknown sizes, upload ages, and exclusion of other buckets. Retention settings and stored files were left unchanged.

  ```sh
  psql "$TEMPLE_REHEARSAL_DATABASE_URL" -X -v ON_ERROR_STOP=1 -f scripts/report-pdf-retention.sql
  ```

- The inventory also summarizes the recorded closure times and counts terminal PDFs at least 30 or 90 days past closure. Completed cards use `completed_at`. Withdrawn cards use `updated_at`, which the withdrawal operation sets, because there is no dedicated withdrawal timestamp. Missing dates are counted separately and excluded from the age totals.
- Verified the age calculations in a clean local restore and ran the read-only report on both hosted projects. All completed and withdrawn objects had recorded closure dates and none had reached either age marker. The markers were planning figures before the owner selected a three-day retention period.

## Three-day retention for completed and withdrawn PDFs

- Completed and withdrawn PDF files become eligible for permanent deletion 72 hours after closure. Completion uses its recorded completion time. Withdrawals now record a dedicated timestamp, and existing withdrawals were backfilled from the last update recorded by the withdrawal flow. Active, held, returned, draft and unlinked files are excluded. Files with unknown closure dates are excluded. Ordinance records and copies already saved by members are separate from the stored PDFs.
- The `temple-pdf-retention` job checks every 15 minutes and invokes `expire-temple-pdfs` only when files are due. A short-lived signature generated using a per-project Vault secret restricts the cleanup endpoint. The function removes eligible files through the Storage API in batches of up to 100. A later check retries files still present after an error.
- The hosted rehearsal uploaded eight fictional files. Its scheduled test deleted only the two at least 72 hours past closure. It preserved the recent, active, held, returned and undated fixtures. An ordinary signed-in account received HTTP 401 when it tried to invoke cleanup. The temporary job and test fixtures were removed. The prototype’s first run deleted three eligible files and retained the exact remaining set.
- On a new recovery target, apply migration `20261130200942_three_day_pdf_retention.sql` after the previously packaged schema sequence. Deploy `expire-temple-pdfs` using its checked-in configuration. As the database operator, call `select temple_private.schedule_pdf_retention('<project reference>');` to enable the job for that target. Verify the schedule in `cron.job` and the actual HTTP result in `net._http_response`. The migration generates a new signing secret in each project.

- Share and Family Name Trade explain the three-day PDF retention period beside their PDF submission controls. The posted trade PDF field associates the notice with the input for assistive technology.
- A follow-up check of the live schedule showed four successful runs, zero failures and zero PDFs due for deletion. The scheduled database check skips the HTTP call when no files qualify.

## Retention scheduler health

- Run the [scheduler health report](./scripts/report-pdf-retention-health.sql) with a privileged connection. It reports whether the job is active, successful and failed database checks in the past 24 hours, and how many PDFs are due in the next cleanup batch (up to 100). The [inventory report](./scripts/report-pdf-retention.sql) gives the full due counts by lifecycle. Both reports are read-only and return aggregate information.
- Both hosted projects showed an active 15-minute schedule, five successful checks and zero failures in the preceding 24 hours, and zero files due. This confirms the database check ran. When files are due, use the corresponding HTTP response or function logs to verify removal, as in the earlier hosted rehearsal.

## Repeatable PDF retention cutoff check

- Run the [retention cutoff check](./scripts/check-pdf-retention.sql) against a rehearsal database with the retention migration installed and a privileged connection.

  ```sh
  psql "$TEMPLE_REHEARSAL_DATABASE_URL" -X -v ON_ERROR_STOP=1 -f scripts/check-pdf-retention.sql
  ```

- The check verifies inclusion at exactly 72 hours and exclusion one second before it. It also verifies that active, held, returned, draft, undated, and unlinked files stay out of the deletion list. The withdrawal timestamp remains the basis for eligibility after unrelated updates. Invalid and stale signatures are rejected, and ordinary app roles cannot invoke signing, dispatch, or candidate enumeration.
- The script passed on both hosted databases with rolled-back fictional metadata and zero fixture stakes remaining. It calls the candidate selector only. The earlier hosted rehearsal verified physical deletion through the Storage API.

## Recovery package through three-day retention

- Updated the owner's `Temple-Share-Schema-Recovery.zip` in place. The archive now includes the baseline and all seven later migrations through `20261130200942`, the retention cutoff check, and the current steps for deploying the two server functions and restarting cleanup on a recovered project.
- The instructions cover restoring withdrawal dates when importing a backup that predates retention. They also identify when the recovered schedule starts making eligible terminal PDFs available for deletion.
- Validated the updated archive's checksums, migration order and exact source files against GitHub. The first six later migrations were exercised in a clean local restore, and the new retention migration and scheduler were verified in the hosted rehearsal. This update combined those verified pieces without replacing a hosted database.

## Account changes during pending actions

- Membership requests and shared action buttons isolate confirmations, responses, and feedback to the account that started the action. A button removed while its confirmation is open cannot start a write. A request already sent may still complete under its original account.
- The focused script failed against the prior page and passed against the updated prototype and fictional pilot builds. It checks account changes during confirmation and while a write is pending, plus normal success and error handling. Run it with `node scripts/check-account-actions.cjs connected-test.html`.
- Claim now uses the same account-scoped action handler. The browser-source regression reproduced an old confirmation sending a claim and passed on the updated builds. It also covers invitation claims with and without optional email sharing and PDF claims without email sharing. The Share and Serve SQL script now verifies that a pending ward member can neither see nor claim an available listing. The extended test passed on the prototype and the fictional pilot, leaving no temporary stakes.
- PDF preparation and consented-email lookup now ignore controls from a replaced list and return no UI feedback after their view or account changes. The PDF link still expires after 30 seconds. A pending trade request checks the original account and control before submission and ignores delayed errors from another session. The expanded source check reproduced the stale read on the old build and verified current reads, stale results, and trade handling on both updated builds.
- Inline confirmations now cancel when navigating, changing accounts, or replacing the relevant membership, ordinance, batch, or trade list. Programmatic dismissal leaves focus with the new view. Confirm, Cancel, and Escape still restore focus to the original button when it is present. The source check reproduced the navigation bug on the prior build and verified both updated builds. Run `node scripts/check-confirmations.cjs connected-test.html`.

## Live pilot keyboard and VoiceOver follow-up

- While signed out on the published fictional pilot, selecting I'd Like to Share moved browser focus to Account access. The heading was associated with the sign-in guidance. Tab moved focus through Email, Password, and Sign in in order.
- The owner enabled VoiceOver on a Mac and reported silence on the web page after both selecting the link and pressing Tab. VoiceOver spoke elsewhere on the computer. Spoken output on the pilot remains unverified. The browser focus result does not establish what a screen reader announces.
- The connected prototype and the fictional pilot now provide a keyboard-visible Skip to main content link. On the live pilot, the first Tab revealed and focused it, Enter moved focus into the main content, and the next Tab focused Share Family Names. The spoken VoiceOver check is still unverified.

## Browser client version

- The connected prototype, older integrated preview, and fictional pilot load Supabase JS 2.120.0 from jsDelivr. The versioned URL served the same bytes as the previous major-version URL during the check. A SHA-384 integrity attribute verifies the bundle. The pilot invitation template uses the same pin.
- When updating the browser library, fetch the exact version, recompute the bundle's SHA-384 value, update the source pages and invitation template, and rebuild the pilot. Check the sign-in page in a signed-out browser after publishing.
- If the browser client does not load, the sign-in and password-recovery entry pages show an explicit error, disable unavailable account actions, and offer a Reload page button. A simulated missing client verified the feedback and retry behavior. The normal client path and the account and confirmation regressions passed.
- The live smoke test caught a cached older startup helper alongside the new page, which left the pilot at Connecting. The five startup pages now reference the updated helper with a versioned URL. Public assets matched the corrected build, and the same browser reached Signed out with Sign in enabled. When changing shared scripts used at startup, update their URL version along with the dependent pages.

## Published release check

- From a current checkout, run `python3 scripts/check-published-site.py --ref origin/main`. It compares the six published test pages to Git and follows the exact same-origin script URLs listed in their markup, including cache versions. It exits nonzero on a mismatch or a fetch failure. The check uses the public URLs without starting a session or modifying any hosted data.
- The live run matched all nine page and script URLs. A local rehearsal served an older helper and verified that the check reported the mismatch and returned a failure. The read-only retention report also found the 15-minute schedules enabled on both active projects, with zero recorded failures in the preceding 24 hours and no PDFs due at the time of review.

## Reading earlier private messages

- Open conversations append new replies when the existing history matches. A reader positioned above the latest message stays in place, and a reader at the bottom follows replies. When the server replaces or withdraws history, the page still rebuilds or clears the old contents.
- The focused regression reproduced the unwanted jump on the old page and passed on the updated prototype and pilot, including removed history. Run `node scripts/check-chat-reading.cjs connected-test.html`.
- The chat composer now clears a draft only when that draft was sent successfully and its text has not changed. New text typed while sending and drafts from failed sends stay available. A sent draft clears even if the conversation was collapsed. The regression reproduced the loss of new text on the prior page and verified both updated builds for ordinary messages and thank-yous.

## Repeatable service limit check

- The [service limit check](./scripts/check-service-limits.sql) verifies up to 100 FamilySearch invitations in one batch, 12 PDFs in one new submission, and 300 new ordinance records in a rolling 24 hours, including drafts. A rejected batch leaves no partial record. A retry at the limit returns its existing PDF draft IDs. An older draft frees a slot after it passes outside the window.
- It also verifies 100 thank-yous in one hour, denial of the 101st, and another 100 after the first hour expires within the same day. The check passed on the prototype and fictional pilot. All rows rolled back. No email was sent and no Storage objects were created.
- Run on a rehearsal database with `psql "$TEMPLE_REHEARSAL_DATABASE_URL" -X -v ON_ERROR_STOP=1 -f scripts/check-service-limits.sql`.

## Repeatable ward and stake sharing check

- The [sharing scope check](./scripts/check-sharing-scope.sql) exercises ordinary authenticated members in the originating ward, another ward in the same stake, and a ward outside the stake. It verifies listing visibility and claim permissions for both PDF and FamilySearch invitation sharing. It also checks guarded PDF access and confirms that a voluntary return preserves the original sharer, ward, and stake sharing scope.
- All six database checks passed together on the prototype and fictional pilot with temporary records rolled back. This check used fictional Storage metadata and sent no emails.

```sh
psql "$TEMPLE_REHEARSAL_DATABASE_URL" -X -v ON_ERROR_STOP=1 \
  -f scripts/check-pdf-card-authorization.sql \
  -f scripts/check-share-serve-privacy.sql \
  -f scripts/check-family-trade-privacy.sql \
  -f scripts/check-pdf-retention.sql \
  -f scripts/check-service-limits.sql \
  -f scripts/check-sharing-scope.sql
```


## In-app membership and chat alerts

- The Settings badge counts pending membership requests within the signed-in administrator’s authorized wards. Private chats lists conversations with unread incoming messages for the signed-in participant, including Family Name Trade. New unread conversations appear while Private chats is open. Automatic and manual refresh preserve open conversations and unsent drafts.
- Counts refresh while the site is visible, about every 30 seconds. Messages are marked read when their conversation is open and the latest messages are in view. The alert summary includes a partner display name and conversation ID, without message text or email addresses.
- The updated schema recovery archive includes `20261201020000_in_app_alerts.sql`. When working from an earlier archive ending at three-day retention, apply this migration after restoring. Run `scripts/check-in-app-alerts.sql` to verify administrator scope and unread chat access. The SQL check rolls back its fictional fixtures. Run `node scripts/check-in-app-alerts.cjs connected-test.html` and `node scripts/check-chat-reading.cjs connected-test.html` to check the interface behavior.

- The Settings and Private chats buttons give their alert counts in words to assistive technology. The live status announces changed counts. The owner chose to skip the spoken VoiceOver check.

## Schema recovery through in-app alerts

- The updated `Temple-Share-Schema-Recovery.zip` includes eight migrations after the baseline, through `20261201020000`, and both the retention and alert regression checks. A clean PostgreSQL rehearsal applied the entire sequence with local substitutes for managed Supabase services. Both bundled checks passed, left no fixture records, and the fresh-target guard blocked a repeat restore.

## Fictional data recovery through in-app alerts

- Restored exact rows across ten tables on a clean local target. Administrator request counts, ordinary chat read and unread state, claim-based PDF access and the 72-hour retention cutoff survived. An unrelated member could neither see the alerts nor read the chat or download the assigned PDF.
- Restored two separate fictional PDF files by path. Both opened and matched their original SHA-256 hashes. The database restore alone recreated only the PDF metadata.
- A normal insert generated a new conversation ID in a rolled-back test. The archive now points to Supabase's [data-restore procedure](https://supabase.com/docs/guides/platform/migrating-within-supabase/backup-restore) for loading trusted backups without rewriting the saved IDs. The rehearsal enabled normal triggers again before checking application behavior.
- Auth and Storage were local substitutes in this rehearsal. No hosted data or real accounts were copied.
