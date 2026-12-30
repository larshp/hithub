// Clones, fetches and pulls with native Git over every supported protocol
// version. Version 2 is Git's default, so it is what a plain clone uses.
import {promisify} from "node:util";
import {execFile, spawn} from "node:child_process";
import {randomBytes} from "node:crypto";
import {mkdtemp, rm, writeFile} from "node:fs/promises";

const run = promisify(execFile);
const versions = process.argv[2] ? [process.argv[2]] : ["2", "0"];
const port = Number(process.env.HITHUB_PORT || 3704);
const baseUrl = `http://127.0.0.1:${port}/sap/zhithub`;
const child = spawn(process.execPath, ["server/index.mjs"], {
  env: {...process.env, HITHUB_PORT: String(port)},
  stdio: "inherit",
});
let workspace;

async function git(args, cwd = workspace) {
  try {
    const {stdout} = await run("git", args, {
      cwd, timeout: 60000, maxBuffer: 1024 * 1024 * 8,
    });
    return stdout.trim();
  } catch (error) {
    throw new Error(`${error.message}\nstdout: ${error.stdout}\nstderr: ${error.stderr}`);
  }
}

function same(actual, expected, what) {
  if (actual !== expected) throw new Error(`${what}: expected ${expected}, got ${actual}`);
}

async function identify(cwd) {
  await git(["config", "core.autocrlf", "false"], cwd);
  await git(["config", "user.name", "Clone Tester"], cwd);
  await git(["config", "user.email", "clone@example.test"], cwd);
}

async function commit(cwd, message) {
  await writeFile(`${cwd}/${message}.txt`, `${message}\n`);
  await git(["add", "."], cwd);
  await git(["commit", "-q", "-m", message], cwd);
  return git(["rev-parse", "HEAD"], cwd);
}

// One fast-import instead of a git process per commit.
async function emptyCommits(cwd, count, onto) {
  const lines = [];
  for (let index = 0; index < count; index += 1) {
    lines.push("commit refs/heads/local", "committer Clone Tester <clone@example.test> 0 +0000",
      "data 5", "local");
    if (index === 0 && onto) lines.push(`from ${onto}`);
  }
  await new Promise((resolve, reject) => {
    const importer = spawn("git", ["fast-import", "--quiet"], {cwd});
    importer.on("error", reject);
    importer.on("close", (code) => (code === 0 ? resolve() : reject(new Error("fast-import failed"))));
    importer.stdin.end(`${lines.join("\n")}\n`);
  });
}

