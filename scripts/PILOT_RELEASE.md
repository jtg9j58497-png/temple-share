# Pilot releases

Group related edits and their regression tests into one release. Use regular body text and medium emphasis (500) across the pilot. Keep names prominent through size, spacing and contrast. Preserve accessible control names, alert visibility and all membership and consent checks.

Run `python3 scripts/check-pilot.py` from a checkout with Python 3 and Node 20 or later. It discovers the offline check scripts and runs them in parallel with syntax checks. Fixtures use fictional data. No account, network or database credentials are needed.

For an authorized deployment from a Git checkout, commit the batch locally and run `sh scripts/publish-pilot.sh`. It tests an archive of the exact commit and pushes once only if the checks pass. If working through the GitHub connector, assemble one candidate tree based on the current main commit, test the candidate files, then advance main once without force. Never publish intermediate file saves directly to main.

Verify the GitHub Pages deployment for that commit. Repository checks on push run independently of Pages. For database changes run the relevant separate database tests. For phone alerts, verify delivery and unread badges on the device. Offline checks cannot verify either service.
