// Guards the parts of site.yaml that decide who can see or change what. CloudFormation
// isn't run here: these read the template's text.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const yaml = readFileSync(join(here, "site.yaml"), "utf8");
const has = (pattern, message) => assert.match(yaml, pattern, message);

test("the bucket is private, encrypted, versioned and kept if the stack is deleted", () => {
  has(/BlockPublicAcls: true/);
  has(/BlockPublicPolicy: true/);
  has(/IgnorePublicAcls: true/);
  has(/RestrictPublicBuckets: true/);
  has(/SSEAlgorithm: AES256/);
  has(/Status: Enabled/); // versioning
  has(/DeletionPolicy: Retain/);
  has(/UpdateReplacePolicy: Retain/);
});

test("only this CloudFront distribution may read the bucket, and only over TLS", () => {
  has(/Service: cloudfront\.amazonaws\.com/);
  has(/AWS:SourceArn: !Sub arn:aws:cloudfront::\$\{AWS::AccountId\}:distribution\/\$\{Distribution\}/);
  has(/aws:SecureTransport: false/);
  // A wildcard principal is only safe on a Deny (the TLS rule), never on an Allow.
  for (const wildcard of yaml.matchAll(/Principal: "?\*"?\s*$/gm)) {
    assert.match(yaml.slice(Math.max(0, wildcard.index - 80), wildcard.index), /Effect: Deny/, "public principal on an Allow");
  }
});

test("CloudFront signs its requests to the bucket and sends visitors to HTTPS", () => {
  has(/Type: AWS::CloudFront::OriginAccessControl/);
  has(/SigningBehavior: always/);
  has(/ViewerProtocolPolicy: redirect-to-https/);
  has(/DefaultRootObject: index\.html/);
});

test("a free-plan web ACL can be passed in, and is optional", () => {
  has(/WebAclArn:/);
  has(/HasWebAcl:/);
  has(/WebACLId: !If \[HasWebAcl, !Ref WebAclArn, !Ref "AWS::NoValue"\]/);
});

test("GitHub can sign in to the deploy role from this repo's main branch only", () => {
  has(/token\.actions\.githubusercontent\.com:aud: sts\.amazonaws\.com/);
  has(/token\.actions\.githubusercontent\.com:sub: !Sub repo:\$\{GitHubRepo\}:ref:refs\/heads\/main$/m);
  // The repo's sign-in subject uses names plus numeric ids, so a renamed or recreated repo can't match.
  has(/Default: FishOfPitt116@25044471\/fish-baseball-analytics@1485254190/);
});

test("the deploy role can upload, clear the cache and look up the stack, nothing more", () => {
  const actions = [...yaml.matchAll(/^\s+- ((?:s3|cloudfront|cloudformation|iam|sts)[:\w*]*)\s*$/gm)].map((m) => m[1]).sort();
  assert.deepEqual(actions, ["cloudformation:DescribeStacks", "cloudfront:CreateInvalidation", "s3:PutObject"]);
  assert.doesNotMatch(yaml, /Resource: "?\*"?\s*$/m, "no resource wildcard");
});

test("it reports what publishing needs", () => {
  for (const name of ["BucketName", "DistributionId", "SiteUrl", "DeployRoleArn"]) has(new RegExp(`^  ${name}:`, "m"));
});
