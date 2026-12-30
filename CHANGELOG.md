# Changelog

All notable HitHub changes are recorded here. The project follows the
unversioned API policy in [`docs/api-compatibility.md`](docs/api-compatibility.md);
the OpenAPI contract revision is tracked separately in
[`docs/openapi.yaml`](docs/openapi.yaml).

## [Unreleased]

### Added

- Dual SAP ICF and local open-abap runtime support with ABAP-owned behavior.
- Git Smart HTTP v0/v1 clone, fetch, push, branch, tag, pack and delta flows,
  plus protocol-v2 advertisement, `ls-refs`, and fetch support.
- Repository, reference, object, pull-request, review, issue, comment, label,
  activity and audit workflows through REST and the web UI.
- Safe compare-and-swap reference updates, repository locking, quarantine
  promotion, merge commits, idempotent merge results, and race checks.
- Structured logs, request correlation IDs, metrics, health/readiness probes,
  quotas, rate limits, timeouts, and back-pressure.
- SAP ICF, DDIC, local setup, administrator, backup/restore, upgrade,
  capability, and API compatibility documentation.
- `GET /api/repos/{repo}/compare` returns a three-dot comparison between two
  references with per-file unified diffs, add/delete counts, and a change
  summary; the Compare page and the pull-request "Files changed" tab now read
  it from the real backend instead of a test double.
- `GET`/`POST /api/repos/{repo}/pulls/{pull}/reviews` and `.../comments`, plus
  `GET`/`POST`/`DELETE` for issue labels and assignees, connect the existing
  review, comment, label and assignee domain classes to REST. The pull-request
  sidebar lists real reviewers and the issue sidebar edits labels and
  assignees in place, replacing the previous static placeholders.
- The commits page is rebuilt to match the shape of a hosted Git service:
  commits are grouped under a dated heading on a timeline rail, each row shows
  the subject line with an expander for the message body, the author name and a
  relative time, and a trailing short commit id with copy and
  "browse the repository at this commit" actions. The branch/tag switcher from
  the Code page is reused at the top, and the raw committer identity no longer
  leaks into the row.
- Browsing file contents now accepts a plain commit id, and resolves annotated
  tags by peeling them to their commit, so the commits page can link each row
  at its own tree and `refs/tags/*` browsing works for annotated tags.
- Text files can be edited in the browser. The blob page shows an "Edit this
  file" button on branches, and committing rewrites every tree between the
  repository root and the file, writes a commit whose parent is the previous
  head, and advances the branch — all in one transaction under the repository
  lock. `PUT /api/repos/{repo}/contents/{path}` exposes the same operation;
  `expected_head_oid` makes a write fail with `409` rather than discard commits
  that landed while the file was open. Tags and raw commit references stay
  read-only, and an edit that changes nothing is rejected instead of producing
  an empty commit.
- The repository Code page replaces the branch/tag `<select>` with a search
  dropdown: a filter over branches and tags on separate tabs, a check mark on
  the current reference, a `default` badge, keyboard navigation, and a
  "Create branch <name> from <ref>" row that posts to the branch API and opens
  the new branch. The branch and tag counters open the dropdown on their tab.
- Pull requests carry a title, a description, an author and creation/update
  timestamps, so the page no longer names itself after its two branches and
  no longer prints the same canned sentence for every request. `TITLE`,
  `BODY`, `ACTOR`, `CREATED_AT` and `UPDATED_AT` are appended to
  `ZHI_PULL_REQUEST` after `VERSION`, keeping the existing columns in place,
  and `PullRequest`/`PullRequestCreate` carry them through the REST contract.
  `title` and `body` are optional on create: the server derives
  "<source branch> into <target branch>" when no title is sent, and records
  the author and the timestamp itself. Pull requests stored before this
  release read back with an empty title, author and timestamp, and the list,
  detail page and create form fall back to the branch names for them.
- The pull-request tabs carry counts: the conversation count of reviews and
  comments, the number of commits the source adds over the target, the number
  of changed files, and the comparison's `+`/`−` line totals.
- abapGit's protocol v2 client works. The v2 advertisement starts with the
  `# service=git-upload-pack` line abapGit looks for, and `fetch` accepts
  `deepen`, `deepen-since`, `deepen-not`, `deepen-relative`, `shallow` and
  `filter blob:none`. With native Git this gives `git clone --depth`,
  `git fetch --unshallow` and `git clone --filter=blob:none`. Shallow and
  filtered fetches need protocol v2.
- Annotated tags are advertised with the object they point at: a
  `refs/tags/<name>^{}` line over protocol v0, and `peeled:<oid>` in `ls-refs`
  over v2 when the client asks for it.

### Fixed

- A push no longer loses objects. A file or directory of 128 bytes or more that
  Git sent as a delta was stored as an empty object under another id, and the
  push was reported as successful; cloning the repository then failed with
  "did not receive expected object". Copies from beyond the first 64 KiB of a
  delta base could also read the wrong place. A pack with a delta that cannot
  be applied is now refused. Objects lost earlier are not restored: push the
  history again to a new repository.
