# heygen-service

Spring Boot (Java 17) service wrapping the HeyGen API for generating avatar videos and photos for starWithMe course content.

Extracted from [starWithMe](https://github.com/montanizstills/starWithMe) at commit 1818f38 (branch `dev`); history before the split lives there.

Requires a HeyGen API key. Save it once with:

```bash
scripts/set-heygen-key.sh
```

It writes `HEYGEN_API_KEY` to `.env` (gitignored, permissions 600), checks it with HeyGen, and clears your clipboard. The service and `postman/run.sh live` read `.env` when `HEYGEN_API_KEY` isn't set in the environment.

Uses the HeyGen **v3** API (v1/v2 were retired 2026-11-01). Run `mvn test` for offline request-shape tests; tests that call HeyGen run only when `HEYGEN_API_KEY` is exported (`.env` alone doesn't enable them, so `mvn test` never spends credits by accident).

## Docker image

CI (`.github/workflows/image.yml`) builds and tests the image for amd64 and arm64, then publishes it to `ghcr.io/montanizstills/heygen-service`. Merges to `dev` get `latest` and `sha-<commit>`; a pull request gets `pr-<number>`. [starWithMe](https://github.com/montanizstills/starWithMe) pulls it to run the service next to Canvas and never builds it. To try it alone:

```bash
docker build -t heygen-service . && docker run --rm -p 127.0.0.1:8080:8080 -e HEYGEN_API_KEY heygen-service
curl http://localhost:8080/health
```

The service starts without a key. Only calls that reach HeyGen need one. Never bake it into the image: `.dockerignore` keeps `.env` out of the build.

## Storage: stateless for now

The service has no real database (SWM-147). `ImageGenerationDTO` rows go to an in-memory H2 table that is **throwaway**: it is empty after every restart and nothing reads it back, so don't rely on it.

It gets Postgres when the first feature lands that must remember something between requests, whichever comes first:

- **Video jobs** (SWM-58, SWM-64): HeyGen calls back minutes later, so the service must know which note asked, and must not pay twice for a retry.
- **LiveAvatar minutes per student** (SWM-265): caps and the billing record must survive restarts.

Expiring HeyGen links are not on this list: since 2026-12-28 the pipeline copies each video to our own storage and records the permanent link in the course's `media.lock.yml` (SWM-220).

It will then use its own database and user in the starWithMe stack's Postgres, never Canvas's, so the stack's backup covers it. Until then `StatelessTest` fails if a persistent database is configured or its driver is added.

## Postman tests

One collection, `postman/heygen-service.postman_collection.json`, in three folders:

| Folder | Runs | HeyGen credits |
| --- | --- | --- |
| Offline: service on a mock HeyGen | every pull request, as the check "PR Regression: Postman offline" | none, never calls HeyGen |
| Live: free checks | Mondays and by hand, in the "HeyGen live smoke" workflow | none, `GET` requests only |
| Live: create calls (spend credits) | only when you ask for it | yes |

From a terminal (needs jq and Node; `offline` also needs Java 17, Maven and Python 3):

```bash
postman/run.sh offline                # builds and starts the service and the mock, runs the tests, stops both
postman/run.sh live                   # needs HEYGEN_API_KEY: environment, .env, or it asks
postman/run.sh live --spend-credits
```

`HEYGEN_BASE_URL` points the service at another HeyGen address, such as the mock in `postman/mock-heygen.py`. Leave it unset for the real one. The service sends your API key to that address.

HeyGen checks request bodies before credits, so the create requests pass on a 402 `insufficient_credit` too: the body was accepted.

In the Postman app, import the collection and `postman/environments/`. Put your key in `heygenApiKey`'s **current value** only, so it is never exported or committed. The create requests are skipped until you set `spendCredits` to `true`.

The live workflow needs the repository secret `HEYGEN_API_KEY`. GitHub runs schedules and shows "Run workflow" only for files on the default branch (`prod`).