async function verify(version) {
  // Names are stored in lower case; Git has to find them in any case.
  const name = `Native-Clone-V${version}`;
  const remote = `${baseUrl}/${name}.git`;
  const protocol = ["-c", `protocol.version=${version}`];
  const created = await fetch(`${baseUrl}/api/repos`, {
    method: "POST",
    headers: {"content-type": "application/json"},
    body: JSON.stringify({name, default_branch: "main"}),
  });
  same(created.status, 201, "repository create");

  const writer = `${workspace}/writer-v${version}`;
  await git([...protocol, "clone", "-q", remote, writer]);
  await identify(writer);
  await git(["checkout", "-q", "-B", "main"], writer);
  await commit(writer, "first");
  await commit(writer, "also-shared");
  // A tag whose commit is on no branch: only the tag leads to its objects.
  await git(["checkout", "-q", "--detach"], writer);
  const tagged = await commit(writer, "tagged");
  await git(["tag", "-a", "v1", "-m", "v1"], writer);
  await git(["checkout", "-q", "main"], writer);
  await git([...protocol, "push", "-q", "origin", "main"], writer);
  await git(["tag", "light", "main"], writer);
  await git([...protocol, "push", "-q", "origin", "v1", "light"], writer);
  const annotated = await git(["rev-parse", "v1"], writer);
  const light = await git(["rev-parse", "light"], writer);
  same((await git([...protocol, "ls-remote", "--tags", "origin"], writer)).split("\n").sort().join(),
    [`${light}\trefs/tags/light`, `${annotated}\trefs/tags/v1`,
      `${tagged}\trefs/tags/v1^{}`].sort().join(), "listed tags");

  const reader = `${workspace}/reader-v${version}`;
  await git([...protocol, "clone", "-q", remote, reader]);
  await identify(reader);
  same(await git(["rev-parse", "HEAD"], reader),
    await git(["rev-parse", "main"], writer), "cloned head");
  same(await git(["symbolic-ref", "HEAD"], reader), "refs/heads/main", "cloned branch");
  same(await git(["rev-parse", "v1^{commit}"], reader), tagged, "cloned tag");
  await git(["fsck", "--strict"], reader);

  // The reader has local commits the server does not know, enough of them that
  // Git needs several negotiation rounds and compresses the request.
  await emptyCommits(reader, 100, await git(["rev-parse", "HEAD"], reader));
  await git(["merge", "-q", "--ff-only", "local"], reader);
  const second = await commit(writer, "second");
  await git([...protocol, "push", "-q", "origin", "main"], writer);
  await git([...protocol, "pull", "-q", "--no-rebase", "--no-edit"], reader);
  same(await git(["rev-parse", "origin/main"], reader), second, "pulled head");
  same(await git(["show", "HEAD:second.txt"], reader), "second", "pulled file");
  await git(["fsck", "--strict"], reader);

  const lowerCase = `${workspace}/lower-case-v${version}`;
  await git([...protocol, "clone", "-q", `${baseUrl}/${name.toLowerCase()}.git`, lowerCase]);
  await identify(lowerCase);
  same(await git(["rev-parse", "HEAD"], lowerCase), second, "lower-case clone");
  const third = await commit(lowerCase, "third");
  await git([...protocol, "push", "-q", "origin", "main"], lowerCase);
  await git([...protocol, "fetch", "-q"], writer);
  same(await git(["rev-parse", "origin/main"], writer), third, "lower-case push");
  await git([...protocol, "pull", "-q", "--ff-only"], lowerCase);

  // Nothing in common at all.
  const stranger = `${workspace}/stranger-v${version}`;
  await git(["init", "-q", stranger]);
  await identify(stranger);
  await emptyCommits(stranger, 100);
  await git([...protocol, "fetch", "-q", remote, "main"], stranger);
  same(await git(["rev-parse", "FETCH_HEAD"], stranger), third, "unrelated fetch");
  await git(["fsck", "--strict"], stranger);

  if (version === "2") await verifyPartial(name, remote, protocol, writer);
}

