import {promisify} from "node:util";
import {execFile} from "node:child_process";
import {mkdir, mkdtemp, rm, writeFile} from "node:fs/promises";
import {spawn} from "node:child_process";

const run = promisify(execFile);
const port = 3701;
const repository = "native-rest-merge-repository";
const remote = `http://127.0.0.1:${port}/${repository}.git`;
const child = spawn(process.execPath, ["server/index.mjs"], {
  env: {...process.env, HITHUB_PORT: String(port)},
  stdio: "inherit",
});
let workspace;

async function git(args, cwd) {
  try {
    return await run("git", args, {
      cwd,
      timeout: 30000,
      maxBuffer: 1024 * 1024 * 8,
    });
  } catch (error) {
    throw new Error(`${error.message}\nstdout: ${error.stdout}\nstderr: ${error.stderr}`);
  }
}

async function request(path, options) {
  const response = await fetch(`http://127.0.0.1:${port}${path}`, options);
  const body = await response.json();
  return {response, body};
}

async function pushAndVerify(ref, oid) {
  await git(["push", "-q", "origin", `HEAD:${ref}`], workspace);
  const listed = await request(`/api/repos/${repository}/branches`);
  if (listed.response.status !== 200
      || !listed.body.some((item) => item.name === ref && item.oid === oid)) {
    throw new Error(`native push did not persist ${ref}`);
  }
}

async function openPullRequest(sourceRef, baseOid, headOid) {
  const pull = await request(`/api/repos/${repository}/pulls`, {
    method: "POST",
    headers: {"content-type": "application/json"},
    body: JSON.stringify({
      source_ref: sourceRef,
      target_ref: "refs/heads/main",
      base_oid: baseOid,
      head_oid: headOid,
    }),
  });
  if (pull.response.status !== 201 || pull.body?.state !== "draft"
      || !/^[0-9]+$/.test(pull.body?.id || "")) {
    throw new Error("REST pull-request creation failed");
  }
  const pullId = pull.body.id;
  const ready = await request(
    `/api/repos/${repository}/pulls/${pullId}`,
    {
      method: "PATCH",
      headers: {"content-type": "application/json", "if-match": '"1"'},
      body: JSON.stringify({state: "open"}),
    },
  );
  if (ready.response.status !== 200 || ready.body?.state !== "open") {
    throw new Error("REST pull-request ready transition failed");
  }
  return pullId;
}

