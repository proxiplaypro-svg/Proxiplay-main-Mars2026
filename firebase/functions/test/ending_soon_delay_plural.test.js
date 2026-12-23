const test = require("node:test");
const assert = require("node:assert/strict");

process.env.GCLOUD_PROJECT = process.env.GCLOUD_PROJECT || "demo-proxiplay";
const {_testHelpers} = require("../index.js");

test("fin d'un jeu suivi : « 1 jour », « 2 jours » (point 14 de la 1.1.5)", () => {
  assert.equal(_testHelpers.formatEndingSoonDelay(0), "0 jour");
  assert.equal(_testHelpers.formatEndingSoonDelay(1), "1 jour");
  assert.equal(_testHelpers.formatEndingSoonDelay(2), "2 jours");
  assert.equal(_testHelpers.formatEndingSoonDelay(7), "7 jours");
});
