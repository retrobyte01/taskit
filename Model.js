.pragma library

var MAX_TASKS = 200;
var MAX_CATEGORIES = 30;
var MAX_TITLE_LEN = 160;
var MAX_CATEGORY_LEN = 32;
var MAX_JSON_BYTES = 131072;
var DEFAULT_CATEGORY = "General";
var DEFAULT_CATEGORIES = ["General", "Work", "Personal"];

function stripControlChars(value, maxLen) {
  var s = String(value === undefined || value === null ? "" : value);
  s = s.replace(/[\u0000-\u001F\u007F]/g, " ");
  s = s.replace(/\s+/g, " ").trim();
  if (typeof maxLen === "number" && maxLen > 0 && s.length > maxLen) {
    s = s.slice(0, maxLen).trim();
  }
  return s;
}

// Neutralize angle-bracket markup before passing dynamic text to any
// external/shared component whose Text format cannot be verified as PlainText.
function neutralizeMarkup(value) {
  return stripControlChars(value, 256)
    .replace(/</g, "\u2039")
    .replace(/>/g, "\u203A");
}

function normalizeTitle(value) {
  return stripControlChars(value, MAX_TITLE_LEN);
}

function normalizeCategory(value) {
  var clean = stripControlChars(value, MAX_CATEGORY_LEN);
  return clean !== "" ? clean : DEFAULT_CATEGORY;
}

function pad2(n) {
  return n < 10 ? "0" + n : String(n);
}

function formatIsoDate(date) {
  return date.getFullYear() + "-" + pad2(date.getMonth() + 1) + "-" + pad2(date.getDate());
}

// Parses "YYYY-MM-DD" or "YYYY-MM-DD HH:MM" (or with 'T') strictly as local time.
// Returns null if invalid, or { canonical, year, month, day, hour, minute, hasTime, timestamp }.
function parseDeadline(value) {
  var s = stripControlChars(value, 32);
  if (s === "") return null;

  var match = s.match(/^(\d{4})-(\d{2})-(\d{2})(?:[ T](\d{2}):(\d{2}))?$/);
  if (!match) return null;

  var year = parseInt(match[1], 10);
  var month = parseInt(match[2], 10);
  var day = parseInt(match[3], 10);
  var hasTime = match[4] !== undefined && match[5] !== undefined;
  var hour = hasTime ? parseInt(match[4], 10) : 23;
  var minute = hasTime ? parseInt(match[5], 10) : 59;

  if (year < 1970 || year > 2100) return null;
  if (month < 1 || month > 12 || day < 1 || day > 31) return null;
  if (hasTime && (hour < 0 || hour > 23 || minute < 0 || minute > 59)) return null;

  var d = new Date(year, month - 1, day, hour, minute, hasTime ? 0 : 59, 999);
  if (
    isNaN(d.getTime()) ||
    d.getFullYear() !== year ||
    d.getMonth() !== month - 1 ||
    d.getDate() !== day
  ) {
    return null;
  }

  var canonical = year + "-" + pad2(month) + "-" + pad2(day) + (hasTime ? " " + pad2(hour) + ":" + pad2(minute) : "");
  return {
    canonical: canonical,
    year: year,
    month: month,
    day: day,
    hour: hour,
    minute: minute,
    hasTime: hasTime,
    timestamp: d.getTime()
  };
}

function isDeadlineInputValid(value) {
  var s = stripControlChars(value, 32);
  return s === "" || parseDeadline(s) !== null;
}

function normalizeDeadline(value) {
  var parsed = parseDeadline(value);
  return parsed ? parsed.canonical : "";
}

function presetDeadline(kind, nowDate) {
  var base = nowDate ? new Date(nowDate.getTime()) : new Date();
  var day = new Date(base.getFullYear(), base.getMonth(), base.getDate(), 12, 0, 0, 0);
  if (kind === "none") return "";
  if (kind === "today") return formatIsoDate(day);
  if (kind === "tomorrow") {
    day.setDate(day.getDate() + 1);
    return formatIsoDate(day);
  }
  if (kind === "3d") {
    day.setDate(day.getDate() + 3);
    return formatIsoDate(day);
  }
  if (kind === "1w") {
    day.setDate(day.getDate() + 7);
    return formatIsoDate(day);
  }
  return "";
}

