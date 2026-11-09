// omajournal bar widget: a pill in the bar and a popout panel under it.
//
// Data and review outcomes come from the CLI. Reviews run detached so a
// shell reload cannot cancel them; short actions report their errors here.
import QtQuick
import QtQuick.Controls as QQC
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui as Ui

Ui.Panel {
  id: root
  moduleName: "willemcr.omajournal"
  ipcTarget: "willemcr.omajournal"

  // The script next to this file, never `journal` on PATH: the shell's
  // environment does not always carry ~/.local/bin.
  readonly property string journalBin: decodeURIComponent(Qt.resolvedUrl("bin/journal").toString().replace(/^file:\/\//, ""))
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property color foreground: root.barForeground
  readonly property color urgent: bar ? bar.urgent : Commons.Color.urgent
  readonly property color dim: Qt.alpha(foreground, 0.65)

  property var status: null
  property var entries: []
  property var templates: []
  property var notes: []
  property var advisors: []
  property string view: "today"        // today | reviews | settings
  property string nameFor: ""          // template waiting for an @name
  property string error: ""
  property string actionError: ""
  property var note: null
  property int sectionIndex: 0
  property double clockNow: Date.now()
  readonly property bool busy: actionProc.running
  readonly property var results: status && status.results ? status.results : []
  readonly property var failures: results.filter(function(r) { return r.outcome === "failed" && !root.isRunning(r.schedule) })

  readonly property var today: status ? status.today : null
  readonly property var due: status && status.due ? status.due : []
  readonly property var running: status && status.running ? status.running : []
  readonly property var schedules: status && status.schedules ? status.schedules : []
  readonly property var config: status && status.config ? status.config : ({})
  readonly property int entryCount: today ? today.entries : 0
  readonly property string todayDate: today ? today.date : ""
  readonly property string pillText: "" + (running.length > 0 ? " …" : (failures.length > 0 ? " !" : (entryCount > 0 ? " " + entryCount : "")))

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  function refresh() {
    if (!statusProc.running) statusProc.running = true
    if (!root.opened) return
    if (!templatesProc.running) templatesProc.running = true
    if (view === "reviews" && !notesProc.running) notesProc.running = true
    if (view === "settings" && !advisorsProc.running) advisorsProc.running = true
  }
  function refreshSoon() { refreshTimer.restart() }
  function act(args, closeAfter) {
    if (actionProc.running) return
    root.actionError = ""
    actionProc.closeAfter = closeAfter === true
    actionProc.command = [root.journalBin].concat(args)
    actionProc.running = true
  }
  function runReview(name) {
    if (isRunning(name)) return
    // Reviews survive closing/reloading the shell. Outcomes are read from disk.
    Quickshell.execDetached([root.journalBin, "review", name, "--now"])
    refreshSoon()
  }
  function openFile(path) {
    if (path) root.act(["edit", path, "--detach"], true)
  }
  function newEntry(template) {
    if (root.busy || !root.status) return
    if (template === "interaction") {
      root.nameFor = template
      Qt.callLater(function() { nameField.forceActiveFocus() })
      return
    }
    root.act(["open", "--detach", "--template", template], true)
  }
  function submitName() {
    var n = nameField.text.trim()
    if (n === "") return
    root.act(["open", "--detach", "--template", root.nameFor, "--name", n], true)
  }
  function showView(v) {
    root.view = v
    root.note = null
    root.nameFor = ""
    flick.contentY = 0
    keyCatcher.forceActiveFocus()
    root.refresh()
  }
  function showNote(path) {
    if (noteProc.running) return
    root.showView("reviews")
    noteProc.command = [root.journalBin, "reviews", "show", path, "--json"]
    noteProc.running = true
  }
  function goBack() {
    if (root.nameFor !== "") root.nameFor = ""
    else if (root.note) { root.note = null; flick.contentY = 0 }
    else if (root.view !== "today") root.showView("today")
    else root.close()
    keyCatcher.forceActiveFocus()
  }
  function reveal(item) {
    var y = item.mapToItem(column, 0, 0).y
    if (y < flick.contentY) flick.contentY = y
    else if (y + item.height > flick.contentY + flick.height)
      flick.contentY = y + item.height - flick.height
  }
  function runningText(name) {
    var r = running.find(function(item) { return item.schedule === name })
    if (!r) return ""
    var seconds = Math.max(0, Math.floor((clockNow - Date.parse(r.started_at)) / 1000))
    return "running with " + r.agent + " · " + Math.floor(seconds / 60) + ":" + String(seconds % 60).padStart(2, "0")
  }
  function readJson(code, output, message) {
    if (code !== 0) { root.error = message || "journal exited " + code; return null }
    try { return JSON.parse(output) }
    catch (e) { root.error = "journal returned unreadable data"; return null }
  }

  component Action: Ui.Button {
    focusable: true
    enabled: !root.busy
    foreground: root.foreground
    fontFamily: root.fontFamily
    onActiveFocusChanged: if (activeFocus) root.reveal(this)
    Accessible.role: Accessible.Button
    Accessible.name: text || tooltipText
    Accessible.onPressAction: clicked()
  }

  // Process exit and pipe completion can arrive in either order.
  component Command: Process {
    id: proc
    property bool didStart: false
    property int code: -1
    property bool outDone: false
    property bool errDone: false
    signal finished(int code, string output, string message)
    function finish() {
      if (code !== -1 && outDone && errDone) finished(code, out.text.trim(), err.text.trim())
    }
    onStarted: { didStart = true; code = -1; outDone = false; errDone = false }
    onRunningChanged: if (!running) {
      // Failed starts emit neither exited nor stream completion.
      var failedToStart = !didStart
      didStart = false
      if (failedToStart) finished(1, "", "Could not start journal. Check that " + command[0] + " is executable.")
    }
    onExited: function(exitCode) { code = exitCode; finish() }
    stdout: StdioCollector { id: out; waitForEnd: true; onStreamFinished: { proc.outDone = true; proc.finish() } }
    stderr: StdioCollector { id: err; waitForEnd: true; onStreamFinished: { proc.errDone = true; proc.finish() } }
  }
  function fmtDate(iso) {
    if (!iso) return ""
    var d = new Date(iso + "T12:00:00")
    return Qt.formatDate(d, "dddd d MMMM")
  }
  function shortDate(iso) {
    if (!iso) return "never"
    var d = new Date(String(iso).slice(0, 10) + "T12:00:00")
    return Qt.formatDate(d, "d MMM")
  }
  function isRunning(name) { for (var i = 0; i < running.length; i++) if (running[i].schedule === name) return true; return false }
  function isDue(name) { return due.indexOf(name) >= 0 }
  // Reviews lists every outcome. Today only what needs a look: failures, and
  // reviews from the last few days. A refusal means there was nothing to do.
  function showResult(r) {
    if (isRunning(r.schedule)) return false
    if (view === "reviews" || r.outcome === "failed") return true
    return r.outcome === "ready" && Date.parse(todayDate) - Date.parse(r.generated_at.slice(0, 10)) < 3 * 86400000
  }

  onOpenedChanged: {
    if (opened) { root.nameFor = ""; root.refresh(); Qt.callLater(function() { keyCatcher.forceActiveFocus() }) }
  }

  // ---- data
  Command {
    id: statusProc
    command: [root.journalBin, "status", "--json"]
    onFinished: function(code, output, message) {
      var data = root.readJson(code, output, message)
      if (data) {
        root.status = data; root.error = ""
        if (root.opened && root.todayDate && !listProc.running) listProc.running = true
      }
    }
  }
  Command {
    id: listProc
    command: [root.journalBin, "list", "--from", root.todayDate, "--to", root.todayDate, "--json"]
    onFinished: function(code, output, message) { var data = root.readJson(code, output, message); if (data) root.entries = data }
  }
  Command {
    id: templatesProc
    command: [root.journalBin, "templates", "--json"]
    onFinished: function(code, output, message) { var data = root.readJson(code, output, message); if (data) root.templates = data }
  }
  Command {
    id: notesProc
    command: [root.journalBin, "reviews", "list", "--json"]
    onFinished: function(code, output, message) { var data = root.readJson(code, output, message); if (data) root.notes = data }
  }
  Command {
    id: advisorsProc
    command: [root.journalBin, "advisors", "--json"]
    onFinished: function(code, output, message) { var data = root.readJson(code, output, message); if (data) root.advisors = data }
  }
  Command {
    id: noteProc
    onFinished: function(code, output, message) {
      var data = root.readJson(code, output, message)
      if (data && root.view === "reviews") { root.note = data; root.sectionIndex = 0; flick.contentY = 0 }
    }
  }
  Command {
    id: actionProc
    objectName: "journalActionProcess"
    property bool closeAfter: false
    onFinished: function(code, output, message) {
      if (code !== 0) root.actionError = message || "journal exited " + code
      else if (closeAfter) { root.nameFor = ""; nameField.text = ""; root.close() }
      root.refresh()
    }
  }
  Timer { id: refreshTimer; interval: 500; onTriggered: root.refresh() }
  Timer { interval: root.opened || root.running.length > 0 ? 2000 : 60000; running: true; repeat: true; triggeredOnStart: true; onTriggered: root.refresh() }
  Timer { interval: 1000; running: root.opened && root.running.length > 0; repeat: true; onTriggered: root.clockNow = Date.now() }
  FileView {
    path: root.status ? root.status.state_dir + "/log.txt" : ""
    watchChanges: true
    printErrors: false
    onFileChanged: { reload(); root.refreshSoon() }
  }

  // ---- bar pill
  Ui.BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.pillText
    active: root.due.length > 0 || root.failures.length > 0
    slotSize: Style.bar.statusSlot
    tooltipText: root.failures.length > 0 ? "Journal: review failed" : root.due.length > 0 ? "Journal: " + root.due.join(", ") + " due" : "Journal"
    onPressed: function(b) {
      if (b === Qt.MiddleButton) root.newEntry(root.config.default_template || "daily")
      else root.toggle()
    }
  }

  // ---- popout
  Ui.KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(620))
    contentHeight: panel.fittedContentHeight(column.implicitHeight, Style.space(760))

    Item {
      id: keyCatcher
      anchors.fill: parent
      focus: true
      Keys.priority: Keys.AfterItem
      Keys.onPressed: function(event) {
        if (event.key === Qt.Key_Escape) { root.goBack(); event.accepted = true }
        else if ((event.modifiers & Qt.ControlModifier) && (event.key === Qt.Key_Left || event.key === Qt.Key_Right)) {
          root.switchPanel(event.key === Qt.Key_Left ? -1 : 1); event.accepted = true
        } else if (keyCatcher.activeFocus) {
          if (event.text === "n") root.newEntry(root.config.default_template || "daily")
          else if (event.text === "r") root.showView("reviews")
          else if (event.text === "s") root.showView("settings")
          else if (event.key === Qt.Key_Down || event.key === Qt.Key_Up)
            flick.contentY = Math.max(0, Math.min(flick.contentY + (event.key === Qt.Key_Down ? 56 : -56), Math.max(0, flick.contentHeight - flick.height)))
          else return
          event.accepted = true
        }
      }

      Flickable {
        id: flick
        anchors.fill: parent
        contentWidth: width
        contentHeight: column.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height
        QQC.ScrollBar.vertical: QQC.ScrollBar { policy: QQC.ScrollBar.AsNeeded }

        Column {
          id: column
          objectName: "journalContent"
          width: flick.width
          spacing: Style.space(12)

          // header: date, streak, view switches
          Item {
            width: parent.width
            height: Math.max(titleRow.implicitHeight, headerButtons.implicitHeight)
            Column {
              id: titleRow
              anchors.left: parent.left
              anchors.right: headerButtons.left
              anchors.rightMargin: Style.spacing.md
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.spacing.md
              Text {
                id: titleText
                width: parent.width
                elide: Text.ElideRight
                text: root.view === "today" ? (root.fmtDate(root.todayDate) || "Journal") : (root.view === "reviews" ? "Reviews" : "Settings")
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.title
              }
              Text {
                visible: root.view === "today" && root.status !== null
                text: "streak " + (root.status ? root.status.streak_days : 0)
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
              }
            }
            Row {
              id: headerButtons
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.spacing.xs
              Ui.PanelActionButton { focusable: true; iconText: ""; tooltipText: "Back"; visible: root.view !== "today"; foreground: root.foreground; fontFamily: root.fontFamily; onClicked: root.goBack() }
              Ui.PanelActionButton { focusable: true; iconText: ""; tooltipText: "Reviews"; visible: root.view !== "reviews"; foreground: root.foreground; fontFamily: root.fontFamily; onClicked: root.showView("reviews") }
              Ui.PanelActionButton { focusable: true; iconText: ""; tooltipText: "Settings"; visible: root.view !== "settings" && !root.note; foreground: root.foreground; fontFamily: root.fontFamily; onClicked: root.showView("settings") }
            }
          }

          Text {
            visible: root.error !== "" || root.actionError !== ""
            width: parent.width
            text: root.actionError || root.error
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            color: root.urgent
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
          }

          // due / running banner
          Ui.BorderSurface {
            visible: root.view === "today" && (root.due.length > 0 || root.running.length > 0)
            width: parent.width
            height: Math.max(bannerRow.implicitHeight, dueButton.implicitHeight) + Style.spacing.md * 2
            color: "transparent"
            borderSpec: Border.flat(root.running.length > 0 ? root.foreground : root.urgent, 1)
            Row {
              id: bannerRow
              anchors.left: parent.left
              anchors.right: dueButton.visible ? dueButton.left : parent.right
              anchors.margins: Style.spacing.rowPaddingX
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.spacing.md
              Text {
                width: parent.width
                wrapMode: Text.Wrap
                text: root.running.length > 0
                  ? root.running.map(function(r) { return r.schedule + ": " + root.runningText(r.schedule) }).join("\n")
                  : root.due.join(", ") + (root.due.length > 1 ? " are due" : " is due")
                color: root.running.length > 0 ? root.foreground : root.urgent
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
              }
            }
            Action {
              id: dueButton
              visible: root.running.length === 0 && root.due.length > 0
              anchors.right: parent.right
              anchors.rightMargin: Style.spacing.md
              anchors.verticalCenter: parent.verticalCenter
              text: "run " + root.due[0]
              bordered: true
              foreground: root.urgent
              fontFamily: root.fontFamily
              fontSize: Style.font.bodySmall
              onClicked: root.runReview(root.due[0])
            }
          }

          // Review outcomes also include runs started by the timer or another panel.
          Repeater {
            model: root.note || root.view === "settings" ? [] : root.results.filter(root.showResult)
            delegate: Column {
              required property var modelData
              width: column.width
              spacing: Style.spacing.sm
              Text {
                width: parent.width
                text: modelData.schedule + " · " + modelData.outcome + " · " + root.shortDate(modelData.generated_at) + "\n" + modelData.message
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                color: modelData.outcome === "failed" ? root.urgent : root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
              }
              Action {
                objectName: "read-" + modelData.schedule
                visible: modelData.file !== null
                text: "Read review"
                bordered: true
                onClicked: root.showNote(modelData.file)
              }
            }
          }

          Column {
            visible: root.view === "today"
            width: parent.width
            spacing: Style.spacing.md
            Text {
              text: "Mood · " + (root.today && root.today.mood !== null ? root.today.mood + " / 10" : "not set")
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
            }
            Flow {
              width: parent.width
              spacing: Style.spacing.sm
              Repeater {
                model: 10
                delegate: Action {
                  required property int index
                  objectName: "mood-" + (index + 1)
                  text: String(index + 1)
                  width: Style.space(34)
                  bordered: true
                  selected: root.today !== null && root.today.mood === index + 1
                  enabled: root.status !== null && !root.busy
                  Accessible.name: "Mood " + text + " out of 10"
                  onClicked: root.act(["set-fm", root.todayDate, "mood", text])
                }
              }
            }
            Ui.NumberField {
              id: sleepInput
              objectName: "sleepInput"
              label: "Sleep hours" + (root.today && root.today.sleep !== null ? "" : " · not set")
              from: 0
              to: 240
              stepSize: 5
              value: root.today && root.today.sleep !== null ? Math.round(root.today.sleep * 10) : 0
              enabled: root.status !== null && !root.busy
              foreground: root.foreground
              fontFamily: root.fontFamily
              fieldWidth: Style.space(150)
              field.textFromValue: function(value) { return (value / 10).toFixed(1) }
              field.valueFromText: function(text) { return Math.round(Number(text) * 10) }
              field.validator: DoubleValidator { bottom: 0; top: 24; decimals: 1; locale: "C"; notation: DoubleValidator.StandardNotation }
              field.up.indicator: Text {
                text: "+"; color: root.foreground; font: sleepInput.field.font
                width: Style.space(24); height: parent.height / 2; x: parent.width - width
                horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
              }
              field.down.indicator: Text {
                text: "−"; color: root.foreground; font: sleepInput.field.font
                width: Style.space(24); height: parent.height / 2; x: parent.width - width; y: height
                horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
              }
              field.Accessible.name: "Sleep hours"
              field.onActiveFocusChanged: if (field.activeFocus) root.reveal(sleepInput)
              onModified: function(value) { root.act(["set-fm", root.todayDate, "sleep", (value / 10).toFixed(1)]) }
            }
          }

          // ================= TODAY: two columns, entries left, new-entry grid right
          Grid {
            visible: root.view === "today"
            width: parent.width
            columns: width < Style.space(540) ? 1 : 2
            spacing: Style.space(14)
            readonly property int colWidth: Math.floor((width - spacing * (columns - 1)) / columns)

            Column {
              width: parent.colWidth
              spacing: Style.space(8)
              Ui.PanelSectionHeader { width: parent.width; text: "TODAY · " + root.entryCount + (root.entryCount === 1 ? " ENTRY" : " ENTRIES"); foreground: root.foreground; fontFamily: root.fontFamily }
              Column {
                width: parent.width
                spacing: 0
                Text {
                  visible: root.entries.length === 0
                  text: "No entry yet."
                  color: root.dim
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.body
                  leftPadding: Style.spacing.rowPaddingX
                  height: Style.spacing.popupRowHeight
                  verticalAlignment: Text.AlignVCenter
                }
                Repeater {
                  model: root.entries
                  delegate: Action {
                    required property var modelData
                    width: parent.width
                    leftAlign: true
                    clip: true
                    text: modelData.time + "  " + modelData.template + (modelData.with ? "  @" + modelData.with : "")
                    foreground: root.foreground
                    fontFamily: root.fontFamily
                    fontSize: Style.font.body
                    tooltipText: "Open in " + (root.config.editor || "omawrite")
                    onClicked: { root.openFile(modelData.file) }
                  }
                }
              }
              Ui.Toggle {
                width: parent.width
                label: "Private day"
                description: "Exclude this whole day from every review"
                checked: root.today !== null && root.today.private === true
                enabled: root.status !== null && !root.busy
                foreground: root.foreground
                fontFamily: root.fontFamily
                onActiveFocusChanged: if (activeFocus) root.reveal(this)
                onClicked: root.act(["set-fm", root.todayDate, "private", checked ? "false" : "true"])
              }
            }

            Column {
              width: parent.colWidth
              spacing: Style.space(8)
              Ui.PanelSectionHeader { width: parent.width; text: "NEW ENTRY"; foreground: root.foreground; fontFamily: root.fontFamily }
              // Keep template names readable as the panel narrows.
              Grid {
                id: templateGrid
                width: parent.width
                columns: Math.max(1, Math.floor(width / Style.space(110)))
                spacing: Style.spacing.md
                readonly property int cellWidth: Math.floor((width - spacing * (columns - 1)) / columns)
                Repeater {
                  model: root.templates
                  delegate: Action {
                    required property var modelData
                    width: templateGrid.cellWidth
                    text: modelData.name
                    tooltipText: modelData.name
                    clip: true
                    bordered: true
                    selected: root.nameFor === modelData.name
                    foreground: root.foreground
                    fontFamily: root.fontFamily
                    fontSize: Style.font.body
                    horizontalPadding: Style.spacing.xs
                    onClicked: root.newEntry(modelData.name)
                  }
                }
              }
              Row {
                visible: root.nameFor !== ""
                width: parent.width
                spacing: Style.spacing.md
                Ui.TextField {
                  id: nameField
                  Accessible.name: "Interaction with whom"
                  onActiveFocusChanged: if (activeFocus) root.reveal(this)
                  width: parent.width - openNameButton.width - Style.spacing.md
                  placeholderText: "with whom? (@name)"
                  foreground: root.foreground
                  font.family: root.fontFamily
                  Keys.onPressed: function(e) { if (e.key === Qt.Key_Escape) { root.nameFor = ""; keyCatcher.forceActiveFocus(); e.accepted = true } }
                  onAccepted: root.submitName()
                }
                Action { id: openNameButton; text: "open"; bordered: true; foreground: root.foreground; fontFamily: root.fontFamily; onClicked: root.submitName() }
              }
            }
          }

          // ================= SCHEDULES (today view, compact) and REVIEWS view
          Ui.PanelSeparator { visible: root.view !== "settings" && !root.note; foreground: root.foreground }
          Ui.PanelSectionHeader { visible: root.view === "reviews" && !root.note; width: parent.width; text: "SCHEDULES"; foreground: root.foreground; fontFamily: root.fontFamily }
          Column {
            visible: root.view !== "settings" && !root.note
            width: parent.width
            spacing: Style.spacing.sm
            Repeater {
              model: root.schedules
              delegate: Item {
                required property var modelData
                width: column.width
                height: Math.max(schedRow.implicitHeight, schedButtons.implicitHeight) + Style.spacing.sm * 2
                Row {
                  id: schedRow
                  anchors.left: parent.left
                  anchors.right: schedButtons.left
                  anchors.verticalCenter: parent.verticalCenter
                  anchors.leftMargin: Style.spacing.rowPaddingX
                  spacing: Style.spacing.md
                  Column {
                    width: parent.width
                    spacing: Style.spacing.xxs
                    Row {
                      spacing: Style.spacing.md
                      Text { text: modelData.name; color: modelData.enabled ? root.foreground : root.dim; font.family: root.fontFamily; font.pixelSize: Style.font.body }
                      Text { visible: root.isDue(modelData.name) && !root.isRunning(modelData.name); text: "due"; color: root.urgent; font.family: root.fontFamily; font.pixelSize: Style.font.caption; anchors.verticalCenter: parent.verticalCenter }
                      Text { visible: root.isRunning(modelData.name); text: "running"; color: root.foreground; font.family: root.fontFamily; font.pixelSize: Style.font.caption; anchors.verticalCenter: parent.verticalCenter }
                    }
                    Text {
                      width: parent.width
                      wrapMode: Text.Wrap
                      text: "last " + modelData.window_days + " days · every " + modelData.cadence_days + (modelData.cadence_days === 1 ? " day" : " days") + " · " + (modelData.advisors || []).join(", ")
                        + (root.view === "reviews" ? "\nlast run " + root.shortDate(modelData.last_run) + (modelData.next_due ? " · next " + root.shortDate(modelData.next_due) : "") : "")
                      color: root.dim
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                    }
                    Text {
                      visible: root.isRunning(modelData.name)
                      width: parent.width
                      text: root.runningText(modelData.name)
                      wrapMode: Text.Wrap
                      color: root.dim
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                    }
                  }
                }
                Row {
                  id: schedButtons
                  anchors.right: parent.right
                  anchors.rightMargin: Style.spacing.md
                  anchors.verticalCenter: parent.verticalCenter
                  Action {
                    text: root.isRunning(modelData.name) ? "running" : (root.view === "today" ? "run" : "run now")
                    bordered: true
                    enabled: !root.isRunning(modelData.name) && modelData.enabled && !root.busy
                    foreground: root.isDue(modelData.name) ? root.urgent : root.foreground
                    fontFamily: root.fontFamily
                    fontSize: Style.font.bodySmall
                    onClicked: root.runReview(modelData.name)
                  }
                }
              }
            }
          }

          Ui.PanelSectionHeader { visible: root.view === "reviews" && !root.note; width: parent.width; text: "NOTES"; foreground: root.foreground; fontFamily: root.fontFamily }
          Column {
            visible: root.view === "reviews" && !root.note
            width: parent.width
            spacing: 0
            Text {
              visible: root.notes.length === 0
              text: "No review notes yet."
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              leftPadding: Style.spacing.rowPaddingX
              height: Style.spacing.popupRowHeight
              verticalAlignment: Text.AlignVCenter
            }
            Repeater {
              model: root.notes
              delegate: Action {
                required property var modelData
                width: column.width
                leftAlign: true
                text: root.shortDate(modelData.window_end) + "  " + modelData.schedule + "  " + (modelData.advisors || []).join(", ")
                foreground: root.foreground
                fontFamily: root.fontFamily
                fontSize: Style.font.body
                tooltipText: "Open in " + (root.config.editor || "omawrite")
                onClicked: root.showNote(modelData.file)
              }
            }
          }
          Text {
            visible: root.view === "reviews" && !root.note && root.status !== null
            width: parent.width
            text: "agent " + (root.config.agent || "?") + " · " + (root.status ? root.status.journal_dir : "")
            elide: Text.ElideMiddle
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
          }

          // Plain text preserves the agent's Markdown without loading remote images.
          Column {
            visible: root.note !== null
            width: parent.width
            spacing: Style.spacing.md
            Text {
              width: parent.width
              text: root.note ? root.note.schedule + " · " + root.note.window_start + " to " + root.note.window_end : ""
              textFormat: Text.PlainText
              wrapMode: Text.Wrap
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.subtitle
            }
            Action {
              text: "Open in editor"
              bordered: true
              onClicked: if (root.note) root.openFile(root.note.file)
            }
            Flow {
              width: parent.width
              spacing: Style.spacing.sm
              Repeater {
                model: root.note ? root.note.sections : []
                delegate: Action {
                  required property int index
                  required property var modelData
                  text: modelData.advisor
                  bordered: true
                  selected: root.sectionIndex === index
                  onClicked: { root.sectionIndex = index; flick.contentY = 0 }
                }
              }
            }
            TextEdit {
              width: parent.width
              text: root.note && root.note.sections[root.sectionIndex] ? root.note.sections[root.sectionIndex].body : ""
              textFormat: TextEdit.PlainText
              readOnly: true
              selectByMouse: true
              wrapMode: TextEdit.Wrap
              color: root.foreground
              selectionColor: Style.selectionFillFor(root.foreground, Commons.Color.accent)
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              Accessible.name: "Advisor review"
            }
          }

          // ================= SETTINGS
          Ui.PanelSectionHeader { visible: root.view === "settings"; width: parent.width; text: "ADVISORS"; foreground: root.foreground; fontFamily: root.fontFamily }
          Column {
            visible: root.view === "settings"
            width: parent.width
            spacing: Style.spacing.xs
            Repeater {
              model: root.advisors
              delegate: Ui.Toggle {
                required property var modelData
                width: column.width
                label: modelData.name
                description: modelData.id + (modelData.words ? " · " + modelData.words + " words" : "")
                checked: modelData.enabled === true
                enabled: !root.busy
                onActiveFocusChanged: if (activeFocus) root.reveal(this)
                foreground: root.foreground
                fontFamily: root.fontFamily
                onClicked: root.act(["advisors", modelData.enabled ? "disable" : "enable", modelData.id])
              }
            }
          }
          Ui.PanelSectionHeader { visible: root.view === "settings"; width: parent.width; text: "REVIEWS"; foreground: root.foreground; fontFamily: root.fontFamily }
          Column {
            visible: root.view === "settings"
            width: parent.width
            spacing: Style.spacing.md
            Row {
              spacing: Style.spacing.md
              Text { text: "catch-up on open"; color: root.foreground; font.family: root.fontFamily; font.pixelSize: Style.font.body; width: Style.space(130); anchors.verticalCenter: parent.verticalCenter }
              Repeater {
                model: ["prompt", "auto", "never"]
                delegate: Action {
                  required property string modelData
                  text: modelData
                  bordered: true
                  selected: root.config.catch_up_on_open === modelData
                  foreground: root.foreground
                  fontFamily: root.fontFamily
                  fontSize: Style.font.bodySmall
                  onClicked: root.act(["config", "set", "reviews.catch_up_on_open", modelData])
                }
              }
            }
            Text {
              width: parent.width
              text: root.config.catch_up_on_open === "auto" ? "overdue schedules run when the journal is opened, without asking"
                  : root.config.catch_up_on_open === "never" ? "reviews run from the timer or when you choose run now"
                  : "opening the journal offers a review in a terminal, or sends a daily notification; the timer still runs"
              wrapMode: Text.Wrap
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
            }
            Ui.Toggle {
              width: parent.width
              label: "notify"
              description: "desktop notification when a review lands or fails"
              checked: root.config.notify === true
              enabled: !root.busy
              onActiveFocusChanged: if (activeFocus) root.reveal(this)
              foreground: root.foreground
              fontFamily: root.fontFamily
              onClicked: root.act(["config", "set", "reviews.notify", root.config.notify ? "false" : "true"])
            }
            Row {
              spacing: Style.spacing.md
              Text { text: "agent"; color: root.foreground; font.family: root.fontFamily; font.pixelSize: Style.font.body; width: Style.space(130) }
              Text { text: root.config.agent || ""; color: root.foreground; font.family: root.fontFamily; font.pixelSize: Style.font.body }
            }
            Row {
              spacing: Style.spacing.md
              Text { text: "editor"; color: root.foreground; font.family: root.fontFamily; font.pixelSize: Style.font.body; width: Style.space(130) }
              Text { text: root.config.editor || ""; color: root.foreground; font.family: root.fontFamily; font.pixelSize: Style.font.body }
            }
            Text {
              width: parent.width
              text: "change these with: journal config set agent.default <name>, journal config set editor <cmd>"
              wrapMode: Text.Wrap
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
            }
          }

          // footer hints
          Text {
            width: parent.width
            text: root.view === "today" ? "n new · r reviews · s settings · tab controls · esc close" : "tab controls · enter select · esc back · ctrl+←/→ next panel"
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.Wrap
          }
        }
      }
    }
  }
}