- Pushing from a shallow clone works; the `shallow` lines Git sends first were
  taken for a malformed command.
- `ls-refs` applies `ref-prefix`, and returns the target of `HEAD` only when the
  client asks for it.
- Git clone, fetch and push find a repository whatever the case of its name in
  the URL, as the REST API already did. A repository created as `Repo-ABC` is
  stored as `repo-abc`, and `Repo-ABC.git` was answered with `404`.
- `Location` headers include the ICF service path, so following one works when
  the service is not installed at the host root.
- A plain `git clone`, `git fetch` or `git pull` works. Git speaks protocol v2
  by default and every v2 command was answered with `400`, so only clients
  forced to an older protocol could read a repository.
- `git pull` over protocol v0 no longer hangs when the local branch has commits
  the server does not know: the pack is held back until the client is done
  negotiating, and `multi_ack_detailed` is implemented and advertised.
- Pushing a file that does not compress well, such as an image, no longer hangs
  the server. Finding where the file ended in the pack took one decompression
  per byte whenever Git had compressed it differently than the server does.
- Pushing and cloning large files takes about half the time. Most of it went into
  the Adler-32 checksum, which is now calculated two bytes at a time.
- Pushing many files at once no longer takes time in the square of their number.
  The server copied the whole rest of the pack for every object it read.
- Pushes of more than 1 MiB work. Git tries the connection with an empty request
  before it sends that much, which was answered with `400`.
- Cloning a repository with an annotated tag whose commit is on no branch no
  longer fails; the pack now includes what the tag points at.
- Merging a pull request performs a three-way merge. It used to take the source
  branch's tree as the result, which silently dropped every change the target
  branch had gained since the branches diverged. A file changed on both sides
  is now refused with `409` naming the file.
- Directories in natively pushed trees are recognised, and trees written by
  HitHub use Git's canonical `40000` directory mode instead of `040000`.

### Changed

- Request policies moved from the local Node server into ABAP.
  `ZCL_HITHUB_HTTP_GUARD` now assigns the request ID, sends the content
  security policy and applies CORS, the rate limit, the CSRF check and the body
  limit. `/live` and `/ready` are routes of `ZCL_HITHUB_HTTP`. An installed SAP
  service therefore sends `Content-Security-Policy` and `X-Request-ID` too and
  answers both probes below its node; the other policies stay off there. The
  seed data of the local server is in `server/seed.mjs`.
- The browser UI is installed and served by ABAP instead of the local Node
  process. `index.html`, `app.js` and `styles.css` moved from `web/` into
  `src/frontend/` as abapGit `SMIM` objects in the new `ZHITHUB_FRONTEND`
  package, so an import creates them in the MIME repository under
  `/SAP/PUBLIC/zhithub`. `ZCL_HITHUB_STATIC_FILES` resolves the asset and the
  single-page routes and answers with an `ETag` and `Cache-Control:
  no-cache`; `ZCL_HITHUB_SAP_ASSET_STORE` reads the MIME objects, and
  `ZCL_HITHUB_LOCAL_ASSET_STORE` serves the same serialized bytes in the local
  runtime, which no longer mounts a static file directory. The UI still
  addresses `/api` and `/ui` from the host root, see
  [`docs/sap-icf-access.md`](docs/sap-icf-access.md).
- `ZCL_HITHUB_HTTP` routes on the ICF path info rather than the full path, so
  the same routes resolve below a service node and at the local root.
- **Breaking:** issues and pull requests are identified by a sequential,
  human-readable number (`#1`, `#2`, …) instead of a client-supplied opaque
  identifier. Both draw from **one sequence per repository**, so a repository
  never has both an issue #5 and a pull request #5. `POST` to
  `/api/repos/{repo}/issues` and `/api/repos/{repo}/pulls` no longer accepts an
  `id` field — the server assigns the number and returns it in the body and the
  `Location` header — and both lists are ordered by descending number so `#10`
  sorts above `#9`. Send `Idempotency-Key` to make a retried create replay the
  original record instead of consuming another number. Issues and pull requests
  created before this change keep their existing identifiers; they take no part
  in the sequence, and new numbers skip any that are already taken.

### Fixed

- The repository could not be installed on an ABAP server: not one of the 130
  classes or 17 interfaces carried the `.clas.xml` / `.intf.xml` that abapGit
  needs to create an object, and there was no root `.abapgit.xml` and no
  `package.devc.xml` for any package folder. Only the DDIC artifacts were
  serialized, so a pull would have imported the tables and none of the code.
  abaplint never needed those files, which is how the whole set stayed missing.
  `scripts/abapgit-metadata.mjs` generates them, `npm run serialize:check`
  fails when one is absent, and CI runs that check.
- Seven of the fourteen tables could not have been activated: `ZHI_DE_LCHR` and
  `ZHI_DE_LRAW` columns sat in the middle of the row with no preceding
  `INT2`/`INT4` length field, which DDIC requires for `LCHR`/`LRAW`. Those
  columns now use the `STRING` and `RAWSTRING` data elements `ZHI_DE_STRING`
  and `ZHI_DE_RAWSTRING`, which are LOB columns with neither the length-field
  nor the last-position requirement. This also removes a hard 32 000-byte
  ceiling on stored Git object payloads, so the 100 MiB single-object limit in
  the resource-limit table is now reachable on SAP rather than aspirational.