try {
  let healthy = false;
  for (let attempt = 0; attempt < 50; attempt += 1) {
    try {
      healthy = (await fetch(`http://127.0.0.1:${port}/health`)).ok;
      if (healthy) break;
    } catch (_error) {
      await new Promise((resolve) => setTimeout(resolve, 100));
    }
  }
  if (!healthy) throw new Error("merge server did not start");
  const created = await request("/api/repos", {
    method: "POST",
    headers: {"content-type": "application/json"},
    body: JSON.stringify({name: repository, default_branch: "main"}),
  });
  if (created.response.status !== 201) {
    throw new Error(`repository create returned ${created.response.status}`);
  }

  workspace = await mkdtemp("/tmp/hithub-native-rest-merge-");
  await git(["-c", "protocol.version=0", "clone", "-q", remote, "."], workspace);
  await git(["config", "core.autocrlf", "false"], workspace);
  await git(["config", "protocol.version", "0"], workspace);
  await git(["config", "user.name", "Merge Tester"], workspace);
  await git(["config", "user.email", "merge@example.test"], workspace);
  await mkdir(`${workspace}/src/deep`, {recursive: true});
  await writeFile(`${workspace}/README.md`, "base\n");
  await writeFile(`${workspace}/src/a.txt`, "a\n");
  await writeFile(`${workspace}/src/deep/b.txt`, "b\n");
  await writeFile(`${workspace}/src/deep.txt`, "sorts before the directory\n");
  await git(["add", "."], workspace);
  await git(["commit", "-q", "-m", "base"], workspace);
  const fork = (await git(["rev-parse", "HEAD"], workspace)).stdout.trim();
  await pushAndVerify("refs/heads/main", fork);
  await git(["checkout", "-q", "-b", "feature"], workspace);
  await writeFile(`${workspace}/README.md`, "rest merged feature\n");
  await writeFile(`${workspace}/src/deep/b.txt`, "b from feature\n");
  await git(["add", "."], workspace);
  await git(["commit", "-q", "-m", "feature"], workspace);
  const head = (await git(["rev-parse", "HEAD"], workspace)).stdout.trim();
  await pushAndVerify("refs/heads/feature", head);

  // main moves on after the branches diverged; the merge has to keep that.
  await git(["checkout", "-q", "main"], workspace);
  await writeFile(`${workspace}/src/a.txt`, "a from main\n");
  await writeFile(`${workspace}/main.txt`, "main only\n");
  await git(["add", "."], workspace);
  await git(["commit", "-q", "-m", "main moves on"], workspace);
  const base = (await git(["rev-parse", "HEAD"], workspace)).stdout.trim();
  await pushAndVerify("refs/heads/main", base);
  await git(["checkout", "-q", "--detach"], workspace);
  await git(["merge", "-q", "--no-ff", "-m", "reference merge", head], workspace);
  const expectedTree = (await git(["rev-parse", "HEAD^{tree}"], workspace)).stdout.trim();

  const pullId = await openPullRequest("refs/heads/feature", base, head);
  const merged = await request(
    `/api/repos/${repository}/pulls/${pullId}/merge`,
    {
      method: "PUT",
      headers: {"content-type": "application/json"},
      body: JSON.stringify({clean: true, expected_head_oid: head}),
    },
  );
  if (merged.response.status !== 200 || typeof merged.body?.commit_oid !== "string") {
    throw new Error(`REST merge returned ${merged.response.status}`);
  }
  const retried = await request(
    `/api/repos/${repository}/pulls/${pullId}/merge`,
    {
      method: "PUT",
      headers: {"content-type": "application/json"},
      body: JSON.stringify({clean: true, expected_head_oid: head}),
    },
  );
  if (retried.response.status !== 200
      || retried.body?.merge_id !== merged.body.merge_id
      || retried.body?.commit_oid !== merged.body.commit_oid) {
    throw new Error(`repeated REST merge did not replay one merge result: first=${JSON.stringify(merged.body)} second=${retried.response.status} ${JSON.stringify(retried.body)}`);
  }

  const clone = `${workspace}/clone`;
  await git(["-c", "protocol.version=0", "clone", "-q", remote, clone], workspace);
  const mergedOid = (await git(["rev-parse", "refs/remotes/origin/main"], clone)).stdout.trim();
  const parents = (await git(["show", "-s", "--format=%P", mergedOid], clone)).stdout.trim().split(/\s+/);
  if (mergedOid !== merged.body.commit_oid || parents.length !== 2
      || !parents.includes(base) || !parents.includes(head)) {
    throw new Error("native clone did not validate the REST-created merge commit");
  }
  const mergedTree = (await git(["rev-parse", `${mergedOid}^{tree}`], clone)).stdout.trim();
  if (mergedTree !== expectedTree) {
    throw new Error(`merged tree ${mergedTree} differs from native Git's ${expectedTree}`);
  }
  await git(["fsck", "--strict"], clone);

  // Both sides change README.md: the merge is refused and main stays put.
  await git(["checkout", "-q", "-b", "conflict", fork], workspace);
  await writeFile(`${workspace}/README.md`, "conflicting\n");
  await git(["add", "."], workspace);
  await git(["commit", "-q", "-m", "conflict"], workspace);
  const conflictHead = (await git(["rev-parse", "HEAD"], workspace)).stdout.trim();
  await pushAndVerify("refs/heads/conflict", conflictHead);
  const conflictId = await openPullRequest("refs/heads/conflict", mergedOid, conflictHead);
  const refused = await request(
    `/api/repos/${repository}/pulls/${conflictId}/merge`,
    {
      method: "PUT",
      headers: {"content-type": "application/json"},
      body: JSON.stringify({clean: true, expected_head_oid: conflictHead}),
    },
  );
  if (refused.response.status !== 409
      || refused.body?.detail !== "merge conflict in README.md") {
    throw new Error(`conflicting merge returned ${refused.response.status} ${JSON.stringify(refused.body)}`);
  }
  const after = await request(`/api/repos/${repository}/branches`);
  if (!after.body.some((item) => item.name === "refs/heads/main" && item.oid === mergedOid)) {
    throw new Error("a refused merge moved main");
  }
  console.log("Native Git validated the REST-created merge and conflict refusal");
} finally {
  child.kill("SIGTERM");
  if (workspace) await rm(workspace, {recursive: true, force: true});
}
