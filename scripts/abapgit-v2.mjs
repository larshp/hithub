// Sends the requests of abapGit's protocol v2 client, zcl_abapgit_gitv2_porcelain,
// and checks the responses the way it reads them. abapGit is not Git: it wants
// the service header, and it sends arguments without trailing newlines.
import {promisify} from "node:util";
import {execFile, spawn} from "node:child_process";
import {mkdir, mkdtemp, rm, writeFile} from "node:fs/promises";

const run = promisify(execFile);
const port = 3706;
const baseUrl = `http://127.0.0.1:${port}/sap/zhithub`;
const name = "abapgit-v2";
const remote = `${baseUrl}/${name}.git`;
const child = spawn(process.execPath, ["server/index.mjs"], {
  env: {...process.env, HITHUB_PORT: String(port)},
  stdio: "inherit",
});
let workspace;
let packs = 0;

async function git(args, cwd, date) {
  const dates = date ? {GIT_AUTHOR_DATE: `${date} +0000`, GIT_COMMITTER_DATE: `${date} +0000`} : {};
  const {stdout} = await run("git", args, {
    cwd, timeout: 60000, env: {...process.env, ...dates},
  });
  return stdout.trim();
}

function same(actual, expected, what) {
  const [a, b] = [actual, expected].map((value) => JSON.stringify(value));
  if (a !== b) throw new Error(`${what}: expected ${b}, got ${a}`);
}

const pkt = (text) => (Buffer.byteLength(text) + 4).toString(16).padStart(4, "0") + text;

async function command(verb, args) {
  const response = await fetch(`${remote}/git-upload-pack`, {
    method: "POST",
    headers: {
      "git-protocol": "version=2",
      "content-type": "application/x-git-upload-pack-request",
      accept: "application/x-git-upload-pack-result",
    },
    body: pkt(`command=${verb}\n`) + pkt("agent=git/abapGit-1.0.0\n")
      + (args.length ? `0001${args.map(pkt).join("")}` : "") + "0000",
  });
  const body = Buffer.from(await response.arrayBuffer());
  same(response.status, 200, `${verb} ${args.join(", ")}`);
  same(response.headers.get("content-type"), "application/x-git-upload-pack-result", "content type");
  return body;
}

// Splits a fetch response into its sections and lists the objects in the pack.
async function fetchObjects(args) {
  const body = await command("fetch", args);
  const sections = {};
  const pack = [];
  let section;
  let offset = 0;
  while (offset < body.length) {
    const length = parseInt(body.toString("latin1", offset, offset + 4), 16);
    if (length === 0) break;
    if (length === 1) {
      section = undefined;
      offset += 4;
      continue;
    }
    const payload = body.subarray(offset + 4, offset + length);
    offset += length;
    if (!section) {
      section = payload.toString().trim();
      sections[section] = [];
    } else if (section === "packfile") {
      if (payload[0] === 1) pack.push(payload.subarray(1));
    } else {
      sections[section].push(payload.toString().trim());
    }
  }
  same(offset + 4, body.length, "nothing follows the final flush");
  packs += 1;
  const directory = `${workspace}/pack-${packs}.git`;
  await git(["init", "-q", "--bare", directory], workspace);
  await new Promise((resolve, reject) => {
    const unpack = spawn("git", ["unpack-objects", "-q"], {cwd: directory});
    unpack.on("error", reject);
    unpack.on("close", (code) => (code === 0 ? resolve() : reject(new Error("invalid pack"))));
    unpack.stdin.end(Buffer.concat(pack));
  });
  const listed = await git(["cat-file", "--batch-all-objects",
    "--batch-check=%(objectname)"], directory);
  return {
    order: Object.keys(sections),
    shallow: sections["shallow-info"],
    objects: listed.split("\n").filter(Boolean).sort(),
  };
}