function startOfDayMs(date) {
  return new Date(date.getFullYear(), date.getMonth(), date.getDate(), 0, 0, 0, 0).getTime();
}

function deadlineStatus(deadlineStr, completed, nowDate) {
  if (completed) return "done";
  var parsed = parseDeadline(deadlineStr);
  if (!parsed) return "none";

  var now = nowDate || new Date();
  var nowMs = now.getTime();
  if (parsed.timestamp < nowMs) return "overdue";

  var todayStart = startOfDayMs(now);
  var targetStart = new Date(parsed.year, parsed.month - 1, parsed.day, 0, 0, 0, 0).getTime();
  var diffDays = Math.round((targetStart - todayStart) / 86400000);

  if (diffDays === 0) return "today";
  if (diffDays <= 2) return "soon";
  return "upcoming";
}

function formatTimePart(hour, minute) {
  return pad2(hour) + ":" + pad2(minute);
}

function formatDeadlineLabel(deadlineStr, completed, formatShortDateFn, stringsObj, nowDate) {
  var parsed = parseDeadline(deadlineStr);
  if (!parsed) return "";

  var now = nowDate || new Date();
  var todayStart = startOfDayMs(now);
  var targetMidday = new Date(parsed.year, parsed.month - 1, parsed.day, 12, 0, 0, 0);
  var targetStart = new Date(parsed.year, parsed.month - 1, parsed.day, 0, 0, 0, 0).getTime();
  var diffDays = Math.round((targetStart - todayStart) / 86400000);
  var timeStr = parsed.hasTime ? formatTimePart(parsed.hour, parsed.minute) : "";
  var dateStr = typeof formatShortDateFn === "function"
    ? formatShortDateFn(targetMidday)
    : formatIsoDate(targetMidday);

  var t = stringsObj && typeof stringsObj.t === "function"
    ? function(k) { return stringsObj.t(k); }
    : function(k) { return k; };

  var status = deadlineStatus(deadlineStr, completed, now);
  if (status === "overdue") {
    var baseLabel = diffDays === 0 && timeStr !== "" ? timeStr : dateStr;
    return t("deadline.overdue").replace("%1", baseLabel);
  }
  if (diffDays === 0) {
    return parsed.hasTime ? t("deadline.todayTime").replace("%1", timeStr) : t("deadline.today");
  }
  if (diffDays === 1) {
    return parsed.hasTime ? t("deadline.tomorrowTime").replace("%1", timeStr) : t("deadline.tomorrow");
  }
  return parsed.hasTime ? dateStr + " " + timeStr : dateStr;
}

function makeTaskId(nowMs, seq) {
  var ts = typeof nowMs === "number" && isFinite(nowMs) ? Math.floor(nowMs) : Date.now();
  var n = typeof seq === "number" && isFinite(seq) ? Math.floor(seq) : Math.floor(Math.random() * 100000);
  return "t_" + ts.toString(36) + "_" + n.toString(36);
}

function sanitizeTask(raw, fallbackNowMs) {
  if (!raw || typeof raw !== "object") return null;
  var title = normalizeTitle(raw.title);
  if (title === "") return null;

  var now = typeof fallbackNowMs === "number" && isFinite(fallbackNowMs) ? fallbackNowMs : Date.now();
  var id = stripControlChars(raw.id, 48).replace(/[^A-Za-z0-9_-]/g, "");
  if (id === "") id = makeTaskId(now, Math.floor(Math.random() * 100000));

  var createdAt = typeof raw.createdAt === "number" && isFinite(raw.createdAt) && raw.createdAt > 0
    ? Math.floor(raw.createdAt)
    : now;
  var completed = raw.completed === true;
  var completedAt = completed && typeof raw.completedAt === "number" && isFinite(raw.completedAt) && raw.completedAt > 0
    ? Math.floor(raw.completedAt)
    : (completed ? now : 0);

  return {
    id: id,
    title: title,
    category: normalizeCategory(raw.category),
    deadline: normalizeDeadline(raw.deadline),
    completed: completed,
    createdAt: createdAt,
    completedAt: completedAt
  };
}

