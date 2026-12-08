import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model
import "Countries.js" as Countries

BarWidget {
  id: root
  moduleName: "io.github.decadentsavant.baton"
  readonly property string relayUrl: String(setting("relayUrl", "https://relay.baton.buzz")).replace(/\/+$/, "")
  // `omarchy bar set` stores plain values as strings unless told --json, so a
  // boolean setting may arrive as true or as "true". Both mean yes.
  readonly property bool shareRegion: Model.asBool(setting("shareRegion", true), true)
  readonly property bool soundEnabled: Model.asBool(setting("sound", true), true)
  readonly property bool showCounter: Model.asBool(setting("showCounter", true), true)
  readonly property color foreground: root.bar ? root.bar.barForeground : Commons.Color.foreground
  readonly property color accent: root.bar ? root.bar.urgent : Commons.Color.accent
  property bool cardPinned: false
  property bool hoverCardOpen: false
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  // The shared BatonService instance. The host creates one per shell from the
  // manifest's service entry and replaces it on every plugin reload, so its
  // relay connection ends with it. The widget asks the host for it rather than
  // importing a singleton, which a reload would not replace. A harness without
  // a bar (dev/Preview.qml) sets it directly.
  property var service: null
  property var retainedService: null
  property int serviceTries: 0
  readonly property int serviceTryLimit: 20
  // svc is always an object, so bindings stay valid while the service is
  // missing; every read is then undefined, which the card treats as idle.
  readonly property var svc: root.service || ({})
  // An update is installed but not running (the service reads the version on
  // disk), or the host never produced a service at all. A restart fixes both.
  readonly property bool stale: root.svc.stale === true || (root.service === null && root.serviceTries >= root.serviceTryLimit)

  function lookupService() {
    return bar && bar.shell && typeof bar.shell.serviceFor === "function" ? bar.shell.serviceFor(moduleName) : null
  }
  function bindService() {
    var next = lookupService() || root.service
    if (next !== root.retainedService) {
      if (root.retainedService) root.retainedService.release()
      root.retainedService = next
      root.service = next
      if (next) {
        next.retain()
        configure()
        console.log("Baton: widget " + Model.VERSION + " bound to service " + (next.version || "before 1.0.2"))
      }
    }
  }
  function configure() { if (root.service) root.service.configure(relayUrl, shareRegion, soundEnabled) }
  function close() { cardPinned = false; hoverCardOpen = false }
  function setSetting(key, value) {
    var entry = Object.assign({}, settings || {})
    entry.id = moduleName
    entry[key] = value
    if (bar && bar.shell && typeof bar.shell.updateEntryInline === "function")
      bar.shell.updateEntryInline(moduleName, entry)
  }
  Component.onCompleted: bindService()
  Component.onDestruction: if (root.retainedService) root.retainedService.release()
  onBarChanged: bindService()
  onRelayUrlChanged: Qt.callLater(configure)
  onShareRegionChanged: Qt.callLater(configure)
  onSoundEnabledChanged: Qt.callLater(configure)
  // Services are created before widgets on a normal reload; the retry covers
  // a service that is still loading when the widget appears.
  Timer {
    interval: 500
    repeat: true
    running: root.service === null && root.serviceTries < root.serviceTryLimit
    onTriggered: { root.serviceTries++; root.bindService() }
  }
  Connections {
    target: root.service
    function onReceived() { sent.stop(); handed.stop(); pulse.restart() }
    function onHanded() { sent.stop(); pulse.stop(); handed.restart() }
    function onSent() { pulse.stop(); handed.stop(); sent.restart() }
  }

  // ------------------------------------------------------------------- ui
  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "\uDB86\uDC21" // nf-md-hand_wave, U+F1821
    slotSize: Style.bar.statusSlot
    fontSize: Style.font.caption
    dimmed: !root.svc.canWave
    active: !!root.svc.baton
    tooltipText: ""
    onTooltipHoveredChanged: {
      if (tooltipHovered) { hoverClose.stop(); hoverOpen.restart() }
      else { hoverOpen.stop(); hoverClose.restart() }
    }

    onPressed: function(b) {
      if (b === Qt.RightButton) root.cardPinned = !root.cardPinned
      else if (b === Qt.MiddleButton) Util.execArgv(["xdg-open", Model.batonUrl(root.relayUrl, root.svc.baton || null)])
      else if (b === Qt.LeftButton && root.service && !root.stale) root.service.sendWave()
    }
  }

  Timer {
    id: hoverOpen
    interval: 180
    onTriggered: root.hoverCardOpen = true
  }
  Timer {
    id: hoverClose
    interval: 300
    onTriggered: if (!button.tooltipHovered && !cardPopup.containsMouse) root.hoverCardOpen = false
  }

  PopupCard {
    id: cardPopup
    anchorItem: button
    bar: root.bar
    owner: root
    open: root.cardPinned || root.hoverCardOpen
    triggerMode: root.cardPinned ? "click" : "hover"
    contentWidth: cardPopup.fittedContentWidth(Style.space(370))
    contentHeight: cardPopup.fittedContentHeight(card.implicitHeight)
    onContainsMouseChanged: {
      if (containsMouse) hoverClose.stop()
      else if (!button.tooltipHovered) hoverClose.restart()
    }

    Flickable {
      anchors.fill: parent
      contentHeight: card.implicitHeight
      clip: true
      boundsBehavior: Flickable.StopAtBounds
      flickableDirection: Flickable.VerticalFlick
      BatonCard {
        id: card
        width: parent.width
        foreground: root.foreground
        accent: root.accent
        fontFamily: root.bar ? root.bar.fontFamily : Style.font.family
        shareRegion: root.shareRegion
        soundEnabled: root.soundEnabled
        showCounter: root.showCounter
        state: ({
          connected: root.svc.connected, stale: root.stale,
          identityError: root.svc.identityError, unreachable: root.svc.unreachable,
          pending: root.svc.pending, canWave: root.svc.canWave,
          baton: root.svc.baton, nowMs: root.svc.nowMs,
          cooldownRemaining: root.svc.cooldownRemaining, nobodyAround: root.svc.nobodyAround,
          outdated: root.svc.outdated, lastOrigin: root.svc.lastOrigin,
          lastEvent: root.svc.lastEvent, statsKnown: root.svc.statsKnown,
          globalTotal: root.svc.globalTotal, online: root.svc.online,
          receivedCountryCount: root.svc.receivedCountryCount, countryNames: Countries.NAMES
        })
        onWave: if (root.service) root.service.sendWave()
        onExplore: Util.execArgv(["xdg-open", Model.batonUrl(root.relayUrl, root.svc.baton || null)])
        onInvite: if (root.service) root.service.copyInvite()
        onSettingChanged: function(key, value) { root.setSetting(key, value) }
      }
    }
  }

  // An incoming wave: two quick swells. Deliberately not a popup — the whole
  // premise is that one bit belongs in the periphery, not in your face.
  SequentialAnimation {
    id: pulse
    loops: 2
    NumberAnimation { target: button; property: "scale"; to: 1.35; duration: 140; easing.type: Easing.OutCubic }
    NumberAnimation { target: button; property: "scale"; to: 1.0;  duration: 220; easing.type: Easing.OutBack }
  }

  // An outgoing wave: one small dip, so a click always feels acknowledged even
  // when the relay is slow or the send is about to be rejected.
  SequentialAnimation {
    id: sent
    NumberAnimation { target: button; property: "scale"; to: 0.8; duration: 90 }
    NumberAnimation { target: button; property: "scale"; to: 1.0; duration: 160; easing.type: Easing.OutBack }
  }

  // Being handed an orphan: one slow swell, distinct from the sharp double
  // pulse of someone actually waving at you.
  SequentialAnimation {
    id: handed
    NumberAnimation { target: button; property: "scale"; to: 1.2; duration: 420; easing.type: Easing.InOutSine }
    NumberAnimation { target: button; property: "scale"; to: 1.0; duration: 420; easing.type: Easing.InOutSine }
  }

}
