# Git protocol v2 advertisement

`ZCL_HITHUB_PROTOCOL_V2` can emit the initial v2 advertisement as pkt-lines:

- `# service=git-upload-pack\n`, followed by a flush pkt
- `version 2\n`
- `agent=hithub\n`
- `ls-refs\n`
- `fetch=shallow filter\n`
- flush pkt

Git accepts the advertisement without the service line, but abapGit does not.

Git uses v2 by default, so this is what a plain `git clone` negotiates. Pushes
have no v2 form; receive-pack discovery always answers in v0.

- `ls-refs` returns `HEAD` and every branch and tag, limited to the
  `ref-prefix` arguments when there are any. `symrefs` adds the target of
  `HEAD`, and `peel` adds `peeled:<oid>` to annotated tags. An empty repository
  returns an empty ref section.
- `fetch` ends the response after `NAK` while the client has offered no commit
  the server knows, and sends the pack once there is one or the client says
  `done`. The pack holds everything reachable from the wanted objects,
  including what the client already has.
- `deepen <n>`, `deepen-since <timestamp>` and `deepen-not <ref>` cut the
  history off, and `deepen-relative` counts from the client's `shallow` commits.
  The response then has a `shallow-info` section before the pack, with a
  `shallow <oid>` line for each returned commit that misses a parent and an
  `unshallow <oid>` line for each of the client's shallow commits that no longer
  does. A wanted commit is always returned, even when it is older than
  `deepen-since` or part of `deepen-not`.
- `filter blob:none` leaves out blobs, except those named in a `want`. Other
  filters are answered with `400`.

`npm run native-clone` checks clone, fetch, pull and push with native Git over v2 and
v0, and shallow and filtered clones over v2. `npm run abapgit-v2` sends the
requests of abapGit's v2 client and checks the objects that come back.