// Shallow and filtered clones, which only protocol v2 offers.
async function verifyPartial(name, remote, protocol, writer) {
  const count = async (cwd, ref = "HEAD") => git(["rev-list", "--count", ref], cwd);
  await git([...protocol, "pull", "-q", "--ff-only", "origin", "main"], writer);
  const total = await count(writer);
  const shallow = `${workspace}/shallow`;
  await git([...protocol, "clone", "-q", "--depth", "1", remote, shallow]);
  await identify(shallow);
  same(await count(shallow), "1", "commits in a shallow clone");
  same(await git(["show", "HEAD:first.txt"], shallow), "first", "file in a shallow clone");
  await git(["fsck", "--strict"], shallow);

  // Later fetches and pushes keep the clone shallow.
  await commit(writer, "fourth");
  await git([...protocol, "push", "-q", "origin", "main"], writer);
  await git([...protocol, "pull", "-q", "--ff-only"], shallow);
  same(await count(shallow), "2", "commits after a pull into a shallow clone");
  const fifth = await commit(shallow, "fifth");
  await git([...protocol, "push", "-q", "origin", "HEAD:main"], shallow);
  await git([...protocol, "pull", "-q", "--ff-only", "origin", "main"], writer);
  same(await git(["rev-parse", "HEAD"], writer), fifth, "push from a shallow clone");
  await git([...protocol, "fetch", "-q", "--deepen", "1"], shallow);
  same(await count(shallow), "4", "commits after deepening by one");
  await git(["fsck", "--strict"], shallow);
  await git([...protocol, "fetch", "-q", "--unshallow"], shallow);
  same(await git(["rev-parse", "--is-shallow-repository"], shallow), "false", "unshallowed");
  same(await count(shallow), String(Number(total) + 2), "commits after unshallow");
  await git(["fsck", "--strict"], shallow);

  const since = `${workspace}/since`;
  await git([...protocol, "clone", "-q", "--shallow-since", "2000-01-01", remote, since]);
  same(await count(since), String(Number(total) + 2), "commits since 2000");
  const exclude = `${workspace}/exclude`;
  await git([...protocol, "clone", "-q", "--shallow-exclude", "light", remote, exclude]);
  same(await count(exclude), await count(writer, "light..HEAD"), "commits not in the tag");
  await git(["fsck", "--strict"], exclude);

  // Nothing is checked out at first, so every blob is still missing.
  const filtered = `${workspace}/filtered`;
  await git([...protocol, "clone", "-q", "--no-checkout", "--filter=blob:none", remote, filtered]);
  await identify(filtered);
  const missing = (await git(["rev-list", "--objects", "--all", "--missing=print"], filtered))
    .split("\n").filter((line) => line.startsWith("?"));
  const blobs = (await git(["ls-tree", "-r", "HEAD"], filtered))
    .split("\n").map((line) => line.split(/\s+/)[2]);
  if (!blobs.every((oid) => missing.includes(`?${oid}`))) {
    throw new Error("a filtered clone received blobs");
  }
  await git(["fsck"], filtered);
  await git([...protocol, "checkout", "-q", "main"], filtered);
  same(await git(["status", "--porcelain"], filtered), "", "checkout fetched the blobs");
  await git(["fsck"], filtered);
  console.log(`Native Git made shallow and filtered clones of ${name}`);
}

// The server's compressor does not produce the same streams as Git for these
// files, so it has to find where each stream in the pack ends.
async function verifyLargeFiles() {
  const name = "native-large-files";
  const remote = `${baseUrl}/${name}.git`;
  const created = await fetch(`${baseUrl}/api/repos`, {
    method: "POST",
    headers: {"content-type": "application/json"},
    body: JSON.stringify({name, default_branch: "main"}),
  });
  same(created.status, 201, "repository create");
  const writer = `${workspace}/large-writer`;
  await git(["clone", "-q", remote, writer]);
  await identify(writer);
  await git(["checkout", "-q", "-B", "main"], writer);
  await writeFile(`${writer}/text.txt`,
    Array.from({length: 2500}, (_value, line) => `line ${line} of a long and repetitive text file\n`).join(""));
  // Git sends a push of more than 1 MiB in chunks.
  for (const size of [20000, 200000, 1100000]) {
    await writeFile(`${writer}/random-${size}.bin`, randomBytes(size));
    await commit(writer, `random-${size}`);
    await git(["push", "-q", "origin", "main"], writer);
  }
  const reader = `${workspace}/large-reader`;
  await git(["clone", "-q", remote, reader]);
  same(await git(["rev-parse", "HEAD"], reader),
    await git(["rev-parse", "HEAD"], writer), "large files head");
  await git(["fsck", "--strict"], reader);
}

try {
  let healthy = false;
  for (let attempt = 0; attempt < 300 && !healthy; attempt += 1) {
    try {
      healthy = (await fetch(`${baseUrl}/health`)).ok;
    } catch (_error) {
      await new Promise((resolve) => setTimeout(resolve, 100));
    }
  }
  if (!healthy) throw new Error("clone server did not start");
  workspace = await mkdtemp("/tmp/hithub-native-clone-");
  for (const version of versions) {
    await verify(version);
    console.log(`Native Git cloned, fetched and pulled over protocol v${version}`);
  }
  await verifyLargeFiles();
  console.log("Native Git pushed and cloned large files");
} catch (error) {
  console.error(error.message);
  process.exitCode = 1;
} finally {
  child.kill("SIGTERM");
  if (workspace) await rm(workspace, {recursive: true, force: true, maxRetries: 10, retryDelay: 200});
}
