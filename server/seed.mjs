// Test data for the local server, no application logic.
//
// HITHUB_EMPTY_REPOSITORY creates a repository without any commits and
// HITHUB_FIXTURE_REPOSITORY one with two branches and a tag. The rows are
// written straight to the database, so the object IDs are the same on every
// run and the tests can rely on them.
import {createHash} from "node:crypto";

const REPOSITORY_NAME = /^[A-Za-z0-9._-]+$/;

export async function seedDatabase(database, environment) {
  const emptyRepository = environment.HITHUB_EMPTY_REPOSITORY;
  if (emptyRepository && REPOSITORY_NAME.test(emptyRepository)) {
    await database.execute([
      repositoryRow("seed-empty", emptyRepository, ""),
    ]);
  }
  const fixtureRepository = environment.HITHUB_FIXTURE_REPOSITORY;
  if (fixtureRepository && REPOSITORY_NAME.test(fixtureRepository)) {
    await database.execute(fixtureRows("seed-branch", fixtureRepository));
  }
}

function fixtureRows(repositoryId, name) {
  const blobMain = gitObject("blob", "hello\n");
  const treeMain = readmeTree(blobMain);
  const commitMain = gitObject("commit",
    `tree ${treeMain.oid}\nauthor Alice <alice@example.com> 0 +0000\n` +
    `committer Alice <alice@example.com> 0 +0000\n\nmain\n`);
  const blobFeature = gitObject("blob", "feature\n");
  const treeFeature = readmeTree(blobFeature);
  const commitFeature = gitObject("commit",
    `tree ${treeFeature.oid}\nparent ${commitMain.oid}\n` +
    `author Alice <alice@example.com> 1 +0000\n` +
    `committer Alice <alice@example.com> 1 +0000\n\nfeature\n`);
  const tag = gitObject("tag",
    `object ${commitMain.oid}\ntype commit\ntag v1\n` +
    `tagger Alice <alice@example.com> 0 +0000\n\nv1\n`);
  const objects = [
    blobMain, treeMain, commitMain, blobFeature, treeFeature, commitFeature, tag,
  ];
  return [
    repositoryRow(repositoryId, name, "fixture"),
    ...objects.map((object) => objectRow(repositoryId, object)),
    referenceRow(repositoryId, "refs/heads/main", commitMain),
    referenceRow(repositoryId, "refs/heads/feature", commitFeature),
    referenceRow(repositoryId, "refs/tags/v1", tag),
  ];
}

function gitObject(type, content) {
  const payload = Buffer.from(content);
  const oid = createHash("sha1")
    .update(`${type} ${payload.length}\0`)
    .update(payload)
    .digest("hex");
  return {type, payload, oid};
}

function readmeTree(blob) {
  return gitObject("tree", Buffer.concat([
    Buffer.from("100644 README\0"), Buffer.from(blob.oid, "hex"),
  ]));
}

function repositoryRow(id, name, description) {
  return `INSERT INTO zhi_repository
    (id, name, description, default_branch, version, deleted)
    VALUES ('${id}', '${name}', '${description}', 'main', 1, '')`;
}

function objectRow(repositoryId, {type, payload, oid}) {
  return `INSERT INTO zhi_object
    (repository_id, algorithm, oid, object_type, object_size, payload)
    VALUES ('${repositoryId}', 'sha1', '${oid}', '${type}',
      ${payload.length}, '${payload.toString("hex").toUpperCase()}')`;
}

function referenceRow(repositoryId, name, {oid}) {
  return `INSERT INTO zhi_reference
    (repository_id, ref_name, algorithm, oid, symbolic_target, version)
    VALUES ('${repositoryId}', '${name}', 'sha1', '${oid}', '', 1)`;
}
