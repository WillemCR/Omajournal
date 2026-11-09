import QtQuick

// Stands in for Ui.KeyboardPanel under tests/panel.sh. The real one is a layer
// surface: it needs the session's compositor and takes the keyboard from
// whatever the user is doing. This one lives in the test's offscreen window.
Item {
  id: root
  property Item anchorItem: null
  property QtObject owner: null
  property QtObject bar: null
  property bool open: false
  property Item focusTarget: null
  property real contentWidth: 620
  property real contentHeight: 760
  function fittedContentWidth(preferred) { return preferred }
  function fittedContentHeight(content, maximum) { return Math.min(content, maximum) }
  function close() { if (owner) owner.close() }

  width: 620
  height: 760
  visible: open
  onOpenChanged: if (open && focusTarget) Qt.callLater(function() { root.focusTarget.forceActiveFocus() })
}
