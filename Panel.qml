import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

Panel {
  id: root
  moduleName: "dih.taskit"
  ipcTarget: "dih.taskit"

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  // ---- Theme / layout helpers (safe even before bar is injected) ----
  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color urgentColor: bar ? bar.urgent : Commons.Color.urgent
  readonly property color accentColor: Commons.Color.accent
  readonly property color warningColor: Commons.Color.warning
  readonly property color dimColor: Qt.darker(foreground, 1.5)
  readonly property color subtleColor: Qt.darker(foreground, 1.85)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property var formatLocale: Qt.locale(Commons.I18n.formatLocale)

  // ---- Storage paths ----
  readonly property string homeDir: Quickshell.env("HOME") || ""
  readonly property string stateBase: Quickshell.env("XDG_STATE_HOME") || (homeDir + "/.local/state")
  readonly property string stateDir: stateBase + "/omarchy/taskit"
  readonly property string tasksFilePath: stateDir + "/tasks.json"

  property bool storageReady: false
  property bool storageLoaded: false
  property bool storageWriteBlocked: true
  readonly property bool canWriteStorage: root.storageReady && root.storageLoaded && !root.storageWriteBlocked
  property string lastSerializedText: ""
  property date nowDate: new Date()

  // ---- Task & UI state ----
  property var tasks: []
  property string selectedCategory: "__all__"
  property bool showCompleted: true
  property int selectedIndex: 0
  property bool cursorActive: false

  // Composer state
  property bool composerOpen: false
  property bool customCategoryOpen: false
  property string editingTaskId: ""
  property string draftTitle: ""
  property string draftCategory: Model.DEFAULT_CATEGORY
  property string draftDeadline: ""
  property string composerError: ""

  readonly property var taskStats: Model.statsForTasks(tasks, nowDate)
  readonly property int pendingCount: taskStats.pending
  readonly property int completedCount: taskStats.completed
  readonly property int overdueCount: taskStats.overdue
  readonly property var categories: Model.collectCategories(tasks)
  readonly property var categoryChips: ["__all__"].concat(categories)
  readonly property var composerCategories: Model.DEFAULT_CATEGORIES
  readonly property var filteredTasks: Model.filterTasks(tasks, selectedCategory, showCompleted)

  readonly property bool editorFocused: panel.loadedContent ? panel.loadedContent.editorFocused : false

  readonly property string barTooltipText: {
    if (pendingCount === 0) return strings.t("bar.tooltipEmpty")
    if (overdueCount > 0) {
      return strings.tn("bar.tooltipPendingOverdue", pendingCount)
        .arg(Commons.I18n.formatNumber(pendingCount))
        .arg(Commons.I18n.formatNumber(overdueCount))
    }
    return strings.tn("bar.tooltipPending", pendingCount)
      .arg(Commons.I18n.formatNumber(pendingCount))
  }

  readonly property string heroMetaText: {
    if (tasks.length === 0 || pendingCount === 0) {
      if (completedCount > 0) {
        return strings.t("meta.allCaughtUp") + " · " +
          strings.tn("meta.completedCount", completedCount).arg(Commons.I18n.formatNumber(completedCount))
      }
      return strings.t("meta.allCaughtUp")
    }
    var parts = [
      strings.tn("meta.pendingCount", pendingCount).arg(Commons.I18n.formatNumber(pendingCount))
    ]
    if (overdueCount > 0) {
      parts.push(strings.tn("meta.overdueCount", overdueCount).arg(Commons.I18n.formatNumber(overdueCount)))
    }
    if (completedCount > 0) {
      parts.push(strings.tn("meta.completedCount", completedCount).arg(Commons.I18n.formatNumber(completedCount)))
    }
    return parts.join(" · ")
  }

  readonly property string heroDetailText: tasks.length > 0
    ? Commons.I18n.formatNumber(completedCount) + "/" + Commons.I18n.formatNumber(tasks.length)
    : ""

  function categoryDisplayName(cat) {
    if (cat === "__all__") return strings.t("filter.all")
    if (cat === "General") return strings.t("category.general")
    if (cat === "Work") return strings.t("category.work")
    if (cat === "Personal") return strings.t("category.personal")
    return cat
  }

  function categoryCount(cat) {
    if (cat === "__all__") return tasks.length
    var count = 0
    for (var i = 0; i < tasks.length; i++) {
      if (tasks[i].category === cat) count++
    }
    return count
  }

  function formatShortDate(dateObj) {
    return dateObj.toLocaleDateString(root.formatLocale, "MMM d")
  }

  function formatDeadline(deadlineStr, completed) {
    return Model.formatDeadlineLabel(deadlineStr, completed, formatShortDate, strings, root.nowDate)
  }

  function deadlineBadgeColor(deadlineStr, completed) {
    var st = Model.deadlineStatus(deadlineStr, completed, root.nowDate)
    if (st === "overdue") return root.urgentColor
    if (st === "today" || st === "soon") return root.warningColor
    return root.dimColor
  }

  function deadlineIcon(deadlineStr, completed) {
    var st = Model.deadlineStatus(deadlineStr, completed, root.nowDate)
    if (st === "overdue") return "󰃰"
    if (st === "today") return "󰅐"
    return "󰭧"
  }

  function clampSelection() {
    var count = filteredTasks.length
    if (count <= 0) {
      selectedIndex = 0
      return
    }
    if (selectedIndex >= count) selectedIndex = count - 1
    if (selectedIndex < 0) selectedIndex = 0
    if (selectedCategory !== "__all__" && categories.indexOf(selectedCategory) === -1) {
      selectedCategory = "__all__"
    }
  }

  function persistTasks(nextTasks) {
    if (!root.canWriteStorage) {
      console.warn("dih.taskit: refusing to save before tasks file is loaded and readable:", root.tasksFilePath)
      return false
    }
    root.nowDate = new Date()
    root.tasks = nextTasks
    clampSelection()
    var payload = Model.serializeTasks(nextTasks)
    root.lastSerializedText = payload
    tasksFile.setText(payload)
    return true
  }

  function loadTasksFromText(raw) {
    if (!Model.isValidTasksJson(raw)) {
      root.storageLoaded = false
      root.storageWriteBlocked = true
      console.warn("dih.taskit: refusing to overwrite invalid or oversized tasks file:", root.tasksFilePath)
      return
    }
    root.storageLoaded = true
    root.storageWriteBlocked = false
    if (raw === root.lastSerializedText) return
    root.lastSerializedText = raw
    root.tasks = Model.parseTasksJson(raw, Date.now())
    clampSelection()
  }

  function open() {
    root.nowDate = new Date()
    panel.ensureContent()
    clampSelection()
    root.controller.show()
  }

  function close() {
    if (root.composerOpen) {
      root.composerOpen = false
      root.customCategoryOpen = false
      root.editingTaskId = ""
      root.composerError = ""
    }
    root.controller.hide()
  }

  function openComposer(task) {
    panel.ensureContent()
    root.composerError = ""
    if (task && task.id) {
      root.editingTaskId = task.id
      root.draftTitle = task.title
      root.draftCategory = task.category
      root.draftDeadline = task.deadline || ""
    } else {
      root.editingTaskId = ""
      root.draftTitle = ""
      root.draftCategory = root.selectedCategory !== "__all__" ? root.selectedCategory : Model.DEFAULT_CATEGORY
      root.draftDeadline = ""
    }
    root.customCategoryOpen = Model.DEFAULT_CATEGORIES.indexOf(root.draftCategory) === -1
    root.composerOpen = true
    if (!root.opened) root.open()
    Qt.callLater(function() {
      var content = panel.loadedContent
      if (!content) return
      content.syncFieldsFromRoot()
      content.titleField.forceActiveFocus()
      content.titleField.selectAll()
    })
  }

  function closeComposer() {
    root.composerOpen = false
    root.customCategoryOpen = false
    root.editingTaskId = ""
    root.composerError = ""
    Qt.callLater(function() {
      if (panel.loadedContent) panel.loadedContent.forceActiveFocus()
    })
  }

  function submitComposer() {
    var content = panel.loadedContent
    var titleVal = content ? content.titleField.text : root.draftTitle
    var categoryVal = root.customCategoryOpen && content ? content.categoryField.text : root.draftCategory
    var deadlineVal = content ? content.deadlineField.text : root.draftDeadline

    root.draftTitle = titleVal
    root.draftCategory = categoryVal
    root.draftDeadline = deadlineVal

    var result
    if (root.editingTaskId !== "") {
      result = Model.updateTask(root.tasks, root.editingTaskId, titleVal, categoryVal, deadlineVal)
    } else {
      result = Model.addTask(root.tasks, titleVal, categoryVal, deadlineVal, Date.now())
    }

    if (!result.ok) {
      if (result.error === "invalid-deadline") {
        root.composerError = strings.t("composer.deadlineInvalid")
        if (content && content.deadlineField) content.deadlineField.forceActiveFocus()
      } else if (result.error === "empty-title") {
        if (content && content.titleField) content.titleField.forceActiveFocus()
      }
      return
    }

    if (!persistTasks(result.tasks)) {
      root.composerError = strings.t("composer.storageUnavailable")
      return
    }
    if (root.selectedCategory !== "__all__" && result.task && result.task.category !== root.selectedCategory) {
      root.selectedCategory = "__all__"
    }
    closeComposer()
  }

  function toggleTask(id) {
    persistTasks(Model.toggleTaskCompleted(root.tasks, id, Date.now()))
  }

  function removeTask(id) {
    persistTasks(Model.deleteTask(root.tasks, id))
  }

  function clearCompleted() {
    persistTasks(Model.clearCompletedTasks(root.tasks))
  }

  function moveSelection(dy) {
    var list = root.filteredTasks
    if (list.length === 0) return
    if (!root.cursorActive) {
      root.cursorActive = true
      return
    }
    var next = Math.max(0, Math.min(list.length - 1, root.selectedIndex + dy))
    root.selectedIndex = next
    if (panel.loadedContent) panel.loadedContent.ensureRowVisible(next)
  }

  function stepCategory(dx) {
    var chips = root.categoryChips
    if (chips.length <= 1) return
    var idx = chips.indexOf(root.selectedCategory)
    if (idx < 0) idx = 0
    var next = (idx + dx + chips.length) % chips.length
    root.selectedCategory = chips[next]
    root.selectedIndex = 0
  }

  function activateSelected() {
    var list = root.filteredTasks
    if (list.length === 0) return
    var idx = Math.max(0, Math.min(list.length - 1, root.selectedIndex))
    toggleTask(list[idx].id)
  }

  function editSelected() {
    var list = root.filteredTasks
    if (list.length === 0) return
    var idx = Math.max(0, Math.min(list.length - 1, root.selectedIndex))
    openComposer(list[idx])
  }

  function deleteSelected() {
    var list = root.filteredTasks
    if (list.length === 0) return
    var idx = Math.max(0, Math.min(list.length - 1, root.selectedIndex))
    removeTask(list[idx].id)
  }

  // ---- Storage init & file watcher ----
  Process {
    id: initDirProc
    command: ["mkdir", "-p", root.stateDir]
    onExited: function(exitCode) {
      if (exitCode === 0) {
        // Keep writes blocked until the initial FileView read finishes with
        // onLoaded (valid data) or onLoadFailed(FileViewError.FileNotFound).
        root.storageLoaded = false
        root.storageWriteBlocked = true
        root.storageReady = true
      } else {
        root.storageLoaded = false
        root.storageWriteBlocked = true
        console.warn("dih.taskit: failed to prepare state directory (exit " + exitCode + "):", root.stateDir)
      }
    }
  }

  Component.onCompleted: {
    if (root.stateDir !== "") initDirProc.running = true
  }

  FileView {
    id: tasksFile
    path: root.storageReady ? root.tasksFilePath : ""
    watchChanges: true
    atomicWrites: true
    printErrors: false
    onLoaded: {
      if (!root.storageReady) return
      root.loadTasksFromText(text())
    }
    onFileChanged: {
      if (!root.storageReady) return
      root.storageLoaded = false
      tasksFile.reload()
    }
    onLoadFailed: function(error) {
      if (!root.storageReady) return
      if (error === FileViewError.FileNotFound) {
        // Missing file is confirmed: leave tasks empty and let the first
        // explicit save create tasks.json.
        root.storageLoaded = true
        root.storageWriteBlocked = false
        return
      }
      // Never overwrite an existing file we failed to read (permission, I/O,
      // or non-regular file errors). Keep writes disabled until a load succeeds.
      root.storageLoaded = false
      root.storageWriteBlocked = true
      console.warn("dih.taskit: refusing to overwrite unreadable tasks file (" + FileViewError.toString(error) + "):", root.tasksFilePath)
    }
  }

  // Refresh relative deadline labels while panel is open (no timer when idle).
  Timer {
    interval: 60000
    running: root.opened
    repeat: true
    onTriggered: root.nowDate = new Date()
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰝖"
    labelText: !root.vertical && root.pendingCount > 0 ? Commons.I18n.formatNumber(root.pendingCount) : ""
    active: root.overdueCount > 0
    tooltipText: Model.neutralizeMarkup(root.barTooltipText)
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) root.openComposer(null)
      else root.toggle()
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    centerOnBar: false
    focusTarget: root.composerOpen && panel.loadedContent && panel.loadedContent.titleField
      ? panel.loadedContent.titleField
      : panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(430))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight, Style.space(580))

    content: PanelKeyCatcher {
      id: keyCatcher
      property alias titleField: titleField
      property alias categoryField: categoryField
      property alias deadlineField: deadlineField
      property alias scrollArea: scrollArea
      readonly property bool editorFocused: titleField.activeFocus || categoryField.activeFocus || deadlineField.activeFocus

      function syncFieldsFromRoot() {
        titleField.text = root.draftTitle
        categoryField.text = root.draftCategory
        deadlineField.text = root.draftDeadline
      }

      function ensureRowVisible(index) {
        if (!taskRepeater || index < 0 || index >= taskRepeater.count) return
        var item = taskRepeater.itemAt(index)
        if (!item) return
        var topY = item.mapToItem(panelColumn, 0, 0).y
        var bottomY = topY + item.height
        var flick = scrollArea.contentItem
        if (!flick) return
        if (topY < flick.contentY) {
          flick.contentY = Math.max(0, topY - Style.space(6))
        } else if (bottomY > flick.contentY + scrollArea.height) {
          flick.contentY = Math.min(Math.max(0, panelColumn.implicitHeight - scrollArea.height), bottomY - scrollArea.height + Style.space(6))
        }
      }

      implicitHeight: Math.min(Style.space(560), rootColumn.implicitHeight)
      anchors.fill: parent
      blocked: editorFocused

      onMoveRequested: function(dx, dy) {
        if (dy !== 0) root.moveSelection(dy)
        else if (dx !== 0) root.stepCategory(dx)
      }
      onActivateRequested: root.activateSelected()
      onDeleteRequested: root.deleteSelected()
      onCloseRequested: {
        if (root.composerOpen) root.closeComposer()
        else root.close()
      }
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onTextKey: function(t, modifiers) {
        if (t === "n" || t === "N" || t === "a" || t === "A") {
          root.openComposer(null)
        } else if (t === "e" || t === "E") {
          root.editSelected()
        } else if (t === "d" || t === "D") {
          root.deleteSelected()
        } else if (t === "c" && !(modifiers & Qt.ShiftModifier)) {
          root.showCompleted = !root.showCompleted
          root.clampSelection()
        } else if (t === "C" && (modifiers & Qt.ShiftModifier)) {
          root.clearCompleted()
        }
      }

      Column {
        id: rootColumn
        width: parent.width
        spacing: Style.space(12)

        // ---- Hero Header ----
        PanelHero {
          width: parent.width
          foreground: root.foreground
          fontFamily: root.fontFamily
          title: strings.t("app.name")
          meta: Model.neutralizeMarkup(root.heroMetaText)
          detail: Model.neutralizeMarkup(root.heroDetailText)
          iconComponent: Component {
            PlainText {
              text: "󰝖"
              color: root.overdueCount > 0 ? root.urgentColor : root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.display
            }
          }
          trailingControl: Component {
            Button {
              iconText: root.composerOpen ? "󰅖" : "󰐕"
              text: root.composerOpen ? strings.t("action.cancel") : strings.t("action.new")
              foreground: root.foreground
              accent: root.accentColor
              fontFamily: root.fontFamily
              bordered: true
              selected: root.composerOpen
              onClicked: {
                if (root.composerOpen) root.closeComposer()
                else root.openComposer(null)
              }
            }
          }
        }

        // ---- Inline Add / Edit Composer ----
        BorderSurface {
          id: composerCard
          visible: root.composerOpen
          width: parent.width
          implicitHeight: composerCol.implicitHeight + Style.space(20)
          color: Style.controlFill(false, false, root.foreground, root.accentColor)
          borderSpec: Border.controlSpec("normal", root.foreground, root.accentColor)
          radius: Style.cornerRadius

          Column {
            id: composerCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Style.space(10)
            spacing: Style.space(8)

            Row {
              width: parent.width
              spacing: Style.space(8)

              PlainText {
                text: root.editingTaskId !== "" ? strings.t("composer.editTitle") : strings.t("composer.newTitle")
                color: root.dimColor
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
              }
            }

            TextField {
              id: titleField
              width: parent.width
              foreground: root.foreground
              accent: root.accentColor
              font.family: root.fontFamily
              maximumLength: Model.MAX_TITLE_LEN
              placeholderText: strings.t("composer.titlePlaceholder")
              onTextChanged: root.draftTitle = text
              Keys.onEscapePressed: root.closeComposer()
              Keys.onReturnPressed: root.submitComposer()
              Keys.onEnterPressed: root.submitComposer()
              Keys.onTabPressed: function(event) {
                if (root.customCategoryOpen) {
                  categoryField.forceActiveFocus()
                  categoryField.selectAll()
                } else {
                  deadlineField.forceActiveFocus()
                  deadlineField.selectAll()
                }
                event.accepted = true
              }
            }

            // Category picker chips + per-task custom category button
            Column {
              width: parent.width
              spacing: Style.space(4)

              PlainText {
                text: strings.t("composer.categoryLabel")
                color: root.dimColor
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
              }

              Flow {
                width: parent.width
                spacing: Style.space(4)

                Repeater {
                  model: root.composerCategories

                  delegate: Button {
                    required property string modelData
                    text: root.categoryDisplayName(modelData)
                    fontSize: Style.font.caption
                    horizontalPadding: Style.space(8)
                    verticalPadding: Style.space(3)
                    foreground: root.foreground
                    accent: root.accentColor
                    fontFamily: root.fontFamily
                    bordered: true
                    selected: !root.customCategoryOpen && root.draftCategory.trim() === modelData
                    onClicked: {
                      root.customCategoryOpen = false
                      root.draftCategory = modelData
                      categoryField.text = modelData
                    }
                  }
                }

                Button {
                  iconText: "󰐕"
                  text: strings.t("action.newCategory")
                  fontSize: Style.font.caption
                  iconSize: Style.font.caption
                  horizontalPadding: Style.space(8)
                  verticalPadding: Style.space(3)
                  foreground: root.foreground
                  accent: root.accentColor
                  fontFamily: root.fontFamily
                  bordered: true
                  selected: root.customCategoryOpen
                  onClicked: {
                    root.customCategoryOpen = !root.customCategoryOpen
                    if (root.customCategoryOpen) {
                      if (Model.DEFAULT_CATEGORIES.indexOf(root.draftCategory.trim()) !== -1) {
                        root.draftCategory = ""
                        categoryField.text = ""
                      }
                      Qt.callLater(function() {
                        categoryField.forceActiveFocus()
                        categoryField.selectAll()
                      })
                    } else if (root.draftCategory.trim() === "") {
                      root.draftCategory = Model.DEFAULT_CATEGORY
                      categoryField.text = Model.DEFAULT_CATEGORY
                    }
                  }
                }
              }

              TextField {
                id: categoryField
                visible: root.customCategoryOpen
                width: parent.width
                verticalPadding: Style.space(4)
                foreground: root.foreground
                accent: root.accentColor
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                maximumLength: Model.MAX_CATEGORY_LEN
                placeholderText: strings.t("composer.categoryPlaceholder")
                onTextChanged: if (root.customCategoryOpen) root.draftCategory = text
                Keys.onEscapePressed: root.closeComposer()
                Keys.onReturnPressed: root.submitComposer()
                Keys.onEnterPressed: root.submitComposer()
                Keys.onTabPressed: function(event) {
                  deadlineField.forceActiveFocus()
                  deadlineField.selectAll()
                  event.accepted = true
                }
              }
            }

            // Deadline presets + date/time input
            Column {
              width: parent.width
              spacing: Style.space(4)

              PlainText {
                text: strings.t("composer.deadlineLabel")
                color: root.dimColor
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
              }

              Flow {
                width: parent.width
                spacing: Style.space(4)

                Repeater {
                  model: [
                    { kind: "none", label: strings.t("preset.none") },
                    { kind: "today", label: strings.t("preset.today") },
                    { kind: "tomorrow", label: strings.t("preset.tomorrow") },
                    { kind: "3d", label: strings.t("preset.in3Days") },
                    { kind: "1w", label: strings.t("preset.nextWeek") }
                  ]

                  delegate: Button {
                    required property var modelData
                    readonly property string presetVal: Model.presetDeadline(modelData.kind, root.nowDate)
                    text: modelData.label
                    fontSize: Style.font.caption
                    horizontalPadding: Style.space(8)
                    verticalPadding: Style.space(3)
                    foreground: root.foreground
                    accent: root.accentColor
                    fontFamily: root.fontFamily
                    bordered: true
                    selected: deadlineField.text.trim() === presetVal
                    onClicked: {
                      deadlineField.text = presetVal
                      root.draftDeadline = presetVal
                      root.composerError = ""
                    }
                  }
                }
              }

              TextField {
                id: deadlineField
                width: parent.width
                verticalPadding: Style.space(4)
                foreground: root.foreground
                accent: root.accentColor
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                maximumLength: 24
                placeholderText: strings.t("composer.deadlinePlaceholder")
                onTextChanged: {
                  root.draftDeadline = text
                  if (Model.isDeadlineInputValid(text) && root.composerError === strings.t("composer.deadlineInvalid")) {
                    root.composerError = ""
                  }
                }
                Keys.onEscapePressed: root.closeComposer()
                Keys.onReturnPressed: root.submitComposer()
                Keys.onEnterPressed: root.submitComposer()
                Keys.onTabPressed: function(event) {
                  titleField.forceActiveFocus()
                  titleField.selectAll()
                  event.accepted = true
                }
              }

              PlainText {
                visible: root.composerError !== "" || (deadlineField.text.trim() !== "" && !Model.isDeadlineInputValid(deadlineField.text))
                text: root.composerError !== "" ? root.composerError : strings.t("composer.deadlineInvalid")
                color: root.urgentColor
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
              }
            }

            // Composer action buttons
            Row {
              width: parent.width
              layoutDirection: Qt.RightToLeft
              spacing: Style.space(6)

              Button {
                iconText: "󰄬"
                text: root.editingTaskId !== "" ? strings.t("action.save") : strings.t("action.add")
                foreground: root.foreground
                accent: root.accentColor
                fontFamily: root.fontFamily
                bordered: true
                selected: true
                onClicked: root.submitComposer()
              }

              Button {
                text: strings.t("action.cancel")
                foreground: root.foreground
                accent: root.accentColor
                fontFamily: root.fontFamily
                bordered: true
                onClicked: root.closeComposer()
              }
            }
          }
        }

        // ---- Category Filter Row + Completed Controls ----
        Row {
          width: parent.width
          spacing: Style.space(6)

          Flickable {
            id: categoryFlick
            width: parent.width - doneToggleBtn.width - (clearDoneBtn.visible ? clearDoneBtn.width + Style.space(6) : 0) - Style.space(6)
            height: categoryRow.implicitHeight
            contentWidth: categoryRow.implicitWidth
            contentHeight: categoryRow.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            flickableDirection: Flickable.HorizontalFlick

            Row {
              id: categoryRow
              spacing: Style.space(4)

              Repeater {
                model: root.categoryChips

                delegate: Button {
                  required property string modelData
                  readonly property int chipCount: root.categoryCount(modelData)
                  text: root.categoryDisplayName(modelData) + " (" + Commons.I18n.formatNumber(chipCount) + ")"
                  fontSize: Style.font.caption
                  horizontalPadding: Style.space(8)
                  verticalPadding: Style.space(4)
                  foreground: root.foreground
                  accent: root.accentColor
                  fontFamily: root.fontFamily
                  bordered: true
                  selected: root.selectedCategory === modelData
                  onClicked: {
                    root.selectedCategory = modelData
                    root.selectedIndex = 0
                  }
                }
              }
            }
          }

          Button {
            id: doneToggleBtn
            iconText: root.showCompleted ? "󰄵" : "󰄱"
            text: Commons.I18n.formatNumber(root.completedCount)
            fontSize: Style.font.caption
            iconSize: Style.font.caption
            horizontalPadding: Style.space(8)
            verticalPadding: Style.space(4)
            foreground: root.foreground
            accent: root.accentColor
            fontFamily: root.fontFamily
            bordered: true
            selected: root.showCompleted
            onClicked: {
              root.showCompleted = !root.showCompleted
              root.clampSelection()
            }
          }

          Button {
            id: clearDoneBtn
            visible: root.completedCount > 0
            text: strings.t("action.clearDone")
            fontSize: Style.font.caption
            horizontalPadding: Style.space(8)
            verticalPadding: Style.space(4)
            foreground: root.urgentColor
            accent: root.urgentColor
            fontFamily: root.fontFamily
            bordered: true
            onClicked: root.clearCompleted()
          }
        }

        PanelSeparator {
          foreground: root.foreground
        }

        // ---- Scrollable Task List ----
        ScrollView {
          id: scrollArea
          width: parent.width
          height: Math.min(
            Style.space(root.composerOpen ? 210 : 360),
            Math.max(Style.space(88), panelColumn.implicitHeight)
          )
          clip: true
          ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
          ScrollBar.vertical.policy: panelColumn.implicitHeight > height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
          Binding {
            target: scrollArea.contentItem
            property: "interactive"
            value: panelColumn.implicitHeight > scrollArea.height
          }

          Column {
            id: panelColumn
            width: scrollArea.availableWidth
            spacing: Style.space(6)

            // Empty state
            Item {
              visible: root.filteredTasks.length === 0
              width: parent.width
              height: Style.space(84)

              Column {
                anchors.centerIn: parent
                spacing: Style.space(6)
                width: parent.width - Style.space(16)

                PlainText {
                  anchors.horizontalCenter: parent.horizontalCenter
                  text: "󰅎"
                  color: root.subtleColor
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.title
                }

                PlainText {
                  width: parent.width
                  horizontalAlignment: Text.AlignHCenter
                  wrapMode: Text.WordWrap
                  text: root.selectedCategory === "__all__"
                    ? strings.t("empty.all")
                    : strings.t("empty.category").replace("%1", root.categoryDisplayName(root.selectedCategory))
                  color: root.dimColor
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.bodySmall
                }
              }
            }

            Repeater {
              id: taskRepeater
              model: root.filteredTasks

              delegate: CursorSurface {
                id: taskRow
                required property var modelData
                required property int index

                readonly property bool isDone: modelData.completed === true
                readonly property string deadlineStr: modelData.deadline || ""
                readonly property bool isOverdue: !isDone && Model.deadlineStatus(deadlineStr, isDone, root.nowDate) === "overdue"

                width: panelColumn.width
                implicitHeight: rowLayout.implicitHeight + Style.space(14)
                hasCursor: root.cursorActive && root.selectedIndex === index
                bordered: true
                foreground: root.foreground
                accent: isOverdue ? root.urgentColor : root.accentColor

                MouseArea {
                  anchors.fill: parent
                  hoverEnabled: true
                  acceptedButtons: Qt.NoButton
                  onContainsMouseChanged: {
                    if (containsMouse) {
                      root.cursorActive = true
                      root.selectedIndex = taskRow.index
                    }
                  }
                }

                Item {
                  id: rowLayout
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  anchors.leftMargin: Style.space(10)
                  anchors.rightMargin: Style.space(8)
                  implicitHeight: Math.max(checkBtn.implicitHeight, textCol.implicitHeight, actionsRow.implicitHeight)

                  // Tick / complete button
                  PanelActionButton {
                    id: checkBtn
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.topMargin: Style.space(1)
                    iconText: taskRow.isDone ? "󰄵" : "󰄱"
                    tooltipText: strings.t("action.toggleTask")
                    foreground: taskRow.isDone ? root.dimColor : (taskRow.isOverdue ? root.urgentColor : root.foreground)
                    hoverColor: root.accentColor
                    fontFamily: root.fontFamily
                    fontSize: Style.font.subtitle
                    onClicked: root.toggleTask(taskRow.modelData.id)
                  }

                  // Title + category + deadline
                  Column {
                    id: textCol
                    anchors.left: checkBtn.right
                    anchors.leftMargin: Style.space(8)
                    anchors.right: actionsRow.left
                    anchors.rightMargin: Style.space(6)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Style.space(4)

                    PlainText {
                      width: parent.width
                      text: taskRow.modelData.title
                      color: taskRow.isDone ? root.dimColor : root.foreground
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.body
                      font.strikeout: taskRow.isDone
                      wrapMode: Text.WordWrap
                      maximumLineCount: 2
                      elide: Text.ElideRight
                    }

                    Flow {
                      width: parent.width
                      spacing: Style.space(6)

                      // Category badge
                      BorderSurface {
                        implicitWidth: catRow.implicitWidth + Style.space(10)
                        implicitHeight: catRow.implicitHeight + Style.space(4)
                        radius: Style.cornerRadius
                        color: "transparent"
                        borderSpec: Border.controlSpec("normal", root.foreground, root.accentColor)

                        Row {
                          id: catRow
                          anchors.centerIn: parent
                          spacing: Style.space(4)

                          PlainText {
                            text: "󰓼"
                            color: root.dimColor
                            font.family: root.fontFamily
                            font.pixelSize: Style.font.caption
                          }

                          PlainText {
                            text: root.categoryDisplayName(taskRow.modelData.category)
                            color: root.dimColor
                            font.family: root.fontFamily
                            font.pixelSize: Style.font.caption
                          }
                        }

                        MouseArea {
                          anchors.fill: parent
                          cursorShape: Qt.PointingHandCursor
                          onClicked: {
                            root.selectedCategory = root.selectedCategory === taskRow.modelData.category
                              ? "__all__"
                              : taskRow.modelData.category
                            root.selectedIndex = 0
                          }
                        }
                      }

                      // Deadline badge
                      BorderSurface {
                        visible: taskRow.deadlineStr !== ""
                        readonly property color badgeColor: root.deadlineBadgeColor(taskRow.deadlineStr, taskRow.isDone)
                        implicitWidth: dlRow.implicitWidth + Style.space(10)
                        implicitHeight: dlRow.implicitHeight + Style.space(4)
                        radius: Style.cornerRadius
                        color: "transparent"
                        borderSpec: Border.controlSpec("normal", badgeColor, badgeColor)

                        Row {
                          id: dlRow
                          anchors.centerIn: parent
                          spacing: Style.space(4)

                          PlainText {
                            text: root.deadlineIcon(taskRow.deadlineStr, taskRow.isDone)
                            color: parent.parent.badgeColor
                            font.family: root.fontFamily
                            font.pixelSize: Style.font.caption
                          }

                          PlainText {
                            text: root.formatDeadline(taskRow.deadlineStr, taskRow.isDone)
                            color: parent.parent.badgeColor
                            font.family: root.fontFamily
                            font.pixelSize: Style.font.caption
                            font.bold: taskRow.isOverdue
                          }
                        }
                      }
                    }
                  }

                  // Edit + Delete buttons
                  Row {
                    id: actionsRow
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Style.space(2)

                    PanelActionButton {
                      iconText: "󰲶"
                      tooltipText: strings.t("action.edit")
                      foreground: root.dimColor
                      hoverColor: root.foreground
                      fontFamily: root.fontFamily
                      onClicked: root.openComposer(taskRow.modelData)
                    }

                    PanelActionButton {
                      iconText: "󰩺"
                      tooltipText: strings.t("action.delete")
                      foreground: root.dimColor
                      hoverColor: root.urgentColor
                      fontFamily: root.fontFamily
                      onClicked: root.removeTask(taskRow.modelData.id)
                    }
                  }
                }
              }
            }
          }
        }

        // ---- Footer shortcut hint ----
        PlainText {
          width: parent.width
          text: strings.t("hint.shortcuts")
          color: root.subtleColor
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
        }
      }
    }
  }
}
