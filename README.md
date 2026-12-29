# heygen-service

Spring Boot (Java 17) service wrapping the HeyGen API for generating avatar videos and photos for starWithMe course content.

Extracted from [starWithMe](https://github.com/montanizstills/starWithMe) at commit 1818f38 (branch `dev`); history before the split lives there.

Requires a HeyGen API key. Save it once with:

```bash
scripts/set-heygen-key.sh
```

It writes `HEYGEN_API_KEY` to `.env` (gitignored, permissions 600), checks it with HeyGen, and clears your clipboard. The service and `postman/run.sh live` read `.env` when `HEYGEN_API_KEY` isn't set in the environment.

Uses the HeyGen **v3** API (v1/v2 were retired 2026-11-01). Run `mvn test` for offline request-shape tests; tests that call HeyGen run only when `HEYGEN_API_KEY` is exported (`.env` alone doesn't enable them, so `mvn test` never spends credits by accident).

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