- The ICF handler built the open-abap adapters, so an installed service would
  have driven SQLite `BEGIN TRANSACTION` / `COMMIT` statements through
  `cl_sql_statement` on the SAP database for every write, and would have held
  its repository lock in work-process memory instead of the enqueue server —
  serializing nothing across work processes or application servers. The SAP
  adapters existed but were never instantiated anywhere.
  `ZCL_HITHUB_PERSISTENCE` now selects them, defaults to SAP so an installed
  service needs no configuration, and the open-abap deployment opts out at
  startup. Lock object `EZHI_REPO` over `ZHI_REFERENCE` is added for the
  enqueue path `ZCL_HITHUB_SAP_ENQUEUE` already expected.
- The Code menu advertised `/git/{repo}.git`, which the Git router never
  served; it now shows `/{repo}.git`, and UI tests fetch the advertised URL to
  keep it reachable.
- Server-generated commits carried the Unix epoch as their author date, so the
  initial commit and every merge commit were dated 1970. They now carry the
  time they were made, which also stops the commits page from filing them under
  an undated heading.
- The browser test suite gated readiness on `/health`, which answers from a
  static branch that never touches the REST dispatch or the database. Tests
  therefore started against a server whose code paths were still loading, and
  the heaviest ones intermittently exceeded their timeout. The suite now waits
  for a REST route and warms the paths it exercises before the first test.
- `ZCL_HITHUB_HTTP` could not have been activated on an ABAP server: it called
  reference, object, pack and policy methods that declare
  `RAISING cx_static_check` from `IF_HTTP_EXTENSION~HANDLE_REQUEST`, which can
  neither catch nor declare an exception, and the ABAP compiler rejects that.
  The routing moved into a private `DISPATCH` that propagates, and the
  interface method wraps it in the boundary that turns a failure into a `500`
  `application/problem+json` response instead of an unhandled exception. Six
  core methods that swallowed the same exception in a `RAISING`-less signature
  now declare it: `ZCL_HITHUB_PACK_CODEC=>UNPACK`,
  `ZCL_HITHUB_PACK_BASE_RESOLVER=>READ`, `ZCL_HITHUB_PACK_TRAILER=>IS_VALID`,
  `ZCL_HITHUB_RECEIVE_TARGET=>IS_VALID_TARGET`,
  `ZCL_HITHUB_REF_UPDATE_POLICY=>OLD_OID_MATCHES` and
  `ZCL_HITHUB_FAST_FORWARD=>ALLOWS_UPDATE` (since removed). abaplint's `uncaught_exception`
  rule is enabled, so the 99 findings this uncovered cannot come back.
- The "Create pull request" and "Compare" buttons stay disabled until the
  branches and tags they need are loaded. Clicking them earlier did nothing.

### Documentation

- Corrected the documented merge route from `PUT /api/repos/{repo}/pulls/
  {pull}` to the implemented `PUT /api/repos/{repo}/pulls/{pull}/merge`, and
  added the missing contents and comparison routes to the OpenAPI contract.
  The server behavior is unchanged; only the contract was wrong.

### Security

- Added CSP, explicit CORS, cookie-authenticated CSRF checks, path/ref/object
  validation, bounded pack/delta processing, sanitized operational telemetry,
  and deployment-boundary guidance.
- Added injected-failure coverage for single-ref and batch quarantine
  promotion, preserving refs and transaction cleanup on failure.

### Verification

- ABAP lint, transpilation, unit, schema, fixture, REST contract, security,
  limits, logging, metrics, readiness, timeout, back-pressure, restore,
  load/soak, native Git fsck, native merge, and race suites pass locally.
- abaplint enforces `uncaught_exception` and `align_pseudo_comments` in
  addition to the existing syntax, DDIC and consistency rules, so an
  exception that the ABAP compiler would reject fails CI instead of an
  activation attempt in the target system.
- The current local native Git baseline is Git 2.43.0. Older native Git and
  external SAP deployment runs remain environment-dependent release work.

### Compatibility and limitations

- Supported deployment floor: SAP NetWeaver AS ABAP 7.55 or later, with
  shared database and enqueue services for scale-out. The floor is set by the
  built-in type `int8` (7.54) and `CL_ABAP_CODEPAGE` (7.53), both used
  throughout the core.
- Initial native Git target: 2.30 and later; representative matrix: 2.30,
  2.39, and 2.43. Initial abapGit target: v1.131.0 through v1.134.0.
- The MVP has no built-in user directory, repository roles, SSH transport,
  Git LFS, Dumb HTTP, packages, Pages, wikis, projects, organizations,
  federation, or CI runners.
- Authentication, TLS, coarse service authorization, cluster-wide limits,
  backup tooling, and SAP application-server hardening remain deployment
  responsibilities.
