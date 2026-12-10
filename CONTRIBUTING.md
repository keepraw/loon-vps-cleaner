# Code review and contributing

The project is intentionally small: `registry/core.py` has the pure node identity and filter rules; `registry/app.py` is the API, scheduler, snapshots and publication pipeline; `registry/static/` is the browser UI. Sub-Store's API provides parsing and serialization; the project does not implement proxy protocols itself.

## Review before deploying

1. Read [DEPLOY.md](DEPLOY.md) and inspect `setup.sh`, `backup.sh`, `compose.yaml` and `.env.example` before running commands as root.
2. Check that Registry only binds `127.0.0.1:8110` on the host and that Sub-Store's port `3000` has no host mapping. Host Caddy owns public ports 80 and 443.
3. Confirm `.env`, `data/` and `backups/` are not tracked. Do not paste provider subscriptions or feed URLs in public issues.
4. Review `registry/core.py` fingerprint semantics when changing node fields: a change can affect persistent exclusions.
5. Run `python -m pytest -q registry/tests` and `bash -n setup.sh backup.sh`.
6. Test actual Sub-Store and iOS Loon before replacing a working live profile.

There are no code-path triggers for automatic speed checks or proxy data-plane forwarding.

**Deployment policy:** deploy from an audited full commit SHA where possible. A mutable `main` branch is convenient for evaluation but should not be considered a reproducible release without a pinned hash.