function isValidTasksJson(rawText) {
  if (typeof rawText !== "string") return false;
  if (rawText.length > MAX_JSON_BYTES) return false;
  if (rawText.trim() === "") return true;

  var parsed;
  try {
    parsed = JSON.parse(rawText);
  } catch (e) {
    return false;
  }

  return Array.isArray(parsed)
    || (parsed !== null && typeof parsed === "object" && Array.isArray(parsed.tasks));
}

function parseTasksJson(rawText, nowMs) {
  if (typeof rawText !== "string" || rawText.length === 0) return [];
  if (rawText.length > MAX_JSON_BYTES) return [];

  var parsed;
  try {
    parsed = JSON.parse(rawText);
  } catch (e) {
    return [];
  }

  var list = Array.isArray(parsed)
    ? parsed
    : (parsed && typeof parsed === "object" && Array.isArray(parsed.tasks) ? parsed.tasks : []);

  var out = [];
  var seenIds = Object.create(null);
  var now = typeof nowMs === "number" && isFinite(nowMs) ? nowMs : Date.now();

  for (var i = 0; i < list.length && out.length < MAX_TASKS; i++) {
    var item = sanitizeTask(list[i], now + i);
    if (!item) continue;
    if (seenIds[item.id]) {
      item.id = makeTaskId(now, i + out.length);
    }
    seenIds[item.id] = true;
    out.push(item);
  }
  return out;
}

function serializeTasks(tasks) {
  var list = Array.isArray(tasks) ? tasks.slice(0, MAX_TASKS) : [];
  var out = [];
  for (var i = 0; i < list.length; i++) {
    var clean = sanitizeTask(list[i]);
    if (clean) out.push(clean);
  }
  return JSON.stringify({ version: 1, tasks: out }, null, 2) + "\n";
}

function sortTasks(tasks) {
  var copy = Array.isArray(tasks) ? tasks.slice() : [];
  copy.sort(function(a, b) {
    if (a.completed !== b.completed) return a.completed ? 1 : -1;
    if (a.completed && b.completed) {
      if (a.completedAt !== b.completedAt) return b.completedAt - a.completedAt;
      return b.createdAt - a.createdAt;
    }

    var pa = parseDeadline(a.deadline);
    var pb = parseDeadline(b.deadline);
    if (pa && pb) {
      if (pa.timestamp !== pb.timestamp) return pa.timestamp - pb.timestamp;
    } else if (pa && !pb) {
      return -1;
    } else if (!pa && pb) {
      return 1;
    }
    return b.createdAt - a.createdAt;
  });
  return copy;
}

function collectCategories(tasks) {
  var counts = Object.create(null);
  var list = Array.isArray(tasks) ? tasks : [];
  for (var i = 0; i < list.length; i++) {
    var cat = normalizeCategory(list[i].category);
    counts[cat] = (counts[cat] || 0) + 1;
  }

  var categories = Object.keys(counts);
  categories.sort(function(a, b) {
    if (a === DEFAULT_CATEGORY && b !== DEFAULT_CATEGORY) return -1;
    if (b === DEFAULT_CATEGORY && a !== DEFAULT_CATEGORY) return 1;
    return a.localeCompare(b);
  });
  return categories.slice(0, MAX_CATEGORIES);
}

function composerCategorySuggestions(tasks) {
  var seen = Object.create(null);
  var out = [];
  var i;
  for (i = 0; i < DEFAULT_CATEGORIES.length; i++) {
    var def = DEFAULT_CATEGORIES[i];
    if (!seen[def]) {
      seen[def] = true;
      out.push(def);
    }
  }
  var used = collectCategories(tasks);
  for (i = 0; i < used.length && out.length < MAX_CATEGORIES; i++) {
    if (!seen[used[i]]) {
      seen[used[i]] = true;
      out.push(used[i]);
    }
  }
  return out;
}

