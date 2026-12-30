// Races a native push against a REST merge into the same branch. Whichever
// comes first has to win completely, and the other has to be refused.
import {promisify} from "node:util";
import {execFile, spawn} from "node:child_process";
import {mkdir, mkdtemp, rm, writeFile} from "node:fs/promises";

const run = promisify(execFile);
const port = 3702;
const baseUrl = `http://127.0.0.1:${port}/sap/zhithub`;
const child = spawn(process.execPath, ["server/index.mjs"], {
  env: {...process.env, HITHUB_PORT: String(port)},
  stdio: "inherit",
});
// A merge request starts much faster than a git process, so without a delay
// the merge always wins. The delays are fractions of a measured push.
const delays = [0, 0.5, 0.7, 0.9, 1.1, 3];
let workspace;

async function git(args, cwd) {
  try {
    const {stdout} = await run("git", args, {
      cwd,
      timeout: 30000,
      maxBuffer: 1024 * 1024 * 8,
    });
    return stdout.trim();
  } catch (error) {
    throw new Error(`${error.message}\nstdout: ${error.stdout}\nstderr: ${error.stderr}`);
  }
}

async function request(path, options) {
  const response = await fetch(`${baseUrl}${path}`, options);
  return {status: response.status, body: await response.json()};
}

async function send(method, path, body, status, headers = {}) {
  const result = await request(path, {
    method,
    headers: {"content-type": "application/json", ...headers},
    body: JSON.stringify(body),
  });
  if (status && result.status !== status) {
    throw new Error(`${method} ${path} returned ${result.status} ${JSON.stringify(result.body)}`);
  }
  return result;
}

async function commit(cwd, file, content) {
  await writeFile(`${cwd}/${file}`, content);
  await git(["add", file], cwd);
  await git(["commit", "-q", "-m", content.trim()], cwd);
  return git(["rev-parse", "HEAD"], cwd);
}

async function race(round, delay) {
  const repository = `native-race-${round}`;
  const remote = `${baseUrl}/${repository}.git`;
  const cwd = `${workspace}/${repository}`;
  await send("POST", "/api/repos", {name: repository, default_branch: "main"}, 201);

  // A new repository starts with an initial commit, so build on top of it.
  await mkdir(cwd);
  await git(["clone", "-q", remote, "."], cwd);
  await git(["config", "core.autocrlf", "false"], cwd);
  await git(["config", "user.name", "Merge Tester"], cwd);
  await git(["config", "user.email", "merge@example.test"], cwd);
  const base = await commit(cwd, "README.md", "base\n");
  await git(["push", "-q", "origin", "HEAD:refs/heads/main"], cwd);
  await git(["checkout", "-q", "-b", "racer"], cwd);
  const racer = await commit(cwd, "racer.txt", "racing push\n");
  await git(["checkout", "-q", "-b", "feature", base], cwd);
  const head = await commit(cwd, "README.md", "feature\n");
  const started = performance.now();
  await git(["push", "-q", "origin", "HEAD:refs/heads/feature"], cwd);
  const wait = Math.round((performance.now() - started) * delay);

  const pull = await send("POST", `/api/repos/${repository}/pulls`, {
    source_ref: "refs/heads/feature",
    target_ref: "refs/heads/main",
    base_oid: base,
    head_oid: head,
  }, 201);
  const pullPath = `/api/repos/${repository}/pulls/${pull.body.id}`;
  await send("PATCH", pullPath, {state: "open"}, 200, {"if-match": '"1"'});

  const [merged, pushAccepted] = await Promise.all([
    new Promise((resolve) => setTimeout(resolve, wait)).then(() =>
      send("PUT", `${pullPath}/merge`, {clean: true, expected_head_oid: head})),
    // Being refused is a valid outcome for the push; the checks below decide.
    git(["push", "-q", "origin", "refs/heads/racer:refs/heads/main"], cwd)
      .then(() => true, () => false),
  ]);
  const branches = await request(`/api/repos/${repository}/branches`);
  const target = branches.body.find((item) => item.name === "refs/heads/main");
  if (!target) throw new Error("race target branch disappeared");
  const outcome = `target ${target.oid}, merge ${merged.status}, push accepted ${pushAccepted}`;

  const pushWon = target.oid === racer;
  if (pushWon) {
    if (!pushAccepted || ![409, 412].includes(merged.status)) {
      throw new Error(`the push won but the merge was not refused: ${outcome}`);
    }
  } else if (pushAccepted || merged.status !== 200 || target.oid !== merged.body.commit_oid) {
    throw new Error(`the merge won but the push was not refused: ${outcome}`);
  }

  const clone = `${cwd}/clone`;
  await git(["clone", "-q", remote, clone], cwd);
  await git(["fsck", "--strict"], clone);
  const parents = await git(["show", "-s", "--format=%P", "origin/main"], clone);
  if (parents !== (pushWon ? base : `${base} ${head}`)) {
    throw new Error(`the target has the wrong parents: ${parents}`);
  }
  const winner = pushWon ? "push" : "merge";
  console.log(`Round ${round}: merge sent after ${wait} ms, the ${winner} won`);
  return winner;
}

try {
  let healthy = false;
  for (let attempt = 0; attempt < 100 && !healthy; attempt += 1) {
    try {
      healthy = (await fetch(`${baseUrl}/health`)).ok;
    } catch (_error) {
      await new Promise((resolve) => setTimeout(resolve, 100));
    }
  }
  if (!healthy) throw new Error("race server did not start");
  workspace = await mkdtemp("/tmp/hithub-native-race-");
  const winners = new Set();
  for (const [index, delay] of delays.entries()) {
    winners.add(await race(index + 1, delay));
  }
  if (winners.size !== 2) {
    throw new Error(`only the ${[...winners]} ever won, so half of the race went untested`);
  }
  console.log("Concurrent native push and REST merge produced a safe result");
} catch (error) {
  console.error(error);
  process.exitCode = 1;
} finally {
  child.kill("SIGTERM");
  if (workspace) await rm(workspace, {recursive: true, force: true, maxRetries: 10, retryDelay: 200});
}
