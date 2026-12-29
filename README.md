# مفيش نشر من غير boot test + agent test لنفس رقم النسخة

قناة التحديث `rider-updates` ما تنشرش أي نسخة إلا لو فيه:
1. **تجربة إقلاع ناجحة** على إيميوليتر حقيقي لنفس بايتات الـAPK (sha256 مطابق)، و
2. **اختبار الأداة الآلية** (mobile-agent-testers، وضع `map=robot` بدون أي موديل) على نفس النسخة.

الاتنين شرط في خط النشر نفسه (`/workspace/rider-guard/publish.sh`)، مش توصية. لو واحد ناقص، النشر بيفشل ويقول السبب، والمحاولة تتسجل في `publish-attempts.log`.

---

# Rider boot + agent test

Two GitHub Actions pipelines that every Rider build must pass before it goes to the
`rider-updates` channel. Both are free: public repo, GitHub-hosted runners, no API key,
no paid service, no model.

## 1. Boot test — `boot.yml`

Boots a real Android emulator (Pixel 6 / API 34 / x86_64), installs the APK, launches it,
waits, screenshots, and keeps logcat + activity dumps.

Trigger: edit `urls.txt` and commit (line 1 = baseline APK URL, line 2 = optional second
APK to install over it). The push starts the run. Results are committed under `shots/`
and uploaded as the `shots` artifact.

## 2. Agent test — `rider-agent-testers` repo

[pierridotite/mobile-agent-testers](https://github.com/pierridotite/mobile-agent-testers)
(MIT): the app is driven on an emulator by a persona (language, font size, network), and it
returns screenshots and a screen map. We run it in `map=robot` mode: **no model, no key**.

Run it from https://github.com/monjezapp-bot/rider-agent-testers → *Agent testers* →
*Run workflow* with:

| input | value |
|---|---|
| `android_personas` | `layla` (Pixel 6, Android 13, ar-EG) |
| `ios_personas` | `none` |
| `web_personas` | `none` |
| `app_dir` | `.` |
| `app_id` | `dev.togo.rider.offlinemap` |
| `android_build` | `curl -fL -o rider.apk <direct APK URL>` |
| `apk_path` | `rider.apk` |
| `map` | `robot` |

Reports are encrypted with `results_public.pem`; the private half is kept by the agent
(never committed). `bash scripts/collect.sh <run-id>` decrypts a run locally.

## 3. The gate — `publish.sh`

`/workspace/rider-guard/publish.sh` (lives with the agent, not in this repo) reads
`dist/release.json`, then:

* finds a **successful** `boot` run whose commit's `shots/base.sha256` equals the release
  sha256 (checked live against the GitHub API);
* requires `proof/agents-<sha256>.json` naming a **successful** run of *Agent testers*,
  and re-checks that run through the API;
* only then runs `wrangler pages deploy`, then verifies the live `release.json` matches.

Any missing or failed evidence exits non-zero and appends a `BLOCKED` line to
`publish-attempts.log`. Restoring an already-published version after someone overwrote the
channel is **not** a publish and stays outside the gate (it protects the channel instead).

`./publish.sh --check-only` runs the gate without deploying.
