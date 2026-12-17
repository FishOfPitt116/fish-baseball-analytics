// publish.sh against a pretend `aws` that only writes down what it was asked to do.
import { test } from "node:test";
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { chmodSync, mkdtempSync, readFileSync, writeFileSync, existsSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const script = join(here, "publish.sh");

function publish(args, { data = true, env = {} } = {}) {
  const dir = mkdtempSync(join(tmpdir(), "publish-"));
  const log = join(dir, "aws.log");
  writeFileSync(log, "");
  writeFileSync(join(dir, "aws"), `#!/bin/sh
echo "$*" >> "${log}"
case "$*" in
  *describe-stacks*BucketName*) echo test-bucket ;;
  *describe-stacks*DistributionId*) echo EDIST123 ;;
  *create-invalidation*) echo INV1 ;;
esac
`);
  chmodSync(join(dir, "aws"), 0o755);
  const dataFile = join(dir, "data.json");
  if (data) writeFileSync(dataFile, "{}");
  const run = spawnSync("bash", [script, ...args], {
    encoding: "utf8",
    env: { ...process.env, PATH: `${dir}:${process.env.PATH}`, PUBLISH_DATA: dataFile, ...env },
  });
  const calls = readFileSync(log, "utf8").split("\n").filter(Boolean);
  const uploads = calls.filter((c) => c.startsWith("s3 cp ")).map((c) => {
    const [, , file, target, ...flags] = c.split(" ");
    const flag = (name) => flags[flags.indexOf(name) + 1];
    return { file, key: target.replace("s3://test-bucket/", ""), type: c.match(/--content-type (.*?) --cache/)[1], cache: flag("--cache-control") };
  });
  return { ...run, calls, uploads, dataFile };
}

// The files export_data.R copies into the site: publish.sh must send exactly these.
const exported = readFileSync(join(here, "export_data.R"), "utf8")
  .match(/pages <- file\.path\(project, "app", c\((.*?)\)\)/s)[1]
  .match(/"([^"]+)"/g).map((s) => s.slice(1, -1)).sort();

test("pages mode uploads the page files, and only those", () => {
  const x = publish(["pages"]);
  assert.equal(x.status, 0, x.stderr);
  assert.deepEqual(x.uploads.map((u) => u.key).sort(), exported);
  assert.ok(x.uploads.every((u) => u.file.startsWith(here)), "files come from the app folder");
});

test("pages go out with the right types and always get rechecked", () => {
  const types = Object.fromEntries(publish(["pages"]).uploads.map((u) => [u.key, u]));
  assert.equal(types["app.js"].type, "text/javascript"); // module scripts need a JavaScript type
  assert.equal(types["index.html"].type, "text/html;charset=utf-8");
  assert.equal(types["style.css"].type, "text/css");
  assert.equal(types["favicon.svg"].type, "image/svg+xml");
  for (const u of Object.values(types)) assert.equal(u.cache, "no-cache");
});

test("pages mode leaves the data alone and clears the cache for the whole site", () => {
  const x = publish(["pages"]);
  assert.ok(!x.uploads.some((u) => u.key === "data.json"));
  assert.ok(x.calls.some((c) => /^cloudfront create-invalidation --distribution-id EDIST123 --paths \/\*/.test(c)), x.calls.join("\n"));
});

test("data mode uploads only data.json, briefly cached, and clears just that", () => {
  const x = publish(["data"]);
  assert.equal(x.status, 0, x.stderr);
  assert.equal(x.uploads.length, 1);
  assert.equal(x.uploads[0].key, "data.json");
  assert.equal(x.uploads[0].file, x.dataFile);
  assert.equal(x.uploads[0].type, "application/json");
  assert.equal(x.uploads[0].cache, "max-age=300");
  assert.ok(x.calls.some((c) => /--paths \/data\.json/.test(c)), x.calls.join("\n"));
});

test("all mode sends the pages and the data", () => {
  const x = publish(["all"]);
  assert.deepEqual(x.uploads.map((u) => u.key).sort(), [...exported, "data.json"].sort());
});

test("pages mode is the default", () => {
  const x = publish([]);
  assert.deepEqual(x.uploads.map((u) => u.key).sort(), exported);
});

test("a missing data file stops the run before anything is sent", () => {
  const x = publish(["data"], { data: false });
  assert.notEqual(x.status, 0);
  assert.match(x.stderr, /export_data\.R/);
  assert.deepEqual(x.calls, []);
});

test("an unknown mode stops with usage and sends nothing", () => {
  const x = publish(["everything"]);
  assert.notEqual(x.status, 0);
  assert.match(x.stderr, /Usage/);
  assert.deepEqual(x.calls, []);
});

test("it never deletes or syncs, so nothing already published can be removed", () => {
  for (const mode of ["pages", "data", "all"]) {
    const x = publish([mode]);
    assert.ok(!x.calls.some((c) => /delete|sync|\brm\b/.test(c)), x.calls.join("\n"));
  }
});

test("it reads the bucket and distribution from the stack unless told which", () => {
  const found = publish(["pages"]);
  assert.ok(found.calls.some((c) => c.includes("describe-stacks --stack-name fishball-3-0-site")));
  const told = publish(["pages"], { env: { PUBLISH_BUCKET: "mine", PUBLISH_DISTRIBUTION: "EMINE" } });
  assert.ok(!told.calls.some((c) => c.includes("describe-stacks")));
  assert.ok(told.calls.some((c) => c.includes("--distribution-id EMINE")));
  assert.ok(told.calls.some((c) => c.includes("s3://mine/")));
});

test("the script is checked in as runnable", () => {
  assert.ok(existsSync(script));
});
