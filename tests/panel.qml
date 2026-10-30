import QtQuick
import QtTest
import Quickshell

ShellRoot {
  Loader {
    id: loader
    source: Quickshell.env("OMAJOURNAL_PANEL_SOURCE")
  }
  TestCase {
    name: "JournalPanel"
    when: loader.status === Loader.Ready

    function test_panel() {
      try { exercisePanel() }
      catch (e) { console.error("PANEL_CHECK_FAILED", e.stack); throw e }
    }
    function exercisePanel() {
      var panel = loader.item
      tryVerify(function() { return panel.status !== null }, 10000)
      panel.open()
      tryVerify(function() { return panel.templates.length === 9 }, 10000)
      wait(250)

      var content = findChild(panel, "journalContent")
      var mood = findChild(content, "mood-7")
      verify(mood !== null, "mood control exists")
      mood.forceActiveFocus()
      keyClick(Qt.Key_Return)
      tryVerify(function() { return panel.today.mood === 7 && !panel.busy }, 10000)

      mood.forceActiveFocus()
      keyClick(Qt.Key_Tab)
      verify(findChild(content, "mood-8").activeFocus, "Tab reaches the next mood control")

      var sleep = findChild(content, "sleepInput")
      verify(sleep !== null, "sleep control exists")
      sleep.field.forceActiveFocus()
      keyClick(Qt.Key_Up)
      tryVerify(function() { return panel.today.sleep === 0.5 && !panel.busy }, 10000)
      sleep.modified(75)
      tryVerify(function() { return panel.today.sleep === 7.5 && !panel.busy }, 10000)
      compare(sleep.field.displayText, "7.5")

      panel.act(["set-fm", panel.todayDate, "sleep", "24.5"])
      tryVerify(function() { return panel.actionError !== "" && !panel.busy }, 10000)
      verify(panel.actionError.indexOf("0-24") !== -1, "CLI error is visible")
      panel.refresh()
      wait(500)
      verify(panel.actionError !== "", "refresh preserves action failures")

      panel.showView("reviews")
      tryVerify(function() { return panel.notes.length === 1 }, 10000)
      panel.showNote(panel.notes[0].file)
      tryVerify(function() { return panel.note !== null }, 10000)
      compare(panel.note.sections[0].advisor, "Coach")
      verify(panel.note.sections[0].body.length > 0)
      panel.goBack()
      compare(panel.note, null)
      compare(panel.view, "reviews")

      panel.showView("settings")
      tryVerify(function() { return panel.advisors.length === 4 }, 10000)
      panel.showView("today")
      panel.actionError = ""
      panel.newEntry("interaction")
      compare(panel.nameFor, "interaction")
      panel.goBack()
      compare(panel.nameFor, "")

      var saved = false
      var card = content
      while (card.parent && !("borderSpec" in card)) card = card.parent
      card.grabToImage(function(result) {
        saved = result.saveToFile(Quickshell.env("OMAJOURNAL_PANEL_CAPTURE"))
      })
      tryVerify(function() { return saved }, 5000)
      panel.close()
      console.log("PANEL_CHECK_PASSED")
    }
  }
  Timer {
    interval: 60000
    running: true
    onTriggered: { console.error("PANEL_CHECK_TIMEOUT"); Qt.quit() }
  }
}
