# Git protocol v2 advertisement

`ZCL_HITHUB_PROTOCOL_V2` can emit the initial v2 advertisement as pkt-lines:

- `version 2\n`
- `agent=hithub\n`
- `ls-refs\n`
- `fetch\n`
- flush pkt

Git uses v2 by default, so this is what a plain `git clone` negotiates. Pushes
have no v2 form; receive-pack discovery always answers in v0.

- `ls-refs` returns `HEAD` with its symref target and every branch and tag. The
  `ref-prefix` arguments are not applied, which the protocol permits, and
  `peel` is accepted without returning peeled values. An empty repository
  returns an empty ref section.
- `fetch` ends the response after `NAK` while the client has offered no commit
  the server knows, and sends the pack once there is one or the client says
  `done`. The pack holds everything reachable from the wanted objects,
  including what the client already has.
- Shallow fetches are not implemented, so `shallow` is not advertised and
  `git clone --depth` is refused by the client.

`npm run native-clone` checks clone, fetch, pull and push with native Git over v2 and
v0.