async function main() {
  const created = await fetch(`${baseUrl}/api/repos`, {
    method: "POST",
    headers: {"content-type": "application/json"},
    body: JSON.stringify({name, default_branch: "main"}),
  });
  same(created.status, 201, "repository create");
  const work = `${workspace}/work`;
  await git(["clone", "-q", remote, work], workspace);
  await git(["config", "core.autocrlf", "false"], work);
  await git(["config", "user.name", "abapGit Tester"], work);
  await git(["config", "user.email", "abapgit@example.test"], work);
  await mkdir(`${work}/src`);
  const commits = [];
  // The timestamp for deepen-since lies between the first and the second.
  const since = 1500000000;
  for (const [index, date] of [1400000000, 1600000000, 1700000000].entries()) {
    await writeFile(`${work}/src/zfoo.prog.abap`, `WRITE ${index}.\n`);
    await writeFile(`${work}/file${index}.txt`, `${index}\n`);
    await git(["add", "."], work);
    await git(["commit", "-q", "-m", `commit ${index}`], work, date);
    commits.push(await git(["rev-parse", "HEAD"], work));
  }
  const [first, second, third] = commits;
  await git(["branch", "stale", first], work);
  await git(["tag", "-a", "v1", "-m", "v1", second], work, since);
  await git(["tag", "light", second], work);
  await git(["push", "-q", "origin", "HEAD:main", "stale", "v1", "light"], work);
  const tag = await git(["rev-parse", "v1"], work);
  const trees = async (...oids) => {
    const found = new Set();
    for (const oid of oids) {
      found.add(await git(["rev-parse", `${oid}^{tree}`], work));
      found.add(await git(["rev-parse", `${oid}:src`], work));
    }
    return [...found];
  };
  const blob = await git(["rev-parse", `${third}:src/zfoo.prog.abap`], work);
  const otherBlob = await git(["rev-parse", `${second}:src/zfoo.prog.abap`], work);
  const tail = ["filter blob:none", "no-progress", "done"];

  // Discovery, checked with abapGit's own expression.
  const discovery = await fetch(`${remote}/info/refs?service=git-upload-pack`, {
    headers: {"git-protocol": "version=2"},
  });
  same(discovery.status, 200, "discovery");
  same(discovery.headers.get("content-type"),
    "application/x-git-upload-pack-advertisement", "discovery content type");
  const advertised = await discovery.text();
  if (!/^[0-9a-f]{4}#/.test(advertised)) throw new Error("discovery has no service header");
  same(advertised, `${pkt("# service=git-upload-pack\n")}0000${pkt("version 2\n")}`
    + `${pkt("agent=hithub\n")}${pkt("ls-refs\n")}${pkt("fetch=shallow filter\n")}0000`, "advertisement");

  // list_branches
  const names = async (args) => (await command("ls-refs", args)).toString()
    .split("\n").map((line) => line.slice(4)).filter(Boolean);
  const heads = [`${third} refs/heads/main`, `${first} refs/heads/stale`];
  const tags = [`${second} refs/tags/light`, `${tag} refs/tags/v1`];
  const all = await names([]);
  same(all[0], `${third} HEAD`, "HEAD is first and carries nothing that was not asked for");
  same(all.slice(1).sort(), [...heads, ...tags].sort(), "every reference");
  same((await names(["ref-prefix refs/heads/"])).sort(), heads.sort(), "branches only");
  same((await names(["peel", "ref-prefix refs/tags/"])).sort(),
    [tags[0], `${tags[1]} peeled:${second}`].sort(), "peeled tags");

  // list_no_blobs and list_no_blobs_multi
  let result = await fetchObjects(["deepen 1", `want ${third}`, ...tail]);
  same(result.order, ["shallow-info", "packfile"], "sections");
  same(result.shallow, [`shallow ${third}`], "one commit deep");
  same(result.objects, [third, ...await trees(third)].sort(), "list_no_blobs");
  result = await fetchObjects(["deepen 1", `want ${third}`, `want ${first}`, ...tail]);
  same(result.shallow.sort(), [`shallow ${third}`, `shallow ${first}`].sort(), "two wants");
  same(result.objects, [third, first, ...await trees(third, first)].sort(), "list_no_blobs_multi");

  // commits_last_days
  result = await fetchObjects([`deepen-since ${since}`, `want ${third}`, ...tail]);
  same(result.order, ["shallow-info", "packfile"], "sections");
  same(result.shallow, [`shallow ${second}`], "cut before the older commit");
  same(result.objects, [third, second, ...await trees(third, second)].sort(), "commits_last_days");
  // A wanted commit is returned even when it is older itself.
  result = await fetchObjects([`deepen-since ${since}`, `want ${third}`, `want ${first}`, ...tail]);
  same(result.shallow, [`shallow ${first}`], "cut after the stale branch");
  same(result.objects, [third, second, first, ...await trees(third, second, first)].sort(),
    "commits_last_days with a stale branch");

  // fetch_blob and fetch_blobs
  result = await fetchObjects([`want ${blob}`, "no-progress", "done"]);
  same(result.order, ["packfile"], "sections without deepen");
  same(result.objects, [blob], "fetch_blob");
  result = await fetchObjects([`want ${blob}`, `want ${otherBlob}`, "no-progress", "done"]);
  same(result.objects, [blob, otherBlob].sort(), "fetch_blobs");
  result = await fetchObjects([`want ${blob}`, ...tail]);
  same(result.objects, [blob], "a wanted blob passes the filter");

  // The v0 branch list, where a ^{} line marks an annotated tag.
  const v0 = async (service) => (await (await fetch(
    `${remote}/info/refs?service=${service}`)).text()).split("\n").map((line) => line.slice(4));
  const upload = await v0("git-upload-pack");
  same(upload[upload.indexOf(tags[1]) + 1], `${second} refs/tags/v1^{}`, "line after the tag");
  same(upload.filter((line) => line.endsWith("^{}")).length, 1, "peeled lines");
  same((await v0("git-receive-pack")).filter((line) => line.endsWith("^{}")).length, 0,
    "peeled lines for receive-pack");
  console.log("abapGit's protocol v2 requests return the expected objects");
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
  if (!healthy) throw new Error("server did not start");
  workspace = await mkdtemp("/tmp/hithub-abapgit-v2-");
  await main();
} catch (error) {
  console.error(error);
  process.exitCode = 1;
} finally {
  child.kill("SIGTERM");
  if (workspace) await rm(workspace, {recursive: true, force: true, maxRetries: 10, retryDelay: 200});
}