function filterTasks(tasks, selectedCategory, showCompleted) {
  var sorted = sortTasks(tasks);
  var activeFilter = stripControlChars(selectedCategory, MAX_CATEGORY_LEN);
  var includeDone = showCompleted !== false;
  var out = [];
  for (var i = 0; i < sorted.length; i++) {
    var task = sorted[i];
    if (!includeDone && task.completed) continue;
    if (activeFilter !== "" && activeFilter !== "__all__" && task.category !== activeFilter) continue;
    out.push(task);
  }
  return out;
}

function statsForTasks(tasks, nowDate) {
  var list = Array.isArray(tasks) ? tasks : [];
  var pending = 0;
  var completed = 0;
  var overdue = 0;
  var dueToday = 0;
  for (var i = 0; i < list.length; i++) {
    var t = list[i];
    if (t.completed) {
      completed++;
      continue;
    }
    pending++;
    var st = deadlineStatus(t.deadline, false, nowDate);
    if (st === "overdue") overdue++;
    else if (st === "today") dueToday++;
  }
  return {
    total: list.length,
    pending: pending,
    completed: completed,
    overdue: overdue,
    dueToday: dueToday
  };
}

function addTask(tasks, titleInput, categoryInput, deadlineInput, nowMs) {
  var title = normalizeTitle(titleInput);
  if (title === "") return { ok: false, error: "empty-title", tasks: tasks || [] };
  if (!isDeadlineInputValid(deadlineInput)) return { ok: false, error: "invalid-deadline", tasks: tasks || [] };

  var list = Array.isArray(tasks) ? tasks.slice() : [];
  if (list.length >= MAX_TASKS) return { ok: false, error: "limit-reached", tasks: list };

  var now = typeof nowMs === "number" && isFinite(nowMs) ? Math.floor(nowMs) : Date.now();
  var item = {
    id: makeTaskId(now, list.length + 1),
    title: title,
    category: normalizeCategory(categoryInput),
    deadline: normalizeDeadline(deadlineInput),
    completed: false,
    createdAt: now,
    completedAt: 0
  };
  list.unshift(item);
  return { ok: true, task: item, tasks: list };
}

function updateTask(tasks, id, titleInput, categoryInput, deadlineInput) {
  var title = normalizeTitle(titleInput);
  if (title === "") return { ok: false, error: "empty-title", tasks: tasks || [] };
  if (!isDeadlineInputValid(deadlineInput)) return { ok: false, error: "invalid-deadline", tasks: tasks || [] };

  var list = Array.isArray(tasks) ? tasks.slice() : [];
  for (var i = 0; i < list.length; i++) {
    if (list[i].id === id) {
      var prev = list[i];
      var updated = {
        id: prev.id,
        title: title,
        category: normalizeCategory(categoryInput),
        deadline: normalizeDeadline(deadlineInput),
        completed: prev.completed,
        createdAt: prev.createdAt,
        completedAt: prev.completedAt
      };
      list[i] = updated;
      return { ok: true, task: updated, tasks: list };
    }
  }
  return { ok: false, error: "not-found", tasks: list };
}

function toggleTaskCompleted(tasks, id, nowMs) {
  var list = Array.isArray(tasks) ? tasks.slice() : [];
  var now = typeof nowMs === "number" && isFinite(nowMs) ? Math.floor(nowMs) : Date.now();
  for (var i = 0; i < list.length; i++) {
    if (list[i].id === id) {
      var prev = list[i];
      var nextDone = !prev.completed;
      list[i] = {
        id: prev.id,
        title: prev.title,
        category: prev.category,
        deadline: prev.deadline,
        completed: nextDone,
        createdAt: prev.createdAt,
        completedAt: nextDone ? now : 0
      };
      return list;
    }
  }
  return list;
}

function deleteTask(tasks, id) {
  var list = Array.isArray(tasks) ? tasks : [];
  var out = [];
  for (var i = 0; i < list.length; i++) {
    if (list[i].id !== id) out.push(list[i]);
  }
  return out;
}

function clearCompletedTasks(tasks) {
  var list = Array.isArray(tasks) ? tasks : [];
  var out = [];
  for (var i = 0; i < list.length; i++) {
    if (!list[i].completed) out.push(list[i]);
  }
  return out;
}
