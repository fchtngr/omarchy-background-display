import QtQuick

// Holds decoded carousel previews while open and for a short grace period
// after closing so quick reopens appear immediately without holding textures
// for the entire shell session.
Item {
  id: root

  property bool active: false
  property int grace: 60000
  property bool lingering: false
  readonly property bool held: active || lingering

  function warm() {
    if (!active) linger()
  }

  function linger() {
    lingering = true
    graceTimer.restart()
  }

  onActiveChanged: {
    if (active) {
      graceTimer.stop()
      lingering = false
    } else {
      linger()
    }
  }

  Timer {
    id: graceTimer
    interval: root.grace
    onTriggered: root.lingering = false
  }
}
