import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import vm from "node:vm";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const pluginDir = path.resolve(__dirname, "..");

const modelSource = fs
  .readFileSync(path.join(pluginDir, "Model.js"), "utf8")
  .replace(/^\.pragma library\s*/m, "");

const Model = {};
vm.runInNewContext(modelSource, Model);
const plain = (v) => JSON.parse(JSON.stringify(v));

const enCatalog = JSON.parse(
  fs.readFileSync(path.join(pluginDir, "i18n/en.json"), "utf8")
);
const strings = {
  t(key) {
    return typeof enCatalog[key] === "string" ? enCatalog[key] : key;
  },
};

// 1. Add, validate, categorize, and set deadlines
{
  assert.deepEqual(plain(Model.DEFAULT_CATEGORIES), ["General", "Work", "Personal"]);
  const now = new Date(2026, 11, 12, 10, 0, 0).getTime();
  let state = [];

  const emptyRes = Model.addTask(state, "   ", "Work", "", now);
  assert.equal(emptyRes.ok, false);
  assert.equal(emptyRes.error, "empty-title");

  const badDateRes = Model.addTask(state, "Ship plugin", "Work", "2026-02-30", now);
  assert.equal(badDateRes.ok, false);
  assert.equal(badDateRes.error, "invalid-deadline");

  const badTimeRes = Model.addTask(state, "Ship plugin", "Work", "2026-12-12 25:00", now);
  assert.equal(badTimeRes.ok, false);
  assert.equal(badTimeRes.error, "invalid-deadline");

  const r1 = Model.addTask(state, "  Pay rent ", "", "2026-12-12", now);
  assert.equal(r1.ok, true);
  assert.equal(r1.task.title, "Pay rent");
  assert.equal(r1.task.category, "General");
  assert.equal(r1.task.deadline, "2026-12-12");
  state = r1.tasks;

  const r2 = Model.addTask(state, "Review PR", "Work", "2026-12-11 18:00", now + 10);
  assert.equal(r2.ok, true);
  assert.equal(r2.task.category, "Work");
  assert.equal(r2.task.deadline, "2026-12-11 18:00");
  state = r2.tasks;

  const r3 = Model.addTask(state, "Buy milk", "Personal", "", now + 20);
  assert.equal(r3.ok, true);
  state = r3.tasks;

  // Sorting: overdue first (Dec 11), then today (Dec 12), then no deadline
  const sorted = Model.sortTasks(state);
  assert.deepEqual(
    plain(sorted.map((t) => t.title)),
    ["Review PR", "Pay rent", "Buy milk"]
  );

  // Category collection & filtering
  assert.deepEqual(plain(Model.collectCategories(state)), ["General", "Personal", "Work"]);
  assert.deepEqual(
    plain(Model.filterTasks(state, "Work", true).map((t) => t.title)),
    ["Review PR"]
  );

  // Stats & deadline statuses
  const refDate = new Date(2026, 11, 12, 10, 0, 0);
  const stats = plain(Model.statsForTasks(state, refDate));
  assert.deepEqual(stats, {
    total: 3,
    pending: 3,
    completed: 0,
    overdue: 1,
    dueToday: 1,
  });
  assert.equal(Model.deadlineStatus("2026-12-11 18:00", false, refDate), "overdue");
  assert.equal(Model.deadlineStatus("2026-12-12", false, refDate), "today");
  assert.equal(Model.deadlineStatus("2026-12-14", false, refDate), "soon");
  assert.equal(Model.deadlineStatus("2026-12-20", false, refDate), "upcoming");

  const dlLabel = Model.formatDeadlineLabel(
    "2026-12-12",
    false,
    () => "Dec 12",
    strings,
    refDate
  );
  assert.equal(dlLabel, "Today");

  // Tick to complete, update, filter hidden, clear done
  const toggled = Model.toggleTaskCompleted(state, r2.task.id, now + 100);
  const doneTask = toggled.find((t) => t.id === r2.task.id);
  assert.equal(doneTask.completed, true);
  assert.equal(doneTask.completedAt, now + 100);
  assert.equal(Model.filterTasks(toggled, "__all__", false).length, 2);

  const edited = Model.updateTask(toggled, r3.task.id, "Buy oat milk", "Personal", "2026-12-13");
  assert.equal(edited.ok, true);
  assert.equal(edited.task.title, "Buy oat milk");
  assert.equal(edited.task.category, "Personal");
  assert.equal(edited.task.deadline, "2026-12-13");

  const cleared = Model.clearCompletedTasks(edited.tasks);
  assert.equal(cleared.length, 2);
  assert.ok(cleared.every((t) => !t.completed));

  const deleted = Model.deleteTask(cleared, r1.task.id);
  assert.equal(deleted.length, 1);
  assert.equal(deleted[0].title, "Buy oat milk");
}

// 2. Serialization, bounds, and malformed input handling
{
  const oversized = "x".repeat(Model.MAX_JSON_BYTES + 10);
  assert.deepEqual(plain(Model.parseTasksJson(oversized)), []);
  assert.deepEqual(plain(Model.parseTasksJson("{not valid json")), []);

  const many = [];
  for (let i = 0; i < Model.MAX_TASKS + 25; i++) {
    many.push({
      id: "id-" + i,
      title: "T".repeat(Model.MAX_TITLE_LEN + 50),
      category: "C".repeat(Model.MAX_CATEGORY_LEN + 20),
      deadline: i % 2 === 0 ? "2026-12-15" : "bad-date",
      completed: false,
      createdAt: 1000 + i,
    });
  }
  const parsed = Model.parseTasksJson(JSON.stringify({ version: 1, tasks: many }));
  assert.equal(parsed.length, Model.MAX_TASKS);
  assert.equal(parsed[0].title.length, Model.MAX_TITLE_LEN);
  assert.equal(parsed[0].category.length, Model.MAX_CATEGORY_LEN);
  assert.equal(parsed[0].deadline, "2026-12-15");
  assert.equal(parsed[1].deadline, "");

  const roundTrip = Model.parseTasksJson(Model.serializeTasks(parsed));
  assert.equal(roundTrip.length, Model.MAX_TASKS);
}

// 3. Markup-shaped input & UI safety checks
{
  const tracker = '<img src="https://example.invalid/tracker"> <b>urgent</b>\nline2';
  const neutralized = Model.neutralizeMarkup(tracker);
  assert.ok(!neutralized.includes("<"));
  assert.ok(!neutralized.includes(">"));
  assert.ok(!neutralized.includes("\n"));

  const added = Model.addTask([], tracker, '<script>alert(1)</script>', "", 1000);
  assert.equal(added.ok, true);
  assert.equal(added.task.title, tracker.replace("\n", " "));

  // Verify QML files use PlainText wrapper rather than bare Text elements
  const panelQml = fs.readFileSync(path.join(pluginDir, "Panel.qml"), "utf8");
  const bareTextMatches = panelQml.match(/(^|[^\w.])Text\s*\{/gm);
  assert.equal(bareTextMatches, null, "Panel.qml must use PlainText instead of bare Text");

  const plainTextQml = fs.readFileSync(path.join(pluginDir, "PlainText.qml"), "utf8");
  assert.ok(plainTextQml.includes("textFormat: Text.PlainText"));

  // Verify dynamic tooltip / hero bindings pass through neutralizeMarkup
  assert.ok(panelQml.includes("tooltipText: Model.neutralizeMarkup(root.barTooltipText)"));
  assert.ok(panelQml.includes("meta: Model.neutralizeMarkup(root.heroMetaText)"));
  assert.ok(panelQml.includes("detail: Model.neutralizeMarkup(root.heroDetailText)"));

  // Verify onLoadFailed never overwrites unreadable task files and writes stay blocked until loaded
  assert.equal(Model.isValidTasksJson(""), true);
  assert.equal(Model.isValidTasksJson("[]"), true);
  assert.equal(Model.isValidTasksJson('{"version":1,"tasks":[]}'), true);
  assert.equal(Model.isValidTasksJson("{bad json"), false);
  assert.equal(Model.isValidTasksJson('{"unexpected":true}'), false);
  assert.equal(Model.isValidTasksJson("x".repeat(Model.MAX_JSON_BYTES + 10)), false);

  assert.ok(panelQml.includes("property bool storageLoaded: false"));
  assert.ok(panelQml.includes("property bool storageWriteBlocked: true"));
  assert.ok(panelQml.includes("readonly property bool canWriteStorage: root.storageReady && root.storageLoaded && !root.storageWriteBlocked"));
  assert.ok(panelQml.includes("if (!root.canWriteStorage)"));
  assert.ok(panelQml.includes("if (!Model.isValidTasksJson(raw))"));
  assert.ok(panelQml.includes("error === FileViewError.FileNotFound"));
  const fileChangedBlock = panelQml.match(/onFileChanged:\s*\{[\s\S]*?\n\s*\}/);
  assert.ok(fileChangedBlock && fileChangedBlock[0].includes("root.storageLoaded = false"), "onFileChanged must block writes during reload");
  const loadFailedBlock = panelQml.match(/onLoadFailed:\s*function\(error\)\s*\{[\s\S]*?\n\s*\}/);
  assert.ok(loadFailedBlock, "onLoadFailed handler must accept error parameter");
  assert.ok(!loadFailedBlock[0].includes("setText("), "onLoadFailed must not write to tasksFile");
}

console.log("All Taskit model and UI safety tests passed.");
